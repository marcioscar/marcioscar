import Foundation
import WatchConnectivity

/// Leva a semana de treinos para o app do relógio. Manda sempre que o app carrega a semana e responde
/// quando o relógio pede (o relógio acorda o app do iPhone em segundo plano para isso).
final class ConexaoRelogio: NSObject {
    static let shared = ConexaoRelogio()

    private static let chave = "semanaParaRelogio"
    private var pendente: Data? = UserDefaults.standard.data(forKey: ConexaoRelogio.chave)

    func ativar() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func enviar(_ semana: RespostaSemana) {
        guard let dados = try? JSONEncoder().encode(semana) else { return }
        pendente = dados
        UserDefaults.standard.set(dados, forKey: Self.chave)
        mandarPendente()
    }

    private func mandarPendente() {
        let s = WCSession.default
        guard WCSession.isSupported(), s.activationState == .activated, s.isPaired, s.isWatchAppInstalled,
              let dados = pendente else { return }
        try? s.updateApplicationContext(["semana": dados, "quando": Date()])
    }

    /// Busca a semana no site agora; sem site, devolve a última que tinha.
    private func semanaAtual() async -> Data? {
        if let r = try? await Servidor.buscarSemana() {
            TabelaZonas.atualizar(r.zonas)
            if let d = try? JSONEncoder().encode(r) {
                pendente = d
                UserDefaults.standard.set(d, forKey: Self.chave)
                return d
            }
        }
        return pendente
    }
}

extension ConexaoRelogio: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                             error: Error?) {
        Task { @MainActor in self.mandarPendente() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        // troca de relógio: reativa para o novo
        session.activate()
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.mandarPendente() }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                             replyHandler: @escaping ([String: Any]) -> Void) {
        guard message["pedir"] as? String == "semana" else { replyHandler([:]); return }
        Task { @MainActor in
            if let d = await self.semanaAtual() { replyHandler(["semana": d]) } else { replyHandler([:]) }
        }
    }
}
