import LocalAuthentication
import SwiftUI

/// Pede Face ID (ou o código do iPhone) ao abrir e depois de um minuto fora do app.
@Observable
@MainActor
final class Cadeado {
    private(set) var aberto = false
    private(set) var erro: String?
    private var pedindo = false
    private var saiuEm: Date?
    private static let tolerancia: TimeInterval = 60

    func saiu() { saiuEm = .now }

    func voltou() {
        if let s = saiuEm, Date.now.timeIntervalSince(s) > Self.tolerancia { aberto = false }
        saiuEm = nil
    }

    /// Acabou de digitar a senha: não precisa do Face ID em seguida.
    func abrirDepoisDaSenha() { aberto = true }

    func destrancar() async {
        guard !aberto, !pedindo else { return }
        pedindo = true
        defer { pedindo = false }
        let ctx = LAContext()
        var e: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &e) else {
            // sem código no iPhone não há como conferir quem é
            erro = "Ative um código de acesso no iPhone para abrir as finanças."
            return
        }
        do {
            aberto = try await ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Abrir as suas finanças")
            erro = nil
        } catch {
            erro = nil // cancelou: o botão continua na tela
        }
    }
}

struct CapaView: View {
    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            Image(systemName: "lock.fill").font(.system(size: 44)).foregroundStyle(.secondary)
        }
        .accessibilityHidden(true)
    }
}

struct TrancadoView: View {
    @Environment(Cadeado.self) private var cadeado
    @Environment(Loja.self) private var loja
    @Environment(\.scenePhase) private var fase

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "lock.fill").font(.system(size: 44)).foregroundStyle(.secondary)
            Text("Finanças trancadas").font(.title3.weight(.semibold))
            if let e = cadeado.erro { Text(e).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center) }
            Button("Desbloquear") { Task { await cadeado.destrancar() } }
                .buttonStyle(.borderedProminent).controlSize(.large)
            Button("Sair da conta") { loja.sair() }.font(.subheadline)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))
        .task(id: fase) { if fase == .active { await cadeado.destrancar() } }
    }
}
