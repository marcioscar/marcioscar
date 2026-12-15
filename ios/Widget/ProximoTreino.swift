import Foundation
import WidgetKit

/// O que o widget mostra num dado momento.
enum EstadoWidget {
    /// `extras`: outros treinos do mesmo dia (corrida e musculação podem coexistir)
    case treino(Sessao, extras: [Sessao], seguinte: Sessao?)
    case semTreinos(String)
    case semToken
    case semDados
}

struct EntradaTreino: TimelineEntry {
    var date: Date
    var estado: EstadoWidget
}

/// Última resposta do site, guardada para o widget não ficar vazio sem internet.
struct SemanaGuardada: Codable {
    var fim: String
    var sessoes: [Sessao]
    /// dias (yyyy-MM-dd) em que já houve corrida
    var diasCorridos: [String]

    private static let chave = "semanaGuardada"

    static func ler() -> SemanaGuardada? {
        UserDefaults.standard.data(forKey: chave).flatMap { try? JSONDecoder().decode(SemanaGuardada.self, from: $0) }
    }

    func guardar() {
        if let d = try? JSONEncoder().encode(self) { UserDefaults.standard.set(d, forKey: Self.chave) }
    }

    func estado(em momento: Date) -> EstadoWidget {
        let hoje = Sessao.chave(momento)
        guard hoje <= fim else { return .semDados }
        // corrida de hoje já feita sai; a musculação do dia continua (o site não diz se ela foi feita)
        let futuras = sessoes
            .filter { $0.data >= hoje && !($0.data == hoje && !$0.ehMusculacao && diasCorridos.contains(hoje)) }
            .sorted { ($0.data, $0.ehMusculacao ? 1 : 0) < ($1.data, $1.ehMusculacao ? 1 : 0) }
        guard let proxima = futuras.first else {
            return .semTreinos(sessoes.isEmpty ? "Nenhum treino nesta semana" : "Semana concluída")
        }
        let extras = futuras.dropFirst().filter { $0.data == proxima.data }
        return .treino(proxima, extras: Array(extras), seguinte: futuras.first { $0.data > proxima.data })
    }
}

struct ProvedorTreino: TimelineProvider {
    func placeholder(in context: Context) -> EntradaTreino {
        EntradaTreino(date: Date(), estado: SemanaGuardada.exemplo.estado(em: Date()))
    }

    func getSnapshot(in context: Context, completion: @escaping (EntradaTreino) -> Void) {
        // na galeria de widgets aparece um treino de exemplo quando não há nada guardado
        let guardada = SemanaGuardada.ler()
        if context.isPreview, guardada?.sessoes.isEmpty ?? true {
            completion(placeholder(in: context))
        } else {
            completion(EntradaTreino(date: Date(), estado: guardada?.estado(em: Date()) ?? .semDados))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<EntradaTreino>) -> Void) {
        Task {
            let agora = Date()
            guard Servidor.configurado else {
                // o app manda atualizar assim que o token é salvo
                completion(Timeline(entries: [EntradaTreino(date: agora, estado: .semToken)], policy: .after(agora + 6 * 3600)))
                return
            }
            let nova = await buscar()
            nova?.guardar()
            let semana = nova ?? SemanaGuardada.ler()

            // uma entrada agora e outra na virada do dia
            let meiaNoite = Calendar.current.startOfDay(for: agora + 86_400)
            let entradas = [agora, meiaNoite].map { EntradaTreino(date: $0, estado: semana?.estado(em: $0) ?? .semDados) }
            let espera: TimeInterval = nova == nil ? 30 * 60 : 2 * 3600
            completion(Timeline(entries: entradas, policy: .after(min(agora + espera, meiaNoite + 60))))
        }
    }

    private struct Corridas: Decodable {
        struct Item: Decodable { var dataInicio: String; var distanciaM: Double }
        var corridas: [Item]
    }

    private func buscar() async -> SemanaGuardada? {
        guard let r = try? await Servidor.buscarSemana(), let semana = r.semana else { return nil }
        TabelaZonas.atualizar(r.zonas)
        return SemanaGuardada(fim: semana.fim, sessoes: r.sessoes, diasCorridos: await diasCorridos())
    }

    /// Se esta busca falhar, vale o que já estava guardado: o widget ainda mostra o treino.
    private func diasCorridos() async -> [String] {
        do {
            var req = try Servidor.requisicao("api/corridas-relogio")
            req.url?.append(queryItems: [URLQueryItem(name: "limite", value: "5")])
            let lista = try JSONDecoder().decode(Corridas.self, from: try await Servidor.executar(req)).corridas
            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            // menos de 1 km é registro por engano
            return lista.filter { $0.distanciaM >= 1000 }.compactMap { iso.date(from: $0.dataInicio) }.map(Sessao.chave)
        } catch {
            return SemanaGuardada.ler()?.diasCorridos ?? []
        }
    }
}

extension SemanaGuardada {
    /// Semana de exemplo: galeria de widgets e prévias.
    static var exemplo: SemanaGuardada {
        let hoje = Date()
        func dia(_ n: Int) -> String { Sessao.chave(hoje + Double(n) * 86_400) }
        let tiros = Sessao(
            id: "ex-1", data: dia(0), titulo: "Tiros 6 × 800 m", tipo: .tiros,
            aquecimento: Etapa(papel: .aquecimento, distanciaM: 2000, zona: .z1),
            blocos: [Bloco(repeticoes: 6, etapas: [
                Etapa(papel: .trabalho, distanciaM: 800, zona: .z5),
                Etapa(papel: .recuperacao, tempoSeg: 120, zona: .z1),
            ])],
            desaquecimento: Etapa(papel: .desaquecimento, distanciaM: 1500, zona: .z1)
        )
        let longao = Sessao(
            id: "ex-2", data: dia(2), titulo: "Longão 18 km", tipo: .longao,
            blocos: [Bloco(repeticoes: 1, etapas: [Etapa(papel: .trabalho, distanciaM: 18_000, zona: .z2)])]
        )
        return SemanaGuardada(fim: dia(7), sessoes: [tiros, longao], diasCorridos: [])
    }
}
