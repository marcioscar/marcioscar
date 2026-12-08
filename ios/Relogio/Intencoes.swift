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
        return .result(actionButtonIntent: ApertoDeAcao())
    }
}

/// Botão lateral + botão de ação juntos (e "pausar treino" pela Siri).
struct PausarCorrida: PauseWorkoutIntent {
    static let title: LocalizedStringResource = "Pausar corrida"
    init() {}

    func perform() async throws -> some IntentResult {
        Gravador.shared.pausar()
        return .result()
    }
}

/// Os dois botões de novo retomam.
struct RetomarCorrida: ResumeWorkoutIntent {
    static let title: LocalizedStringResource = "Retomar corrida"
    init() {}

    func perform() async throws -> some IntentResult {
        Gravador.shared.retomar()
        return .result()
    }
}

/// Os apertos seguintes do botão de ação, com o treino já aberto: iniciar (na espera),
/// próximo passo (treino guiado) ou volta (corrida livre). O sistema só chama isso
/// porque `ComecarCorrida` devolve este intent como o "próximo" do botão.
struct ApertoDeAcao: AppIntent {
    static let title: LocalizedStringResource = "Próximo passo"
    static let isDiscoverable = false
    init() {}

    func perform() async throws -> some IntentResult {
        await Gravador.shared.botaoDeAcao(treinoDeHoje: true)
        return .result(actionButtonIntent: ApertoDeAcao())
    }
}
