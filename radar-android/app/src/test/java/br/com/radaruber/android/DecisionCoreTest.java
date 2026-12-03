package br.com.radaruber.android;
import org.junit.Test;
import static org.junit.Assert.*;
public class DecisionCoreTest {
    @Test public void offer65(){var o=DecisionCore.parse("UberX\nR$ 65,00\n5 min (3 km)\n33 min (25,7 km)\nAceitar");assertNotNull(o);var d=DecisionCore.evaluate(o,.307,40,0,0);assertEquals(DecisionCore.Verdict.PEGAR,d.verdict());assertEquals(56.1891,d.net(),.001);assertEquals(38,o.minutes(),.001);}
    @Test public void rejectLongPickup(){var o=DecisionCore.parse("UberX\nR$ 15,02\n16 min (12,3 km)\n3 min (1,1 km)\nAceitar");assertNotNull(o);assertEquals(DecisionCore.Verdict.NAO_PEGAR,DecisionCore.evaluate(o,.307,40,0,0).verdict());}
    @Test public void shortProfitable(){var o=DecisionCore.parse("UberX\nR$ 8,00\n1 min (0,4 km)\n5 min (1,6 km)\nAceitar");assertEquals(DecisionCore.Verdict.PEGAR,DecisionCore.evaluate(o,.307,40,0,0).verdict());}
    @Test public void ambiguousFare(){assertNull(DecisionCore.parse("UberX\nR$ 65,00\nR$ 33,00\n5 min (3 km)\n33 min (25,7 km)\nAceitar"));}
    @Test public void unknownApp(){assertNull(DecisionCore.parse("WhatsApp\nR$ 65,00\n5 min (3 km)\n33 min (25,7 km)\nAceitar"));}
    @Test public void external(){assertNotNull(DecisionCore.parse("99Pop\nR$ 30,00\nBuscar 5 min (3 km)\nDestino 15 min (10 km)\nAceitar"));}
    @Test public void externalUnlabeledRejected(){assertNull(DecisionCore.parse("99Pop\nR$ 30,00\n5 min (3 km)\n15 min (10 km)\nAceitar"));}
    @Test public void count(){var r=FinanceReader.parse("Uber\nGanhos\nEsta semana\n31 viagens\nGanhos totais\nR$ 500,00");assertNotNull(r);assertEquals(Integer.valueOf(31),r.trips());assertEquals(500,r.earnings(),.001);}
    @Test public void noSelectedDay(){assertNull(FinanceReader.parse("Uber\nGanhos\nEstatísticas\n31 viagens"));}
    @Test public void wallet(){var r=FinanceReader.parse("Uber\nCarteira\nSaldo atual\n-R$ 726,71");assertEquals(-726.71,r.wallet(),.001);}
    @Test public void unknownPass(){assertEquals(40,DecisionCore.target(40,832.22,-1,900,6,6),.001);}
    @Test public void weeklyTarget(){assertEquals((832.22+252+900*12.0/52)/24,DecisionCore.target(40,832.22,252,900,4,6),.001);}
}
