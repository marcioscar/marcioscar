import Foundation
import Security

/// Acesso ao site. A sessão fica no Keychain, só neste aparelho e só com ele desbloqueado.
enum Servidor {
    static var endereco: URL {
        #if DEBUG
        if let s = UserDefaults.standard.string(forKey: "endereco"), let u = URL(string: s) { return u }
        #endif
        return URL(string: "https://financeiro.marcioscar.com.br")!
    }

    enum Erro: LocalizedError {
        case sessao(String), site(String), rede

        var errorDescription: String? {
            switch self {
            case .sessao(let m), .site(let m): m
            case .rede: "Sem conexão com o site. Confira a internet e tente de novo."
            }
        }
    }

    private struct Falha: Decodable { var error: String }

    // sem cache nem cookies: nada das finanças fica gravado no iPhone
    private static let rede: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.httpShouldSetCookies = false
        c.urlCache = nil
        return URLSession(configuration: c)
    }()

    private static func pedir(_ caminho: String, consulta: [URLQueryItem] = [], corpo: Data? = nil, tipo: String = "application/json") async throws -> Data {
        var url = endereco.appending(path: caminho)
        if !consulta.isEmpty { url.append(queryItems: consulta) }
        var req = URLRequest(url: url, timeoutInterval: 45)
        if let corpo {
            req.httpMethod = "POST"
            req.httpBody = corpo
            req.setValue(tipo, forHTTPHeaderField: "Content-Type")
        }
        if let s = Sessao.valor { req.setValue("Bearer \(s)", forHTTPHeaderField: "Authorization") }
        let dados: Data, resp: URLResponse
        do { (dados, resp) = try await rede.data(for: req) } catch { throw Erro.rede }
        let codigo = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if (200..<300).contains(codigo) { return dados }
        let mensagem = (try? JSONDecoder().decode(Falha.self, from: dados))?.error
        if codigo == 401 { throw Erro.sessao(mensagem ?? "Entre de novo.") }
        throw Erro.site(mensagem ?? "O site respondeu com erro \(codigo).")
    }

    private static func ler<T: Decodable>(_ tipo: T.Type, _ dados: Data) throws -> T {
        do { return try JSONDecoder().decode(tipo, from: dados) } catch { throw Erro.site("O site respondeu de um jeito inesperado.") }
    }

    static func entrar(email: String, senha: String) async throws {
        struct Resposta: Decodable { var token: String }
        let dados = try await pedir("api/entrar", corpo: try JSONEncoder().encode(["email": email, "senha": senha]))
        Sessao.valor = try ler(Resposta.self, dados).token
    }

    static func mes(_ m: MesAno) async throws -> MesFinancas {
        try ler(MesFinancas.self, try await pedir("api/financas", consulta: [
            URLQueryItem(name: "ano", value: "\(m.ano)"), URLQueryItem(name: "mes", value: "\(m.mes)"),
        ]))
    }

    static func gravar(_ d: Despesa, nova: Bool) async throws {
        struct Corpo: Encodable {
            var acao: String
            var despesa: Despesa
            enum Chave: String, CodingKey { case acao }
            func encode(to e: Encoder) throws {
                try despesa.encode(to: e)
                var c = e.container(keyedBy: Chave.self)
                try c.encode(acao, forKey: .acao)
            }
        }
        _ = try await pedir("api/financas", corpo: try JSONEncoder().encode(Corpo(acao: nova ? "criar" : "editar", despesa: d)))
    }

    static func excluir(_ id: String) async throws {
        _ = try await pedir("api/financas", corpo: try JSONEncoder().encode(["acao": "excluir", "id": id]))
    }

    static func enviarComprovante(_ jpeg: Data) async throws -> String {
        struct Resposta: Decodable { var url: String }
        return try ler(Resposta.self, try await pedir("api/financas/comprovante", corpo: jpeg, tipo: "image/jpeg")).url
    }
}

enum Sessao {
    private static let consulta: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "br.com.marcioscar.financas",
        kSecAttrAccount as String: "sessao",
    ]

    static var valor: String? {
        get {
            var q = consulta
            q[kSecReturnData as String] = true
            var out: CFTypeRef?
            guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
            return String(data: d, encoding: .utf8)
        }
        set {
            SecItemDelete(consulta as CFDictionary)
            guard let novo = newValue else { return }
            var q = consulta
            q[kSecValueData as String] = Data(novo.utf8)
            q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            SecItemAdd(q as CFDictionary, nil)
        }
    }
}
