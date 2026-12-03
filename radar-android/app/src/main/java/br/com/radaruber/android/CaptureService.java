package br.com.radaruber.android;
import android.app.*;
import android.content.*;
import android.content.pm.ServiceInfo;
import android.graphics.*;
import android.hardware.display.*;
import android.media.*;
import android.media.projection.*;
import android.os.*;
import android.util.DisplayMetrics;
import android.view.WindowManager;
import com.google.mlkit.vision.common.InputImage;
import com.google.mlkit.vision.text.*;
import com.google.mlkit.vision.text.latin.TextRecognizerOptions;
import java.nio.ByteBuffer;
import java.util.concurrent.atomic.AtomicBoolean;

public class CaptureService extends Service {
    static volatile boolean running=false;
    static final String STOP="br.com.radaruber.android.STOP";
    private final Handler main=new Handler(Looper.getMainLooper());
    private HandlerThread thread;private Handler worker;
    private MediaProjection projection;private VirtualDisplay display;private ImageReader reader;
    private TextRecognizer recognizer;private SharedPreferences prefs;
    private final AtomicBoolean busy=new AtomicBoolean();
    private volatile boolean stopped;private long lastFrame=0,firstOfferAt=0,lastSeen=0;private DecisionCore.Offer candidate,notified;
    private FinanceReader.Reading financeCandidate;
    private int density;private NotificationManager nm;
    @Override public IBinder onBind(Intent i){return null;}
    @Override public int onStartCommand(Intent intent,int flags,int startId){
        if(intent==null||STOP.equals(intent.getAction())){stopSelf();return START_NOT_STICKY;}
        if(running)return START_NOT_STICKY;
        nm=getSystemService(NotificationManager.class);nm.createNotificationChannel(new NotificationChannel("capture","Monitoramento Radar",NotificationManager.IMPORTANCE_LOW));nm.createNotificationChannel(new NotificationChannel("offers","Corridas vantajosas",NotificationManager.IMPORTANCE_HIGH));
        Notification n=notification("capture","Radar Inteligente","Monitoramento autorizado • toque em Encerrar para parar",true);
        try{
            if(Build.VERSION.SDK_INT>=29)startForeground(1,n,ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION);else startForeground(1,n);
            prefs=getSharedPreferences(MainActivity.PREF,MODE_PRIVATE);
            Intent consent=Build.VERSION.SDK_INT>=33?intent.getParcelableExtra("consent",Intent.class):intent.getParcelableExtra("consent");
            if(consent==null)throw new IllegalArgumentException("Missing consent");
            projection=getSystemService(MediaProjectionManager.class).getMediaProjection(intent.getIntExtra("result",0),consent);
            if(projection==null)throw new IllegalStateException("Projection denied");
            thread=new HandlerThread("RadarOCR");thread.start();worker=new Handler(thread.getLooper());
            recognizer=TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS);
            DisplayMetrics metrics=new DisplayMetrics();getSystemService(WindowManager.class).getDefaultDisplay().getRealMetrics(metrics);density=metrics.densityDpi;
            projection.registerCallback(new MediaProjection.Callback(){
                @Override public void onStop(){stopSelf();}
                @Override public void onCapturedContentResize(int w,int h){if(worker!=null&&w>0&&h>0)worker.post(()->resize(w,h));}
            },main);
            int w=scaledWidth(metrics.widthPixels),height=scaledHeight(metrics.widthPixels,metrics.heightPixels);
            reader=makeReader(w,height);
            display=projection.createVirtualDisplay("RadarOCR",w,height,density,DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR,reader.getSurface(),null,worker);
            if(display==null)throw new IllegalStateException("No virtual display");
            running=true;
        }catch(Exception e){if(prefs!=null)prefs.edit().putString("lastDecision","Captura não iniciada; autorize novamente.").apply();stopSelf();}
        return START_NOT_STICKY;
    }
    private int scaledWidth(int w){return Math.min(1080,w);}
    private int scaledHeight(int w,int h){return Math.max(1,(int)((long)h*scaledWidth(w)/w));}
    private ImageReader makeReader(int w,int h){ImageReader r=ImageReader.newInstance(w,h,PixelFormat.RGBA_8888,2);r.setOnImageAvailableListener(this::frame,worker);return r;}
    private void resize(int width,int height){
        if(stopped||display==null)return;int w=scaledWidth(width),h=scaledHeight(width,height);
        if(reader!=null&&reader.getWidth()==w&&reader.getHeight()==h)return;
        try{ImageReader next=makeReader(w,h);ImageReader old=reader;display.resize(w,h,density);display.setSurface(next.getSurface());reader=next;if(old!=null)old.close();candidate=null;financeCandidate=null;}catch(Exception e){main.post(this::stopSelf);}
    }
    private Notification notification(String channel,String title,String body,boolean ongoing){
        PendingIntent open=PendingIntent.getActivity(this,0,new Intent(this,MainActivity.class),PendingIntent.FLAG_IMMUTABLE|PendingIntent.FLAG_UPDATE_CURRENT);
        PendingIntent stop=PendingIntent.getService(this,1,new Intent(this,CaptureService.class).setAction(STOP),PendingIntent.FLAG_IMMUTABLE|PendingIntent.FLAG_UPDATE_CURRENT);
        Notification.Builder b=new Notification.Builder(this,channel).setSmallIcon(R.drawable.ic_radar_notification).setContentTitle(title).setContentText(body).setStyle(new Notification.BigTextStyle().bigText(body)).setContentIntent(open).setOngoing(ongoing).setOnlyAlertOnce(ongoing);
        if(ongoing)b.addAction(new Notification.Action.Builder(null,"Encerrar",stop).build());else b.setTimeoutAfter(9000).setVisibility(Notification.VISIBILITY_PRIVATE).setCategory(Notification.CATEGORY_RECOMMENDATION);
        return b.build();
    }
    private void frame(ImageReader source){
        try(Image image=source.acquireLatestImage()){
            if(image==null||stopped||source!=reader)return;
            long now=SystemClock.elapsedRealtime();PowerManager pm=getSystemService(PowerManager.class);int thermal=Build.VERSION.SDK_INT>=29?pm.getCurrentThermalStatus():0;
            if(thermal>=PowerManager.THERMAL_STATUS_CRITICAL){prefs.edit().putString("lastDecision","Pausa térmica de proteção; captura continua.").apply();candidate=null;financeCandidate=null;return;}
            long interval=thermal>=PowerManager.THERMAL_STATUS_SEVERE?1800:750;
            if(now-lastFrame<interval||!busy.compareAndSet(false,true))return;
            lastFrame=now;Bitmap bitmap=null;
            try{
                Image.Plane plane=image.getPlanes()[0];int w=image.getWidth(),h=image.getHeight(),stride=plane.getRowStride(),pixel=plane.getPixelStride();
                if(pixel!=4||stride%pixel!=0)throw new IllegalStateException("Unexpected format");
                int padded=stride/pixel;ByteBuffer buffer=plane.getBuffer();buffer.rewind();
                // Last row padding is not guaranteed to be included in Image planes.
                ByteBuffer packed=ByteBuffer.allocateDirect(w*h*4);
                for(int y=0;y<h;y++){ByteBuffer row=buffer.duplicate();row.position(y*stride);row.limit(y*stride+w*4);packed.put(row);}packed.rewind();
                bitmap=Bitmap.createBitmap(w,h,Bitmap.Config.ARGB_8888);bitmap.copyPixelsFromBuffer(packed);
                final Bitmap owned=bitmap;final long readAt=now;
                recognizer.process(InputImage.fromBitmap(owned,0)).addOnSuccessListener(result->{if(!stopped&&worker!=null){String text=result.getText();worker.post(()->{try{if(!stopped)analyze(text,readAt);}finally{busy.set(false);}});}else busy.set(false);}).addOnFailureListener(e->{busy.set(false);}).addOnCompleteListener(task->{owned.recycle();});
            }catch(Exception ex){if(bitmap!=null)bitmap.recycle();busy.set(false);}
        }catch(Exception ignored){}
    }
    private void analyze(String text,long readAt){
        long now=SystemClock.elapsedRealtime();
        if(now-readAt>5000){candidate=null;financeCandidate=null;return;}
        DecisionCore.Offer offer=DecisionCore.parse(text);
        if(offer==null){
            candidate=null;
            if(now-lastSeen>5000)notified=null;
            FinanceReader.Reading r=FinanceReader.parse(text);
            if(r!=null&&r.equals(financeCandidate))saveFinance(r);financeCandidate=r;
            return;
        }
        financeCandidate=null;lastSeen=now;
        if(!offer.equals(candidate)||now-firstOfferAt>7000){candidate=offer;firstOfferAt=readAt;return;}
        if(now-firstOfferAt>7000||offer.equals(notified))return;
        double fuel=MainActivity.number(prefs,"fuel",5.88)/MainActivity.number(prefs,"consumption",13.7);
        double hourly=DecisionCore.target(MainActivity.number(prefs,"hourly",40),MainActivity.number(prefs,"rent",832.22),MainActivity.number(prefs,"pass",-1),MainActivity.number(prefs,"goal",900),(int)MainActivity.number(prefs,"days",6),MainActivity.number(prefs,"hours",6));
        DecisionCore.Decision d=DecisionCore.evaluate(offer,fuel,hourly,0,0);if(d==null)return;
        notified=offer;
        String platform=offer.platform()==DecisionCore.Platform.UBER?"Uber":offer.platform()==DecisionCore.Platform.NINETY_NINE?"99":"inDrive";
        String body=String.format(MainActivity.BR,"%s • R$ %.2f | %.0f min | %.1f km\nApós combustível: R$ %.2f • R$ %.2f/h • R$ %.2f/min",platform,offer.fare(),offer.minutes(),offer.km(),d.net(),d.hourly(),d.perMin());
        prefs.edit().putString("lastDecision",d.verdict()+"\n"+body).apply();
        if(d.verdict()==DecisionCore.Verdict.PEGAR&&nm.areNotificationsEnabled())nm.notify(2,notification("offers","RADAR • PEGAR",body,false));
    }
    private void saveFinance(FinanceReader.Reading r){
        SharedPreferences.Editor e=prefs.edit();String week=FinanceReader.week();
        if(!week.equals(prefs.getString("financeWeek",""))){for(String k:new String[]{"trips","earnings","cash","digital"})e.remove(k);e.putString("financeWeek",week);}
        if(r.trips()!=null)e.putString("trips",""+r.trips());if(r.earnings()!=null)e.putString("earnings",MainActivity.money(r.earnings()));if(r.wallet()!=null)e.putString("wallet",MainActivity.money(r.wallet()));if(r.rental()!=null)e.putString("rental",MainActivity.money(r.rental()));if(r.cash()!=null&&r.cash()>=0)e.putString("cash",MainActivity.money(r.cash()));if(r.digital()!=null&&r.digital()>=0)e.putString("digital",MainActivity.money(r.digital()));e.apply();
    }
    @Override public void onDestroy(){
        stopped=true;running=false;
        if(worker!=null){worker.post(()->{if(display!=null)display.release();if(reader!=null)reader.close();if(recognizer!=null)recognizer.close();if(thread!=null)thread.quitSafely();});}
        if(projection!=null){try{projection.stop();}catch(Exception ignored){}}
        stopForeground(STOP_FOREGROUND_REMOVE);super.onDestroy();
    }
}
