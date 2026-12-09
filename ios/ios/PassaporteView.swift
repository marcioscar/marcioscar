import SwiftUI

// Passaporte em selos postais ilustrados: um selo por maratona, com borda picotada,
// o desenhinho da cidade, o nome em letra de mão e o tempo como valor do selo.

struct Passaporte: View {
    let store: MaratonasStore
    var escolher: (Maratona) -> Void

    var body: some View {
        let visitados = Array(Set(store.todas.compactMap(\.codigoPais))).sorted()
        Secao(titulo: "Passaporte", icone: "globe.americas.fill", tom: Tema.azul) {
            HStack(spacing: 6) {
                Text("\(store.paises.count) países · \(store.todas.count) selos")
                    .font(.subheadline).foregroundStyle(Tema.textoSuave)
                Spacer(minLength: 0)
                Text(store.paises.map(\.bandeira).joined()).font(.footnote).lineLimit(1)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 16) {
                    ForEach(Array(store.todas.enumerated()), id: \.element.id) { i, m in
                        Button { escolher(m) } label: {
                            SeloMaratona(m: m, cor: Ilustrado.cor(pais: m.codigoPais, entre: visitados), indice: i,
                                      recorde: m.id == store.melhor?.id)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(m.nome), \(m.dataLonga), \(formatarDuracao(m.tempoSeg))")
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 16)
            }
            .background(Ilustrado.papel, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Ilustrado.tinta.opacity(0.18), lineWidth: 1))
            Text("Arraste para o lado e toque num selo para abrir o passaporte da prova.").font(.caption).foregroundStyle(Tema.textoSuave)
        }
    }
}

/// Um selo postal: papel picotado, painel colorido com o desenho da cidade e um carimbo de correio por cima.
private struct SeloMaratona: View {
    let m: Maratona
    let cor: Color
    let indice: Int
    let recorde: Bool

    private static let largura: CGFloat = 112
    private static let altura: CGFloat = 142

    var body: some View {
        ZStack {
            Ilustrado.papel
            painel.padding(8)
        }
        .frame(width: Self.largura, height: Self.altura)
        .mask { Picote() }
        .shadow(color: Ilustrado.tinta.opacity(0.28), radius: 1.5, x: 1, y: 2)
        .overlay(alignment: .topTrailing) {
            if indice % 2 == 0 { CarimboCorreio(m: m).offset(x: 16, y: 30) }
        }
        .rotationEffect(.degrees(indice % 2 == 0 ? -2 : 1.8))
    }

    private var painel: some View {
        VStack(spacing: 2) {
            HStack(alignment: .top) {
                Text(m.bandeira).font(.system(size: 13))
                Spacer(minLength: 0)
                Text(formatarDuracao(m.tempoSeg))
                    .font(Ilustrado.letra(11))
                    .monospacedDigit()
                    .foregroundStyle(Ilustrado.tinta)
            }
            ZStack {
                Circle().fill(.white.opacity(0.45)).frame(width: 54, height: 54)
                Text(Ilustrado.simbolo(m.local)).font(.system(size: 34))
                if recorde {
                    Image(systemName: "star.fill").font(.system(size: 9)).foregroundStyle(.white)
                        .padding(3).background(Tema.ouro, in: Circle())
                        .overlay(Circle().stroke(Ilustrado.tinta, lineWidth: 0.8))
                        .offset(x: 22, y: -20)
                }
            }
            .frame(maxHeight: .infinity)
            Text(m.local)
                .font(Ilustrado.titulo(14))
                .foregroundStyle(Ilustrado.tinta)
                .lineLimit(1)
                .minimumScaleFactor(0.55)
            Text("\(m.numero)ª maratona · \(m.ano)")
                .font(Ilustrado.letra(8))
                .foregroundStyle(Ilustrado.tinta.opacity(0.8))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 6)
        .background(cor)
        .overlay(Rectangle().stroke(Ilustrado.tinta, lineWidth: 1))
    }
}

/// Borda picotada: furinhos meio-círculo em volta do selo.
private struct Picote: View {
    var body: some View {
        Canvas { ctx, t in
            ctx.fill(Path(CGRect(origin: .zero, size: t)), with: .color(.black))
            ctx.blendMode = .destinationOut
            let r: CGFloat = 3.2
            let passo: CGFloat = 10
            func furo(_ x: CGFloat, _ y: CGFloat) {
                ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)), with: .color(.black))
            }
            let nx = Int((t.width / passo).rounded()), ny = Int((t.height / passo).rounded())
            let px = t.width / CGFloat(nx), py = t.height / CGFloat(ny)
            for i in 0...nx { furo(CGFloat(i) * px, 0); furo(CGFloat(i) * px, t.height) }
            for j in 0...ny { furo(0, CGFloat(j) * py); furo(t.width, CGFloat(j) * py) }
        }
    }
}

/// Carimbo de correio: círculo com a cidade e o ano, e as linhas onduladas ao lado.
private struct CarimboCorreio: View {
    let m: Maratona

    var body: some View {
        HStack(spacing: -4) {
            ZStack {
                Circle().stroke(lineWidth: 1.3)
                Circle().stroke(lineWidth: 0.6).padding(3)
                VStack(spacing: 0) {
                    Text(m.local.uppercased()).font(.system(size: 5.5, weight: .heavy)).lineLimit(1).minimumScaleFactor(0.5)
                    Text(m.ano).font(.system(size: 9, weight: .heavy, design: .monospaced))
                    Text("42K").font(.system(size: 5.5, weight: .heavy))
                }
                .padding(6)
            }
            .frame(width: 40, height: 40)
            Ondas().stroke(lineWidth: 1).frame(width: 30, height: 22)
        }
        .foregroundStyle(Ilustrado.tinta.opacity(0.55))
        .rotationEffect(.degrees(-14))
        .allowsHitTesting(false)
    }

    private struct Ondas: Shape {
        func path(in r: CGRect) -> Path {
            var p = Path()
            for k in 0..<4 {
                let y = r.minY + CGFloat(k) * r.height / 3
                p.move(to: CGPoint(x: r.minX, y: y))
                for s in 0..<3 {
                    let x0 = r.minX + CGFloat(s) * r.width / 3
                    p.addQuadCurve(to: CGPoint(x: x0 + r.width / 3, y: y),
                                   control: CGPoint(x: x0 + r.width / 6, y: y + (s % 2 == 0 ? -3 : 3)))
                }
            }
            return p
        }
    }
}
