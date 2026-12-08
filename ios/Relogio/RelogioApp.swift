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
        // simula o botão de ação (para testar no simulador)
        if ProcessInfo.processInfo.arguments.contains("-acao") {
            Task {
                try? await Task.sleep(for: .seconds(2))
                await Gravador.shared.botaoDeAcao(treinoDeHoje: true)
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
