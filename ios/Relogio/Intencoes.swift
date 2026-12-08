import AppIntents

/// O que o botão de ação começa: o treino de hoje (se houver) ou uma corrida livre.
enum EstiloCorrida: String, AppEnum {
    case treinoDeHoje
    case corridaLivre

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Corrida"
    static let caseDisplayRepresentations: [EstiloCorrida: DisplayRepresentation] = [
        .treinoDeHoje: "Treino de hoje",
        .corridaLivre: "Corrida livre",
    ]
}

/// Aparece em Ajustes › Botão de Ação › Exercício. 1º toque: abre e liga o GPS. 2º toque: começa.
struct ComecarCorrida: StartWorkoutIntent {
    static let title: LocalizedStringResource = "Começar corrida"

    @Parameter(title: "Corrida")
    var workoutStyle: EstiloCorrida

    init() {}

    static var suggestedWorkouts: [ComecarCorrida] {
        [ComecarCorrida(style: .treinoDeHoje), ComecarCorrida(style: .corridaLivre)]
    }

    var displayRepresentation: DisplayRepresentation {
        EstiloCorrida.caseDisplayRepresentations[workoutStyle] ?? "Corrida"
    }

    func perform() async throws -> some IntentResult {
        await Gravador.shared.botaoDeAcao(treinoDeHoje: workoutStyle == .treinoDeHoje)
        return .result()
    }
}
