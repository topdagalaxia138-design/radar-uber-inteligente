package br.com.radaruber.android;
import java.util.*;
import java.util.regex.*;
import java.time.*;
final class FinanceReader {
    record Reading(Integer trips,Double earnings,Double wallet,Double rental,Double cash,Double digital){}
    static String week(){return LocalDate.now(ZoneId.of("America/Sao_Paulo")).with(java.time.temporal.TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY)).toString();}
    static Double currency(String s){
        Matcher m=Pattern.compile("^\\s*(-?)\\s*r\\$\\s*(-?)\\s*((?:\\d{1,3}(?:\\.\\d{3})+,\\d{2})|(?:\\d+[,\\.]\\d{2}))\\s*$").matcher(s.replace('−','-'));
        if(!m.matches()||(!m.group(1).isEmpty()&&!m.group(2).isEmpty()))return null;
        String n=m.group(3);if(n.contains(","))n=n.replace(".","").replace(',','.');
        double v=Double.parseDouble(n);return m.group(1).isEmpty()&&m.group(2).isEmpty()?v:-v;
    }
    static Double field(List<String> l,String...labels){List<Double> values=new ArrayList<>();for(int i=0;i<l.size();i++)for(String label:labels){
        String line=l.get(i);String s=null;
        if((line.equals(label)||line.equals(label+":"))&&i+1<l.size())s=l.get(i+1);
        else if(line.startsWith(label+":")||line.startsWith(label+" r$")||line.startsWith(label+" -r$"))s=line.substring(label.length()).replaceFirst("^:\\s*","").trim();
        if(s!=null){Double v=currency(s);if(v!=null)values.add(v);}
    }return values.size()==1?values.get(0):null;}
    static Integer count(List<String> l){
        Set<Integer> values=new HashSet<>();Pattern p=Pattern.compile("(?<![\\d.,])(\\d{1,4})\\s+viagens\\b");
        for(int i=0;i<l.size();i++){String line=l.get(i);Matcher m=p.matcher(line);while(m.find())values.add(Integer.parseInt(m.group(1)));
            if(Set.of("viagens","viagens concluidas","corridas concluidas").contains(line)&&i+1<l.size()&&l.get(i+1).matches("\\d{1,4}"))values.add(Integer.parseInt(l.get(i+1)));}
        return values.size()==1?values.iterator().next():null;
    }
    static Reading parse(String text){
        List<String> l=DecisionCore.lines(text);
        if(DecisionCore.platform(l)!=DecisionCore.Platform.UBER||l.stream().anyMatch(x->x.contains("radar")||x.equals("aceitar")||x.equals("tenho interesse")))return null;
        boolean wallet=l.contains("carteira")||l.contains("saldo")||l.stream().anyMatch(x->x.startsWith("saldo •")||x.startsWith("saldo ·"));
        boolean rental=wallet||l.contains("aluguel")||l.contains("retencao de aluguel");
        boolean earnings=l.contains("ganhos")||l.contains("resumo dos ganhos")||l.contains("detalhes dos ganhos")||l.contains("estatisticas");
        // V1 deliberately accepts only explicit current-week scope, not a chart date or ambiguous selected day.
        boolean current=(l.contains("esta semana")||l.contains("semana atual"))&&!l.contains("semana passada")&&!l.contains("ultima semana")&&!l.stream().anyMatch(x->x.matches(".*\\d{1,2}\\s+de\\s+(jan|fev|mar|abr|mai|jun|jul|ago|set|out|nov|dez).*[-–].*"));
        boolean week=earnings&&current;
        Double balance=wallet?field(l,"saldo atual","saldo disponivel","saldo pendente de","saldo"):null;
        if(wallet&&balance==null){List<Double> amounts=new ArrayList<>();for(String line:l)if(line.startsWith("saldo •")||line.startsWith("saldo ·")){Double v=currency(line.substring(7));if(v!=null)amounts.add(v);}if(amounts.size()==1)balance=amounts.get(0);}
        Reading r=new Reading(week?count(l):null,week?field(l,"ganhos totais","total de ganhos","ganhos liquidos"):null,balance,rental?field(l,"saldo devedor do aluguel","aluguel pendente"):null,week?field(l,"dinheiro recebido","recebido em dinheiro"):null,week?field(l,"ganhos em pagamentos digitais","ganhos digitais"):null);
        return r.equals(new Reading(null,null,null,null,null,null))?null:r;
    }
}
