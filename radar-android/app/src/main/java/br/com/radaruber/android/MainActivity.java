package br.com.radaruber.android;
import android.Manifest;
import android.app.*;
import android.content.*;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.media.projection.MediaProjectionManager;
import android.os.*;
import android.view.*;
import android.widget.*;
import java.util.Locale;

public class MainActivity extends Activity {
    static final String PREF="radar";
    static final Locale BR=new Locale("pt","BR");
    static final int CAPTURE=101,NOTIFY=102;
    private final Handler handler=new Handler(Looper.getMainLooper());
    private SharedPreferences p; private TextView status, finance, last;
    private EditText fuel, consumption, hourly, rent, pass, goal, days, hours;
    private final Runnable refresh=new Runnable(){public void run(){render();handler.postDelayed(this,1500);}};
    int dp(int x){return (int)(x*getResources().getDisplayMetrics().density+.5f);}
    static String money(double x){return String.format(BR,"R$ %.2f",x);}
    static double number(SharedPreferences p,String key,double fallback){try{return Double.parseDouble(p.getString(key,Double.toString(fallback)));}catch(Exception e){return fallback;}}
    TextView label(String text,int size){TextView t=new TextView(this);t.setText(text);t.setTextSize(size);t.setTextColor(Color.WHITE);t.setPadding(0,dp(8),0,dp(8));return t;}
    EditText field(LinearLayout box,String title,String key,String def){
        box.addView(label(title,13));EditText e=new EditText(this);e.setTextColor(Color.WHITE);e.setSingleLine(true);e.setInputType(8194);e.setText(p.getString(key,def));box.addView(e);return e;
    }
    Button button(LinearLayout box,String title,Runnable action){Button b=new Button(this);b.setText(title);b.setOnClickListener(v->action.run());box.addView(b);return b;}
    @Override public void onCreate(Bundle state){super.onCreate(state);p=getSharedPreferences(PREF,MODE_PRIVATE);
        getWindow().setStatusBarColor(Color.rgb(5,29,25));getWindow().setNavigationBarColor(Color.rgb(5,29,25));
        ScrollView scroll=new ScrollView(this);scroll.setFillViewport(true);scroll.setFitsSystemWindows(true);LinearLayout box=new LinearLayout(this);box.setOrientation(LinearLayout.VERTICAL);box.setPadding(dp(20),dp(22),dp(20),dp(30));box.setBackgroundColor(Color.rgb(5,29,25));scroll.addView(box);setContentView(scroll);
        ImageView logo=new ImageView(this);logo.setImageResource(br.com.radaruber.android.R.drawable.radar_icon);LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(dp(108),dp(108));lp.gravity=Gravity.CENTER_HORIZONTAL;box.addView(logo,lp);
        TextView head=label("RADAR INTELIGENTE",24);head.setGravity(Gravity.CENTER);box.addView(head);
        TextView sub=label("Mobilidade que gera dinheiro • Android V1 TESTE",14);sub.setGravity(Gravity.CENTER);box.addView(sub);
        status=label("",17);box.addView(status);
        button(box,"INICIAR MONITORAMENTO",this::startCapture);
        button(box,"ENCERRAR MONITORAMENTO",()->{stopService(new Intent(this,CaptureService.class));});
        last=label("",16);box.addView(last);finance=label("",15);box.addView(finance);
        box.addView(label("Configuração inicial",20));
        fuel=field(box,"Preço do combustível (R$/L)","fuel","5.88");
        consumption=field(box,"Consumo real (km/L)","consumption","13.7");
        hourly=field(box,"Meta após combustível (R$/h)","hourly","40");
        rent=field(box,"Aluguel semanal (R$)","rent","832.22");
        pass=field(box,"Orçamento semanal de passes (R$; vazio = desconhecido)","pass","");
        goal=field(box,"Meta pessoal mensal (R$)","goal","900");
        days=field(box,"Dias planejados/semana","days","6");
        hours=field(box,"Horas/dia (até 6)","hours","6");
        button(box,"SALVAR CONFIGURAÇÕES",()->save());
        box.addView(label("Abastecimento",20));EditText amount=field(box,"Valor pago (R$)","unusedAmount","");
        EditText price=field(box,"Preço por litro","fuel","5.88");
        button(box,"REGISTRAR ABASTECIMENTO",()->{
            try { double a=parse(amount),f=parse(price);if(!(a>0&&f>0))throw new Exception();String week=FinanceReader.week();double old=week.equals(p.getString("fuelWeek",""))?number(p,"fuelPaid",0):0;double liters=week.equals(p.getString("fuelWeek",""))?number(p,"fuelLiters",0):0;
                p.edit().putString("fuel",Double.toString(f)).putString("fuelWeek",week).putString("fuelPaid",Double.toString(old+a)).putString("fuelLiters",Double.toString(liters+a/f)).apply();fuel.setText(Double.toString(f));amount.setText("");render();Toast.makeText(this,"Abastecimento registrado",Toast.LENGTH_SHORT).show();
            } catch(Exception e){Toast.makeText(this,"Informe valor e preço válidos",Toast.LENGTH_LONG).show();}
        });
        box.addView(label("Privacidade: use sua própria conta de motorista e apenas com autorização do dono do aparelho. A captura requer consentimento do Android; prefira compartilhar somente o app do motorista. Não salvamos imagens, texto bruto, mensagens ou endereços. Não há aceite automático. Configure e teste estacionado.",13));
    }
    private double parse(EditText e){double x=Double.parseDouble(e.getText().toString().trim().replace(',','.'));if(!Double.isFinite(x))throw new IllegalArgumentException();return x;}
    private boolean save(){try{
        double f=parse(fuel),c=parse(consumption),h=parse(hourly),r=parse(rent),g=parse(goal),d=parse(days),hr=parse(hours);
        String b=pass.getText().toString().trim();if(!b.isEmpty()&&parse(pass)<0)throw new Exception();
        if(f<=0||c<=0||h<=0||r<0||g<0||d<1||d>7||d!=(int)d||hr<=0||hr>6)throw new Exception();
        p.edit().putString("fuel",""+f).putString("consumption",""+c).putString("hourly",""+h).putString("rent",""+r).putString("goal",""+g).putString("days",""+(int)d).putString("hours",""+hr).putString("pass",b.replace(',','.')).apply();render();return true;
    }catch(Exception e){Toast.makeText(this,"Confira os parâmetros iniciais",Toast.LENGTH_LONG).show();return false;}}
    private void startCapture(){if(CaptureService.running)return;if(!save())return;
        if(Build.VERSION.SDK_INT>=33&&checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)!=PackageManager.PERMISSION_GRANTED){requestPermissions(new String[]{Manifest.permission.POST_NOTIFICATIONS},NOTIFY);return;}
        consent();
    }
    private void consent(){new AlertDialog.Builder(this).setTitle("Autorizar leitura de ofertas").setMessage("A leitura acontece no aparelho, sem salvar capturas. Escolha apenas o aplicativo de motorista no seletor do Android, quando disponível. Não use em conversas ou dados pessoais. Encerre o monitoramento ao terminar.").setNegativeButton("Cancelar",null).setPositiveButton("Continuar",(d,w)->startActivityForResult(getSystemService(MediaProjectionManager.class).createScreenCaptureIntent(),CAPTURE)).show();}
    @Override public void onRequestPermissionsResult(int req,String[] permissions,int[] results){super.onRequestPermissionsResult(req,permissions,results);if(req==NOTIFY&&results.length>0&&results[0]==PackageManager.PERMISSION_GRANTED)consent();}
    @Override protected void onActivityResult(int req,int result,Intent data){super.onActivityResult(req,result,data);if(req==CAPTURE&&result==RESULT_OK&&data!=null){Intent i=new Intent(this,CaptureService.class).putExtra("result",result).putExtra("consent",data);startForegroundService(i);}}
    @Override protected void onResume(){super.onResume();handler.removeCallbacks(refresh);handler.post(refresh);}
    @Override protected void onPause(){handler.removeCallbacks(refresh);super.onPause();}
    private String val(String key){return p.contains(key)?p.getString(key,"Não lido"):"Não lido";}
    private void render(){if(status==null)return;status.setText(CaptureService.running?"● Monitoramento ativo":"○ Monitoramento parado");status.setTextColor(CaptureService.running?0xff67f79c:0xffeeeeee);
        last.setText("Última análise\n"+val("lastDecision"));
        boolean week=FinanceReader.week().equals(p.getString("financeWeek",""));String trips=week?val("trips"):"Não lido";
        String progress=trips.equals("Não lido")?trips:trips+"/80";
        boolean fuelWeek=FinanceReader.week().equals(p.getString("fuelWeek",""));
        finance.setText("FINANCEIRO — leituras visíveis, não conciliação\nCorridas semanais: "+progress+"\nSaldo Uber exibido: "+val("wallet")+"\nAluguel pendente exibido: "+val("rental")+"\nGanhos semanais exibidos: "+(week?val("earnings"):"Não lido")+"\nDinheiro exibido: "+(week?val("cash"):"Não lido")+"\nDigital exibido: "+(week?val("digital"):"Não lido")+"\nCombustível comprado na semana: "+money(fuelWeek?number(p,"fuelPaid",0):0)+"\nCusto estimado/km: "+money(number(p,"fuel",5.88)/number(p,"consumption",13.7)));
    }
}
