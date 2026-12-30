import SwiftUI

@Observable
@MainActor
final class Loja {
    private(set) var entrou = Sessao.valor != nil
    private(set) var mesAno = MesAno.atual
    private(set) var mes: MesFinancas?
    private(set) var carregando = false
    private(set) var erro: String?
    private(set) var opcoes = Loja.opcoesGuardadas()

    private static let chaveOpcoes = "opcoes"

    private static func opcoesGuardadas() -> Opcoes {
        UserDefaults.standard.data(forKey: chaveOpcoes).flatMap { try? JSONDecoder().decode(Opcoes.self, from: $0) } ?? Opcoes()
    }

    func entrar(email: String, senha: String) async throws {
        try await Servidor.entrar(email: email, senha: senha)
        entrou = true
    }

    func sair() {
        Sessao.valor = nil
        UserDefaults.standard.removeObject(forKey: Self.chaveOpcoes)
        opcoes = Opcoes()
        mes = nil
        mesAno = .atual
        erro = nil
        entrou = false
    }

    func irPara(_ m: MesAno) async {
        mesAno = m
        mes = nil
        await carregar()
    }

    func carregar() async {
        let pedido = mesAno
        carregando = true
        defer { if pedido == mesAno { carregando = false } }
        do {
            let r = try await Servidor.mes(pedido)
            guard entrou, pedido == mesAno else { return } // trocou de mês enquanto carregava
            mes = r
            erro = nil
            opcoes = Opcoes(categorias: r.categorias, contas: r.contas, pessoas: r.pessoas, sugestoes: r.sugestoes)
            UserDefaults.standard.set(try? JSONEncoder().encode(opcoes), forKey: Self.chaveOpcoes)
        } catch {
            guard pedido == mesAno else { return }
            tratar(error)
        }
    }

    func gravar(_ d: Despesa, nova: Bool) async throws {
        do { try await Servidor.gravar(d, nova: nova) } catch { tratarSessao(error); throw error }
        await carregar()
    }

    func excluir(_ d: Despesa) async throws {
        do { try await Servidor.excluir(d.id) } catch { tratarSessao(error); throw error }
        mes?.despesas.removeAll { $0.id == d.id }
        await carregar()
    }

    func enviarComprovante(_ jpeg: Data) async throws -> String {
        do { return try await Servidor.enviarComprovante(jpeg) } catch { tratarSessao(error); throw error }
    }

    private func tratar(_ e: Error) {
        erro = e.localizedDescription
        tratarSessao(e)
    }

    /// Senha trocada no site: volta para a entrada.
    private func tratarSessao(_ e: Error) {
        if case Servidor.Erro.sessao = e { sair() }
    }
}
