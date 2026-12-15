import Foundation
import Security

/// Endereço do site e token de acesso, usados pelo app e pelo widget. Os dois ficam no Keychain, no grupo que o
/// app e o widget dividem (ver os .entitlements).
enum Servidor {
    static let enderecoPadrao = "https://financeiro.marcioscar.com.br"
    private static let chaveEndereco = "enderecoServidor"
    private static let contaToken = "treino-api-token"
    private static let contaEndereco = "treino-api-endereco"
    private static let servico = "br.com.marcioscar.treinowatch"

    static var endereco: String {
        // versões antigas guardavam o endereço nos Ajustes do app
        get { ler(contaEndereco) ?? UserDefaults.standard.string(forKey: chaveEndereco) ?? enderecoPadrao }
        set { gravar(newValue, em: contaEndereco) }
    }

    static var token: String? {
        get { ler(contaToken) }
        set { gravar(newValue, em: contaToken) }
    }

    /// Regrava o que versões antigas salvaram: o widget atualiza com o iPhone bloqueado, e o item antigo só abria com ele desbloqueado.
    static func prepararParaWidget() {
        SecItemUpdate(
            consulta(contaToken) as CFDictionary,
            [kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock] as CFDictionary
        )
        if ler(contaEndereco) == nil, let antigo = UserDefaults.standard.string(forKey: chaveEndereco) { endereco = antigo }
    }

    private static func consulta(_ conta: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: servico,
            kSecAttrAccount as String: conta,
        ]
    }

    private static func ler(_ conta: String) -> String? {
        var q = consulta(conta)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    private static func gravar(_ valor: String?, em conta: String) {
        SecItemDelete(consulta(conta) as CFDictionary)
        guard let novo = valor?.trimmingCharacters(in: .whitespacesAndNewlines), !novo.isEmpty else { return }
        var add = consulta(conta)
        add[kSecValueData as String] = Data(novo.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }

    static var configurado: Bool { !(token ?? "").isEmpty }

    enum Erro: LocalizedError {
        case semToken, urlInvalida, token, servidor(Int), rede(String)

        var errorDescription: String? {
            switch self {
            case .semToken: "Configure o token nos Ajustes (engrenagem)."
            case .urlInvalida: "Endereço do site inválido."
            case .token: "Token recusado pelo site. Confira nos Ajustes."
            case .servidor(let c) where c == 503: "O site ainda não tem o TREINO_API_TOKEN configurado."
            case .servidor(let c): "O site respondeu com erro \(c)."
            case .rede(let m): "Sem conexão com o site: \(m)"
            }
        }
    }

    static func buscarSemana() async throws -> RespostaSemana {
        guard let token, !token.isEmpty else { throw Erro.semToken }
        guard let url = URL(string: endereco)?.appendingPathComponent("api/treino-semana"), url.scheme?.hasPrefix("http") == true else {
            throw Erro.urlInvalida
        }
        var req = URLRequest(url: url, timeoutInterval: 20)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        do {
            let (dados, resp) = try await URLSession.shared.data(for: req)
            let codigo = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if codigo == 401 { throw Erro.token }
            guard codigo == 200 else { throw Erro.servidor(codigo) }
            return try JSONDecoder().decode(RespostaSemana.self, from: dados)
        } catch let e as Erro {
            throw e
        } catch let e as DecodingError {
            throw Erro.rede("resposta inesperada (\(e.localizedDescription))")
        } catch {
            throw Erro.rede(error.localizedDescription)
        }
    }

    static func requisicao(_ caminho: String, metodo: String = "GET") throws -> URLRequest {
        guard let token, !token.isEmpty else { throw Erro.semToken }
        guard let url = URL(string: endereco)?.appendingPathComponent(caminho), url.scheme?.hasPrefix("http") == true else {
            throw Erro.urlInvalida
        }
        var req = URLRequest(url: url, timeoutInterval: 60)
        req.httpMethod = metodo
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return req
    }

    static func executar(_ req: URLRequest) async throws -> Data {
        do {
            let (dados, resp) = try await URLSession.shared.data(for: req)
            let codigo = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if codigo == 401 { throw Erro.token }
            guard (200..<300).contains(codigo) else { throw Erro.servidor(codigo) }
            return dados
        } catch let e as Erro {
            throw e
        } catch {
            throw Erro.rede(error.localizedDescription)
        }
    }
}
