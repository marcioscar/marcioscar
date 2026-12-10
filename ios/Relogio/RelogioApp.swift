import SwiftUI
import WatchKit

@main
struct RelogioApp: App {
    @WKApplicationDelegateAdaptor private var delegado: Delegado

    var body: some Scene {
        WindowGroup {
            Raiz()
        }
    }
}

final class Delegado: NSObject, WKApplicationDelegate {
    func applicationDidFinishLaunching() {
        TreinosRelogio.shared.ativar()
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-demo") { Gravador.shared.demo() }
        if ProcessInfo.processInfo.arguments.contains("-demoLivre") { Gravador.shared.demo(livre: true) }
        // simula o botão de ação (para testar no simulador)
        if ProcessInfo.processInfo.arguments.contains("-acao") {
            Task {
                try? await Task.sleep(for: .seconds(2))
                await Gravador.shared.botaoDeAcao(treinoDeHoje: true)
            }
        }
        // treino intervalado de teste (o GPS simulado é controlado de fora, pelo simctl)
        if ProcessInfo.processInfo.arguments.contains("-simularTiros") {
            let tiros = Sessao(id: "sim-tiros", data: "2026-12-10", titulo: "Teste · 3 × 300 m", tipo: .tiros,
                               aquecimento: Etapa(papel: .aquecimento, distanciaM: 200, paceRapidoSeg: 330, paceLentoSeg: 375),
                               blocos: [Bloco(repeticoes: 3, etapas: [
                                   Etapa(papel: .trabalho, distanciaM: 300, paceRapidoSeg: 250, paceLentoSeg: 265),
                                   Etapa(papel: .recuperacao, tempoSeg: 30)])],
                               desaquecimento: Etapa(papel: .desaquecimento, distanciaM: 150, paceRapidoSeg: 330, paceLentoSeg: 390))
            Task {
                try? await Task.sleep(for: .seconds(2))
                await Gravador.shared.comecar(tiros)
                try? await Task.sleep(for: .seconds(3))
                await Gravador.shared.iniciar()
            }
        }
        // corrida de teste: começa, corre 40 s, salva e registra os pontos do mapa no log
        if ProcessInfo.processInfo.arguments.contains("-testeRota") {
            Task {
                try? await Task.sleep(for: .seconds(2))
                await Gravador.shared.comecar(nil)
                try? await Task.sleep(for: .seconds(3))
                await Gravador.shared.iniciar()
                try? await Task.sleep(for: .seconds(40))
                await Gravador.shared.terminar(salvar: true)
            }
        }
        #endif
    }

    /// O relógio reabre o app quando ele cai no meio de uma corrida.
    func handleActiveWorkoutRecovery() {
        Gravador.shared.recuperar()
    }
}

struct Raiz: View {
    private let gravador = Gravador.shared

    var body: some View {
        Group {
            if gravador.estado == .aguardando {
                TelaEspera()
            } else if gravador.emAndamento || gravador.estado == .terminando {
                TelaCorrida()
            } else if let r = gravador.resumo, gravador.estado == .terminado {
                TelaResumo(resumo: r) { gravador.fecharResumo() }
            } else {
                TelaInicio()
            }
        }
        .task { await gravador.pedirPermissoes() }
    }
}
