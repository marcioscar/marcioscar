import SwiftUI
import WatchConnectivity

/// Treinos da semana no relógio. Chegam do app do iPhone (que busca no site) e ficam guardados aqui,
/// para funcionar mesmo sem o iPhone por perto.
@Observable
final class TreinosRelogio: NSObject {
    static let shared = TreinosRelogio()

    private(set) var sessoes: [Sessao] = []
    private(set) var atualizadoEm: Date?
    private(set) var buscando = false

    private static let chave = "semanaRecebida"
    private static let chaveData = "semanaRecebidaEm"

    var calendario: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.firstWeekday = 2
        c.locale = Locale(identifier: "pt_BR")
        return c
    }

    var hoje: [Sessao] { sessoes.filter { calendario.isDateInToday($0.dataComoDate) } }
    var proximas: [Sessao] {
        let amanha = calendario.date(byAdding: .day, value: 1, to: calendario.startOfDay(for: Date()))!
        return sessoes.filter { $0.dataComoDate >= amanha }
    }

    func ativar() {
        if let d = UserDefaults.standard.data(forKey: Self.chave) {
            aplicar(d, em: UserDefaults.standard.object(forKey: Self.chaveData) as? Date)
        }
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Pede a semana ao iPhone (que busca no site na hora). Sem iPhone por perto, fica o que já está guardado.
    func atualizar() {
        let s = WCSession.default
        guard s.activationState == .activated, s.isReachable else { return }
        buscando = true
        s.sendMessage(["pedir": "semana"], replyHandler: { resposta in
            let dados = resposta["semana"] as? Data
            Task { @MainActor in
                self.buscando = false
                if let dados { self.aplicar(dados, em: Date()) }
            }
        }, errorHandler: { _ in
            Task { @MainActor in self.buscando = false }
        })
    }

    fileprivate func aplicar(_ dados: Data, em data: Date?) {
        guard let r = try? JSONDecoder().decode(RespostaSemana.self, from: dados) else { return }
        TabelaZonas.atualizar(r.zonas)
        sessoes = r.sessoes.filter { !$0.ehMusculacao }.sorted { $0.data < $1.data }
        atualizadoEm = data
        UserDefaults.standard.set(dados, forKey: Self.chave)
        UserDefaults.standard.set(data, forKey: Self.chaveData)
    }
}

extension TreinosRelogio: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                             error: Error?) {
        let contexto = session.receivedApplicationContext["semana"] as? Data
        let quando = session.receivedApplicationContext["quando"] as? Date
        Task { @MainActor in
            if let contexto, let quando, quando > (self.atualizadoEm ?? .distantPast) { self.aplicar(contexto, em: quando) }
            self.atualizar()
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let dados = applicationContext["semana"] as? Data else { return }
        let quando = applicationContext["quando"] as? Date ?? Date()
        Task { @MainActor in self.aplicar(dados, em: quando) }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        guard session.isReachable else { return }
        Task { @MainActor in
            // iPhone apareceu e a semana guardada é de mais de 1 h atrás: atualiza
            if Date().timeIntervalSince(self.atualizadoEm ?? .distantPast) > 3600 { self.atualizar() }
        }
    }
}
