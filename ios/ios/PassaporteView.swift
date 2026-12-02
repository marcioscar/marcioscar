import SwiftUI

// Passaporte do maratonista: folhas pastel com padrão de segurança, que se folheiam de lado.
// A primeira página tem os países visitados; cada maratona é um carimbo de entrada.

struct Passaporte: View {
    let store: MaratonasStore
    var escolher: (Maratona) -> Void
    @State private var folha = 0

    private enum Pagina { case abertura, carimbos([Maratona]), branca }

    private var paginas: [Pagina] {
        var p: [Pagina] = [.abertura]
        let provas = store.todas
        p += stride(from: 0, to: provas.count, by: 2).map { .carimbos(Array(provas[$0..<min($0 + 2, provas.count)])) }
        if p.count % 2 == 1 { p.append(.branca) }
        return p
    }

    var body: some View {
        let pgs = paginas
        let folhas = pgs.count / 2
        Secao(titulo: "Passaporte", icone: "globe.americas.fill", tom: Tema.azul) {
            Text("\(store.paises.count) países · \(store.todas.count) carimbos").font(.subheadline).foregroundStyle(Tema.textoSuave)
            TabView(selection: $folha) {
                ForEach(0..<folhas, id: \.self) { f in
                    HStack(spacing: 0) {
                        pagina(pgs[2 * f], numero: 2 * f + 1, esquerda: true)
                        pagina(pgs[2 * f + 1], numero: 2 * f + 2, esquerda: false)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay { Dobra() }
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(.black.opacity(0.08), lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.18), radius: 6, y: 3)
                    .padding(.horizontal, 2)
                    .padding(.vertical, 8)
                    .tag(f)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(height: 270)

            HStack {
                Button { withAnimation { folha = max(0, folha - 1) } } label: {
                    Image(systemName: "chevron.left").font(.subheadline.weight(.bold)).frame(width: 40, height: 32)
                }
                .disabled(folha == 0)
                .accessibilityLabel("Folha anterior")
                Spacer()
                Text("Páginas \(2 * folha + 1)–\(2 * folha + 2) de \(pgs.count)")
                    .font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(Tema.textoSuave)
                Spacer()
                Button { withAnimation { folha = min(folhas - 1, folha + 1) } } label: {
                    Image(systemName: "chevron.right").font(.subheadline.weight(.bold)).frame(width: 40, height: 32)
                }
                .disabled(folha >= folhas - 1)
                .accessibilityLabel("Próxima folha")
            }
            .foregroundStyle(Tema.azul)
            Text("Folheie e toque num carimbo para ver a prova no mapa.").font(.caption).foregroundStyle(Tema.textoSuave)
        }
    }

    @ViewBuilder private func pagina(_ p: Pagina, numero: Int, esquerda: Bool) -> some View {
        FolhaPassaporte(numero: numero, esquerda: esquerda) {
            switch p {
            case .abertura:
                Abertura(store: store)
            case .carimbos(let provas):
                VStack(spacing: 0) {
                    ForEach(Array(provas.enumerated()), id: \.element.id) { k, m in
                        let i = (store.todas.firstIndex(of: m) ?? 0)
                        Button { escolher(m) } label: { CarimboProva(m: m, estilo: i) }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(m.nome), \(m.dataLonga), \(formatarDuracao(m.tempoSeg))")
                            .offset(x: [-10.0, 12, 6, -12, 9, -5][i % 6])
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        if k == 0, provas.count == 1 { Color.clear.frame(maxHeight: .infinity) }
                    }
                }
            case .branca:
                Text("Espaço para o\npróximo carimbo")
                    .font(.system(size: 10, weight: .semibold, design: .serif))
                    .italic()
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Tinta.azul.opacity(0.35))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

// MARK: - Folha

private enum Tinta {
    static let azul = Color(red: 0.13, green: 0.22, blue: 0.48)
    static let vermelho = Color(red: 0.70, green: 0.14, blue: 0.18)
    static let verde = Color(red: 0.08, green: 0.42, blue: 0.30)
    static let roxo = Color(red: 0.40, green: 0.20, blue: 0.60)
    static let todas = [azul, vermelho, verde, roxo]
}

private let fundosFolha: [[Color]] = [
    [Color(red: 1.00, green: 0.96, blue: 0.80), Color(red: 0.93, green: 0.97, blue: 0.82)],
    [Color(red: 1.00, green: 0.91, blue: 0.84), Color(red: 0.99, green: 0.96, blue: 0.86)],
    [Color(red: 0.88, green: 0.95, blue: 0.90), Color(red: 0.98, green: 0.97, blue: 0.84)],
    [Color(red: 0.90, green: 0.93, blue: 0.98), Color(red: 0.97, green: 0.95, blue: 0.88)],
]

/// Uma página: fundo pastel, linhas onduladas e triângulos bem claros, número na borda de fora.
private struct FolhaPassaporte<Conteudo: View>: View {
    let numero: Int
    let esquerda: Bool
    @ViewBuilder var conteudo: () -> Conteudo


    var body: some View {
        let cores = fundosFolha[((numero - 1) / 2) % fundosFolha.count]
        ZStack {
            LinearGradient(colors: esquerda ? cores : cores.reversed(), startPoint: .topLeading, endPoint: .bottomTrailing)
            Canvas { ctx, t in desenharPadrao(&ctx, t) }
            conteudo().padding(.horizontal, 10).padding(.vertical, 18)
        }
        .overlay(alignment: esquerda ? .topLeading : .topTrailing) {
            Text("\(numero)")
                .font(.system(size: 9, weight: .bold)).monospacedDigit()
                .foregroundStyle(.white)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Tinta.azul.opacity(0.85), in: RoundedRectangle(cornerRadius: 3))
                .padding(6)
        }
        .overlay(alignment: esquerda ? .bottomLeading : .bottomTrailing) {
            Image(systemName: "figure.run.circle")
                .font(.system(size: 11))
                .foregroundStyle(Tinta.azul.opacity(0.4))
                .padding(7)
        }
    }

    private func desenharPadrao(_ ctx: inout GraphicsContext, _ t: CGSize) {
        let tinta = Tinta.azul.opacity(0.07)
        // triângulos em faixas diagonais
        var tri = Path()
        let lado: CGFloat = 26
        var y: CGFloat = 0
        var linha = 0
        while y < t.height + lado {
            var x: CGFloat = linha % 2 == 0 ? 0 : -lado / 2
            while x < t.width + lado {
                tri.move(to: CGPoint(x: x, y: y + lado))
                tri.addLine(to: CGPoint(x: x + lado / 2, y: y))
                tri.addLine(to: CGPoint(x: x + lado, y: y + lado))
                x += lado
            }
            y += lado
            linha += 1
        }
        ctx.stroke(tri, with: .color(tinta), lineWidth: 0.6)
        // linhas onduladas (guilhoché)
        for i in 0..<16 {
            var p = Path()
            let base = CGFloat(i) * t.height / 15
            let fase = CGFloat(i) * 0.7 + CGFloat(numero)
            for x in stride(from: CGFloat(0), through: t.width, by: 3) {
                let yy = base + sin(x / 14 + fase) * 4 + sin(x / 37 + fase * 1.3) * 3
                if x == 0 { p.move(to: CGPoint(x: x, y: yy)) } else { p.addLine(to: CGPoint(x: x, y: yy)) }
            }
            ctx.stroke(p, with: .color(Tinta.verde.opacity(0.09)), lineWidth: 0.7)
        }
    }
}

/// Sombra da costura entre as duas páginas.
private struct Dobra: View {
    var body: some View {
        LinearGradient(colors: [.clear, .black.opacity(0.13), .black.opacity(0.22), .black.opacity(0.13), .clear], startPoint: .leading, endPoint: .trailing)
            .frame(width: 22)
            .allowsHitTesting(false)
    }
}

// MARK: - Página de abertura

private struct Abertura: View {
    let store: MaratonasStore

    var body: some View {
        let paises = store.paises
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                Text("PASSAPORTE").font(.system(size: 13, weight: .heavy, design: .serif)).kerning(1.2)
                Text("MARATONISTA · 42,195 KM").font(.system(size: 7, weight: .semibold)).kerning(0.8)
            }
            .foregroundStyle(Tinta.azul)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 4), spacing: 4) {
                ForEach(paises, id: \.codigo) { p in
                    Text(p.bandeira).font(.system(size: 20))
                }
            }
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 3) {
                campo("Provas", "\(store.todas.count)")
                campo("Países", "\(paises.count)")
                if let a = store.todas.first?.ano { campo("Desde", a) }
            }
        }
        .padding(.top, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func campo(_ rotulo: String, _ valor: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(rotulo.uppercased()).font(.system(size: 7, weight: .semibold)).kerning(0.5).foregroundStyle(Tinta.azul.opacity(0.6))
            Text(valor).font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundStyle(Tinta.azul)
        }
    }
}

// MARK: - Carimbo

/// Carimbo de entrada de uma prova: redondo, retangular ou oval, em tinta de uma cor só.
private struct CarimboProva: View {
    let m: Maratona
    let estilo: Int

    private var tinta: Color { Tinta.todas[estilo % Tinta.todas.count] }
    private var giro: Double { [-9.0, 6, -4, 10, -7, 3, 8, -5][estilo % 8] }

    private var data: String {
        m.dataReal.formatted(Date.FormatStyle(locale: Locale(identifier: "pt_BR")).day(.twoDigits).month(.abbreviated).year())
            .replacingOccurrences(of: ".", with: "")
            .replacingOccurrences(of: " de ", with: " ")
            .uppercased()
    }

    private var cidade: String { m.local.uppercased() }
    private var pais: String { (m.codigoPais ?? "").uppercased() }

    var body: some View {
        Group {
            switch estilo % 3 {
            case 0: redondo
            case 1: retangular
            default: oval
            }
        }
        .foregroundStyle(tinta)
        .opacity(0.88)
        .rotationEffect(.degrees(giro))
        .contentShape(Rectangle())
    }

    private var redondo: some View {
        VStack(spacing: 1) {
            Text("MARATONA").font(.system(size: 6, weight: .bold)).kerning(1)
            Text(cidade).font(.system(size: 11, weight: .heavy)).lineLimit(1).minimumScaleFactor(0.5)
            Rectangle().frame(width: 50, height: 0.8)
            Text(data).font(.system(size: 7, weight: .bold, design: .monospaced))
            Text(formatarDuracao(m.tempoSeg)).font(.system(size: 9, weight: .heavy, design: .monospaced))
        }
        .padding(8)
        .frame(width: 92, height: 92)
        .overlay(Circle().stroke(lineWidth: 2))
        .overlay(Circle().stroke(lineWidth: 0.8).padding(4))
    }

    private var retangular: some View {
        VStack(spacing: 2) {
            HStack {
                Text("ENTRADA").font(.system(size: 6, weight: .heavy)).kerning(1)
                Spacer()
                Text(pais).font(.system(size: 7, weight: .heavy, design: .monospaced))
            }
            Text(cidade).font(.system(size: 12, weight: .heavy)).lineLimit(1).minimumScaleFactor(0.5)
            Text(data).font(.system(size: 7, weight: .bold, design: .monospaced))
            Text("42,195 KM · \(formatarDuracao(m.tempoSeg))").font(.system(size: 7, weight: .bold, design: .monospaced)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(width: 118)
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(lineWidth: 2))
        .overlay(RoundedRectangle(cornerRadius: 2).stroke(lineWidth: 0.8).padding(3))
    }

    private var oval: some View {
        VStack(spacing: 1) {
            Text(cidade).font(.system(size: 11, weight: .heavy)).lineLimit(1).minimumScaleFactor(0.5)
            Text(data).font(.system(size: 7, weight: .bold, design: .monospaced))
            Text("\(m.numero)ª MARATONA · \(formatarDuracao(m.tempoSeg))").font(.system(size: 6, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(width: 120, height: 66)
        .overlay(Ellipse().stroke(style: StrokeStyle(lineWidth: 1.8, dash: [3, 1.5])))
        .overlay(Ellipse().stroke(lineWidth: 0.8).padding(4))
    }
}
