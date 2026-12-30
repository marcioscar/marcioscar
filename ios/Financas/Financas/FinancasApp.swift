import SwiftUI

@main
struct FinancasApp: App {
    @State private var loja = Loja()
    @State private var cadeado = Cadeado()
    @Environment(\.scenePhase) private var fase

    var body: some Scene {
        WindowGroup {
            Group {
                if !loja.entrou {
                    EntrarView()
                } else if cadeado.aberto {
                    PrincipalView()
                } else {
                    TrancadoView()
                }
            }
            .overlay {
                // esconde os valores na troca de apps
                if loja.entrou, fase != .active { CapaView() }
            }
            .environment(loja)
            .environment(cadeado)
            .environment(\.locale, Locale(identifier: "pt_BR"))
            .onChange(of: fase) { _, nova in
                if nova == .background { cadeado.saiu() }
                if nova == .active { cadeado.voltou() }
            }
        }
    }
}

struct PrincipalView: View {
    @Environment(Loja.self) private var loja
    @State private var aba = 0

    var body: some View {
        TabView(selection: $aba) {
            NavigationStack { LancarView() }
                .tabItem { Label("Lançar", systemImage: "plus.circle.fill") }.tag(0)
            NavigationStack { MesView() }
                .tabItem { Label("Mês", systemImage: "chart.bar.fill") }.tag(1)
        }
        .task { await loja.carregar() }
    }
}
