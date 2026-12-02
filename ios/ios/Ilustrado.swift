import SwiftUI

// Estilo "mapa ilustrado" da aba Maratonas: tons pastel, tinta marrom, letra de mão
// e um desenhinho (emoji) para cada cidade.

enum Ilustrado {
    static let mar = Color(red: 0.78, green: 0.91, blue: 0.90)
    static let marFundo = Color(red: 0.69, green: 0.86, blue: 0.87)
    static let onda = Color(red: 0.36, green: 0.62, blue: 0.66)
    static let terra = Color(red: 0.97, green: 0.92, blue: 0.82)
    static let tinta = Color(red: 0.36, green: 0.27, blue: 0.21)
    static let papel = Color(red: 0.99, green: 0.97, blue: 0.92)
    static let coral = Color(red: 0.91, green: 0.45, blue: 0.38)

    static let pasteis: [Color] = [
        Color(red: 0.97, green: 0.71, blue: 0.64), // coral
        Color(red: 0.66, green: 0.85, blue: 0.73), // menta
        Color(red: 0.98, green: 0.84, blue: 0.49), // mostarda
        Color(red: 0.77, green: 0.70, blue: 0.89), // lilás
        Color(red: 0.62, green: 0.81, blue: 0.92), // céu
        Color(red: 0.96, green: 0.66, blue: 0.77), // rosa
    ]

    /// Cor pastel fixa de um país (pela ordem alfabética dos países visitados).
    static func cor(pais: String?, entre visitados: [String]) -> Color {
        guard let pais, let i = visitados.firstIndex(of: pais) else { return pasteis[0] }
        return pasteis[i % pasteis.count]
    }

    /// Letra de mão: títulos e nomes de cidade.
    static func letra(_ tamanho: CGFloat) -> Font { .custom("ChalkboardSE-Bold", size: tamanho) }
    static func titulo(_ tamanho: CGFloat) -> Font { .custom("Noteworthy-Bold", size: tamanho) }

    /// Um desenhinho que lembre a cidade.
    static func simbolo(_ cidade: String) -> String {
        let c = cidade.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
        let tabela: [(String, String)] = [
            ("berlim", "🐻"), ("berlin", "🐻"),
            ("buenos aires", "💃"),
            ("cancun", "🏖️"),
            ("chicago", "🎷"),
            ("londres", "💂"), ("london", "💂"),
            ("mendoza", "🍷"),
            ("malaga", "🌞"),
            ("portland", "🌲"),
            ("porto alegre", "🧉"),
            ("punta del este", "🖐️"),
            ("rio de janeiro", "⛰️"),
            ("sacramento", "🌳"),
            ("santiago", "🏔️"),
            ("sao paulo", "🏙️"),
            ("washington", "🏛️"),
            ("nova york", "🗽"), ("new york", "🗽"),
            ("boston", "🦞"),
            ("paris", "🗼"),
            ("toquio", "🗾"), ("tokyo", "🗾"),
            ("roma", "🏛️"),
            ("lisboa", "🚋"),
            ("montevideu", "🧉"),
            ("florianopolis", "🌊"),
            ("curitiba", "🌲"),
            ("brasilia", "✈️"),
        ]
        return tabela.first { c.contains($0.0) }?.1 ?? "🏃"
    }
}

/// Rosa dos ventos desenhada à mão.
struct RosaDosVentos: View {
    var tamanho: CGFloat = 46

    var body: some View {
        ZStack {
            Circle().stroke(Ilustrado.tinta.opacity(0.55), lineWidth: 1)
            Circle().stroke(Ilustrado.tinta.opacity(0.3), lineWidth: 0.6).padding(4)
            ForEach(0..<4) { i in
                Ponta(larga: true)
                    .fill(i % 2 == 0 ? Ilustrado.coral : Ilustrado.papel)
                    .overlay(Ponta(larga: true).stroke(Ilustrado.tinta, lineWidth: 0.8))
                    .rotationEffect(.degrees(Double(i) * 90))
            }
            ForEach(0..<4) { i in
                Ponta(larga: false)
                    .fill(Ilustrado.tinta.opacity(0.75))
                    .rotationEffect(.degrees(45 + Double(i) * 90))
                    .scaleEffect(0.62)
            }
            Text("N").font(Ilustrado.letra(9)).foregroundStyle(Ilustrado.tinta).offset(y: -tamanho / 2 - 7)
        }
        .frame(width: tamanho, height: tamanho)
        .accessibilityHidden(true)
    }

    private struct Ponta: Shape {
        let larga: Bool
        func path(in r: CGRect) -> Path {
            let c = CGPoint(x: r.midX, y: r.midY)
            let l = r.width * (larga ? 0.11 : 0.07)
            var p = Path()
            p.move(to: CGPoint(x: c.x, y: r.minY + 2))
            p.addLine(to: CGPoint(x: c.x + l, y: c.y))
            p.addLine(to: CGPoint(x: c.x - l, y: c.y))
            p.closeSubpath()
            return p
        }
    }
}

/// Faixa de título em fita, como nos mapas ilustrados.
struct FaixaTitulo: View {
    let texto: String

    var body: some View {
        Text(texto)
            .font(Ilustrado.titulo(15))
            .foregroundStyle(Ilustrado.tinta)
            .padding(.horizontal, 14)
            .padding(.vertical, 3)
            .background(Ilustrado.papel)
            .overlay(Rectangle().stroke(Ilustrado.tinta, lineWidth: 1))
            .background(alignment: .leading) { Ponta().fill(Ilustrado.coral).overlay(Ponta().stroke(Ilustrado.tinta, lineWidth: 1)).frame(width: 14, height: 22).offset(x: -10, y: 4) }
            .background(alignment: .trailing) { Ponta().fill(Ilustrado.coral).overlay(Ponta().stroke(Ilustrado.tinta, lineWidth: 1)).frame(width: 14, height: 22).scaleEffect(x: -1).offset(x: 10, y: 4) }
            .rotationEffect(.degrees(-2))
    }

    /// Ponta da fita, com o corte em V.
    private struct Ponta: Shape {
        func path(in r: CGRect) -> Path {
            var p = Path()
            p.move(to: CGPoint(x: r.maxX, y: r.minY))
            p.addLine(to: CGPoint(x: r.minX, y: r.minY))
            p.addLine(to: CGPoint(x: r.minX + r.width * 0.45, y: r.midY))
            p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
            p.closeSubpath()
            return p
        }
    }
}
