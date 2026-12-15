import Foundation

/// Chamadas ao site que só o app faz (o acesso e os treinos da semana ficam em Compartilhado/Servidor.swift).
extension Servidor {
    static func buscarVpontos() async throws -> PainelVpontoApp {
        guard let token, !token.isEmpty else { throw Erro.semToken }
        guard let url = URL(string: endereco)?.appendingPathComponent("api/vpontos"), url.scheme?.hasPrefix("http") == true else {
            throw Erro.urlInvalida
        }
        var req = URLRequest(url: url, timeoutInterval: 30)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        do {
            let (dados, resp) = try await URLSession.shared.data(for: req)
            let codigo = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if codigo == 401 { throw Erro.token }
            guard codigo == 200 else { throw Erro.servidor(codigo) }
            return try JSONDecoder().decode(PainelVpontoApp.self, from: dados)
        } catch let e as Erro {
            throw e
        } catch let e as DecodingError {
            throw Erro.rede("resposta inesperada (\(e.localizedDescription))")
        } catch {
            throw Erro.rede(error.localizedDescription)
        }
    }

    // MARK: Apple Saúde

    /// Data do treino do Saúde mais recente que o site já tem (nil se não tiver nenhum).
    static func maisRecenteSaude() async throws -> Date? {
        struct Resumo: Decodable { var total: Int; var maisRecente: String? }
        let dados = try await executar(try requisicao("api/saude-treinos"))
        let r = try JSONDecoder().decode(Resumo.self, from: dados)
        guard let s = r.maisRecente else { return nil }
        return ISO8601DateFormatter.comFracao.date(from: s) ?? ISO8601DateFormatter().date(from: s)
    }

    struct RespostaEnvio: Decodable { var criados: Int; var atualizados: Int; var descartados: Int }

    static func enviarTreinosSaude(_ treinos: [TreinoSaudePayload]) async throws -> RespostaEnvio {
        var req = try requisicao("api/saude-treinos", metodo: "POST")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        struct Corpo: Encodable { var treinos: [TreinoSaudePayload] }
        req.httpBody = try enc.encode(Corpo(treinos: treinos))
        let dados = try await executar(req)
        return try JSONDecoder().decode(RespostaEnvio.self, from: dados)
    }
}

extension Servidor {
    // MARK: Resultados das corridas

    static func listarCorridas(limite: Int = 25) async throws -> [ResumoCorrida] {
        var req = try requisicao("api/corridas-relogio")
        req.url = req.url.flatMap { URL(string: $0.absoluteString + "?limite=\(limite)") }
        let dados = try await executar(req)
        return try JSONDecoder().decode(ListaCorridas.self, from: dados).corridas
    }

    /// Pede ao site a análise por IA de uma corrida já enviada (identificada pelo UUID do Saúde).
    static func analisarCorrida(id: String) async throws {
        var req = try requisicao("api/analisar-corrida", metodo: "POST")
        req.timeoutInterval = 180
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["healthId": id])
        _ = try await executar(req)
    }

    static func buscarResultado(id: String) async throws -> ResultadoCorrida {
        var req = try requisicao("api/corridas-relogio")
        req.url = req.url.flatMap { URL(string: $0.absoluteString + "?id=\(id)") }
        let dados = try await executar(req)
        return try JSONDecoder().decode(ResultadoCorrida.self, from: dados)
    }
}

extension ISO8601DateFormatter {
    static let comFracao: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
}
