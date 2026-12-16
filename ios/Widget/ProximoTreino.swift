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

/// Quilômetros da semana (segunda a domingo): corridos e planejados.
struct VolumeSemana {
    var feitoKm: Double
    /// 0 quando não há corrida planejada na semana
    var planejadoKm: Double
}

struct EntradaTreino: TimelineEntry {
    var date: Date
    var estado: EstadoWidget
    var volume: VolumeSemana? = nil
}

/// Última resposta do site, guardada para o widget não ficar vazio sem internet.
struct SemanaGuardada: Codable {
    var fim: String
    var sessoes: [Sessao]
    /// dias (yyyy-MM-dd) em que já houve corrida
    var diasCorridos: [String]
    /// km corridos na semana; nil quando ainda não deu para saber
    var kmCorridos: Double? = nil

    private static let chave = "semanaGuardada"

    static func ler() -> SemanaGuardada? {
        UserDefaults.standard.data(forKey: chave).flatMap { try? JSONDecoder().decode(SemanaGuardada.self, from: $0) }
    }

    func guardar() {
        if let d = try? JSONEncoder().encode(self) { UserDefaults.standard.set(d, forKey: Self.chave) }
    }

    func entrada(em momento: Date) -> EntradaTreino {
        EntradaTreino(date: momento, estado: estado(em: momento), volume: volume(em: momento))
    }

    private func volume(em momento: Date) -> VolumeSemana? {
        guard let kmCorridos, Sessao.chave(momento) <= fim else { return nil }
        return VolumeSemana(feitoKm: kmCorridos, planejadoKm: sessoes.filter { !$0.ehMusculacao }.reduce(0) { $0 + $1.distanciaKm })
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
        SemanaGuardada.exemplo.entrada(em: Date())
    }

    func getSnapshot(in context: Context, completion: @escaping (EntradaTreino) -> Void) {
        // na galeria de widgets aparece um treino de exemplo quando não há nada guardado
        let guardada = SemanaGuardada.ler()
        if context.isPreview, guardada?.sessoes.isEmpty ?? true {
            completion(placeholder(in: context))
        } else {
            completion(guardada?.entrada(em: Date()) ?? EntradaTreino(date: Date(), estado: .semDados))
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
            let entradas = [agora, meiaNoite].map { semana?.entrada(em: $0) ?? EntradaTreino(date: $0, estado: .semDados) }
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
        var nova = SemanaGuardada(fim: semana.fim, sessoes: r.sessoes, diasCorridos: [])
        if let corridas = await corridasRecentes() {
            // menos de 1 km é registro por engano
            nova.diasCorridos = corridas.filter { $0.metros >= 1000 }.map(\.dia)
            nova.kmCorridos = corridas.filter { $0.dia >= semana.inicio && $0.dia <= semana.fim }.reduce(0) { $0 + $1.metros } / 1000
        } else if let antiga = SemanaGuardada.ler() {
            // se esta busca falhar, vale o que já estava guardado: o widget ainda mostra o treino
            nova.diasCorridos = antiga.diasCorridos
            if antiga.fim == nova.fim { nova.kmCorridos = antiga.kmCorridos }
        }
        return nova
    }

    /// As últimas corridas que chegaram ao site (30 sobram para uma semana); nil se a busca falhar.
    private func corridasRecentes() async -> [(dia: String, metros: Double)]? {
        guard var req = try? Servidor.requisicao("api/corridas-relogio") else { return nil }
        req.url?.append(queryItems: [URLQueryItem(name: "limite", value: "30")])
        guard let dados = try? await Servidor.executar(req),
              let lista = try? JSONDecoder().decode(Corridas.self, from: dados).corridas else { return nil }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return lista.compactMap { c in iso.date(from: c.dataInicio).map { (Sessao.chave($0), c.distanciaM) } }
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
        return SemanaGuardada(fim: dia(7), sessoes: [tiros, longao], diasCorridos: [], kmCorridos: 12.4)
    }
}
