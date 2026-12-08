import SwiftUI

/// Início preciso: GPS e sensores ligados, esperando a largada (botão na tela ou botão de ação).
struct TelaEspera: View {
    private let g = Gravador.shared

    private var corGPS: Color {
        guard let p = g.precisaoGPS else { return .gray }
        return p <= 10 ? .green : (p <= 30 ? .yellow : .orange)
    }

    private var textoGPS: String {
        guard let p = g.precisaoGPS else { return "Procurando GPS…" }
        return p <= 10 ? "GPS pronto" : "GPS fraco · ±\(Int(p.rounded())) m"
    }

    var body: some View {
        VStack(spacing: 8) {
            Text(g.titulo).font(.headline).lineLimit(2).multilineTextAlignment(.center)
            HStack(spacing: 6) {
                Image(systemName: g.gpsPronto ? "location.fill" : "location")
                    .symbolEffect(.pulse, isActive: !g.gpsPronto)
                Text(textoGPS)
            }
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(corGPS)

            Button {
                Task { await g.iniciar() }
            } label: {
                Label("Iniciar", systemImage: "play.fill")
                    .font(.system(size: 20, weight: .bold))
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .tint(g.gpsPronto ? .green : .gray)

            Text("ou aperte o botão de ação").font(.caption2).foregroundStyle(.secondary)
            Button("Cancelar", role: .cancel) { g.cancelarEspera() }
                .font(.footnote)
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 4)
    }
}
