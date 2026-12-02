import Foundation

struct RadarJourneyAdvice {
    enum Action: String { case verify = "Conferir dados", continueWork = "Continuar com critério", finish = "Meta atingida", rest = "Encerrar ou descansar" }
    let action: Action
    let detail: String
    static func evaluate(plan: RadarWeeklyPlan, pace: RadarFinancialPace?, officialTrips: Int?, reconciledContribution: Double?, todayHours: Double) -> Self {
        if todayHours.isFinite && todayHours >= min(6, plan.hoursPerDay) {
            return .init(action: .rest, detail: "Limite planejado de tempo acompanhado atingido. Priorize descanso; confira o tempo online oficial.")
        }
        guard let pace, let contribution = reconciledContribution, contribution.isFinite else {
            return .init(action: .verify, detail: "Faltam dados conciliados para recomendar encerramento financeiro.")
        }
        let requiresTrips = plan.ownership == nil || plan.ownership == .rented
        if contribution >= pace.weeklyBudget && (!requiresTrips || (officialTrips ?? 0) >= 80) {
            return .init(action: .finish, detail: "Orçamento semanal coberto na estimativa conciliada. Confira despesas restantes antes de encerrar.")
        }
        return .init(action: .continueWork, detail: "Priorize ofertas rentáveis; acompanhe o orçamento restante sem aumentar a jornada planejada.")
    }
}
