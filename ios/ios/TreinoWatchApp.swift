import SwiftUI

@main
struct TreinoWatchApp: App {
    init() {
        ConexaoRelogio.shared.ativar()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
