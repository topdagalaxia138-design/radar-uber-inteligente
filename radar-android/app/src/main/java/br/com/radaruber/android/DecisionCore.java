package br.com.radaruber.android;

import java.util.*;
import java.util.regex.*;
import java.text.Normalizer;

final class DecisionCore {
    enum Platform { UBER, NINETY_NINE, INDRIVE }
    enum Verdict { PEGAR, ATENCAO, NAO_PEGAR }
    record Offer(Platform platform, double fare, double pickupMin, double pickupKm, double tripMin, double tripKm) {
        double minutes(){ return pickupMin+tripMin; }
        double km(){ return pickupKm+tripKm; }
    }
    record Decision(Verdict verdict, double net, double hourly, double perMin, double perKm) {}
    private static final Pattern MONEY=Pattern.compile("R\\$\\s*(\\d{1,4}(?:\\.\\d{2})?)(?![\\d.])",Pattern.CASE_INSENSITIVE);
    private static final Pattern METRICS=Pattern.compile("(\\d+(?:\\.\\d+)?)\\s*min(?:utos?)?\\s*[•·.\\-–—]?\\s*\\(?\\s*(\\d+(?:\\.\\d+)?)\\s*km\\)?",Pattern.CASE_INSENSITIVE);
    private static final Set<String> UBER=Set.of("uber","uberx","uber x","uber driver","uber comfort","uberx exclusivo","uber x exclusivo","comfort","priority");
    private static final Set<String> N99=Set.of("99","99pop","99 pop","99 motorista","99plus","99 plus","99negocia");
    private static final Set<String> IN=Set.of("indrive","in drive","indrive motorista");
    static String fold(String s) { return Normalizer.normalize(s,Normalizer.Form.NFD).replaceAll("\\p{M}","").toLowerCase(Locale.ROOT).trim(); }
    static List<String> lines(String s) { List<String> out=new ArrayList<>();for(String l:s.replace('\u00a0',' ').split("\\R")) if(!l.trim().isEmpty()) out.add(fold(l));return out; }
    static Platform platform(List<String> lines) {
        EnumSet<Platform> p=EnumSet.noneOf(Platform.class);
        for(String l:lines){ if(UBER.contains(l))p.add(Platform.UBER);if(N99.contains(l))p.add(Platform.NINETY_NINE);if(IN.contains(l))p.add(Platform.INDRIVE); }
        return p.size()==1?p.iterator().next():null;
    }
    static Offer parse(String text) {
        List<String> lines=lines(text);
        Platform p=platform(lines);
        if(p==null || lines.stream().anyMatch(l->l.contains("radar inteligente")||l.equals("viagem concluida")))return null;
        boolean action=lines.stream().anyMatch(l->Set.of("aceitar","aceitar corrida","aceitar viagem").contains(l)||(p==Platform.UBER&&l.equals("tenho interesse")));
        if(!action)return null;
        String norm=text.replace('\u00a0',' ').replace(',','.');
        Matcher m=MONEY.matcher(norm);List<Double> fares=new ArrayList<>();
        while(m.find()){
            if(Pattern.compile("^\\s*/\\s*(km|min|h)\\b",Pattern.CASE_INSENSITIVE).matcher(norm.substring(m.end())).find())continue;
            fares.add(Double.parseDouble(m.group(1)));
        }
        if(fares.size()!=1||fares.get(0)<=0)return null;
        List<double[]> rows=new ArrayList<>();double[] pickup=null,trip=null;
        for(String line:lines){
            Matcher mm=METRICS.matcher(line.replace(',','.'));if(!mm.find())continue;
            double[] v={Double.parseDouble(mm.group(1)),Double.parseDouble(mm.group(2))};if(mm.find())return null;
            if(!Double.isFinite(v[0])||!Double.isFinite(v[1])||v[0]<0||v[1]<0)return null;
            rows.add(v);
            if(line.contains("buscar")||line.contains("embarque")||line.contains("ate o passageiro")){if(pickup!=null)return null;pickup=v;}
            else if(line.contains("destino")||line.contains("viagem")||line.contains("chegada")){if(trip!=null)return null;trip=v;}
        }
        if(rows.size()!=2)return null;
        if(pickup==null||trip==null){if(p!=Platform.UBER||!lines.stream().anyMatch(l->l.matches("(uber\\s*x|(?:uber\\s+)?comfort|priority)(\\s+exclusivo)?")))return null;pickup=rows.get(0);trip=rows.get(1);}
        if(pickup==trip||trip[0]<=0||trip[1]<=0)return null;
        return new Offer(p,fares.get(0),pickup[0],pickup[1],trip[0],trip[1]);
    }
    static Decision evaluate(Offer o,double fuel,double hourly,double repositionKm,double repositionMin) {
        if(o==null||!Double.isFinite(fuel)||fuel<=0||!Double.isFinite(hourly)||hourly<=0||!Double.isFinite(repositionKm)||!Double.isFinite(repositionMin)||repositionKm<0||repositionMin<0||o.minutes()<=0||o.km()<=0)return null;
        double km=o.km()+repositionKm,minutes=o.minutes()+repositionMin,net=o.fare()-km*fuel,rate=net*60/minutes;
        Verdict v=net<=0?Verdict.NAO_PEGAR:rate>=hourly?Verdict.PEGAR:rate>=hourly*.9?Verdict.ATENCAO:Verdict.NAO_PEGAR;
        return new Decision(v,net,rate,net/minutes,net/km);
    }
    static double target(double base,double rental,double pass,double monthlyGoal,int days,double hours){
        if(!Double.isFinite(base)||base<=0||!Double.isFinite(rental)||rental<0||!Double.isFinite(pass)||pass<0||!Double.isFinite(monthlyGoal)||monthlyGoal<0||days<1||days>7||!Double.isFinite(hours)||hours<=0||hours>6)return base;
        return Math.max(base,(rental+pass+monthlyGoal*12/52)/(days*hours));
    }
}
