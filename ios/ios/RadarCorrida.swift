import SwiftUI

/// O que o radar compara: médias de uma corrida inteira, lidas do app Saúde.
struct MedidasCorrida {
    var distanciaM: Double
    var tempoSeg: Double
    var fcMedia: Double?
    var potenciaW: Double?
    var cadencia: Double?

    /// m/s: no radar, mais rápido fica mais perto da borda
    var velocidade: Double? { distanciaM >= 1000 && tempoSeg > 0 ? distanciaM / tempoSeg : nil }
}

/// A corrida e a média das outras, cada medida numa escala de 0 (centro) a 1 (borda).
struct RadarCorrida {
    struct Eixo: Identifiable {
        let nome: String
        let valor: String
        let media: String
        let fracao: Double
        let fracaoMedia: Double
        var id: String { nome }
    }

    let eixos: [Eixo]
    let corridas: Int

    /// Com menos corridas do que isto a média não diz nada.
    private static let minimo = 5

    /// nil quando faltam corridas para comparar ou sobram menos de 3 medidas.
    init?(corrida: MedidasCorrida, outras: [MedidasCorrida]) {
        guard outras.count >= Self.minimo else { return nil }

        func eixo(_ nome: String, _ medida: (MedidasCorrida) -> Double?, _ texto: (Double) -> String) -> Eixo? {
            guard let v = medida(corrida), v > 0 else { return nil }
            let base = outras.compactMap(medida).filter { $0 > 0 }.sorted()
            guard base.count >= Self.minimo else { return nil }
            // a escala vai do 5% mais baixo ao 5% mais alto: uma corrida fora da curva não achata as outras
            let baixo = base[Int((Double(base.count - 1) * 0.05).rounded())]
            let alto = base[Int((Double(base.count - 1) * 0.95).rounded())]
            guard alto > baixo else { return nil }
            let media = base.reduce(0, +) / Double(base.count)
            // nunca chega ao centro, para a forma não sumir
            func fracao(_ x: Double) -> Double { 0.1 + 0.9 * min(1, max(0, (x - baixo) / (alto - baixo))) }
            return Eixo(nome: nome, valor: texto(v), media: texto(media), fracao: fracao(v), fracaoMedia: fracao(media))
        }

        let lista = [
            eixo("Ritmo", \.velocidade) { "\(formatarPace(1000 / $0)) /km" },
            eixo("Potência", \.potenciaW) { "\(Int($0.rounded())) W" },
            eixo("FC média", \.fcMedia) { "\(Int($0.rounded())) bpm" },
            eixo("Cadência", \.cadencia) { "\(Int($0.rounded())) ppm" },
            eixo("Distância", { $0.distanciaM }) { String(format: "%.1f km", $0 / 1000).replacingOccurrences(of: ".", with: ",") },
            eixo("Tempo", { $0.tempoSeg }) { formatarDuracao($0) },
        ].compactMap { $0 }
        guard lista.count >= 3 else { return nil }
        eixos = lista
        corridas = outras.count
    }
}

struct BlocoRadar: View {
    let radar: RadarCorrida

    private let corCorrida = Tema.aqua
    private let corMedia = Tema.vermelho

    var body: some View {
        Secao(titulo: "Comparada com a sua média", icone: "hexagon", tom: corCorrida) {
            DesenhoRadar(eixos: radar.eixos, corCorrida: corCorrida, corMedia: corMedia)
                .frame(height: 290)
                .accessibilityHidden(true) // os mesmos números estão na tabela

            Grid(alignment: .trailing, horizontalSpacing: 14, verticalSpacing: 8) {
                GridRow {
                    Color.clear.frame(height: 1).gridColumnAlignment(.leading)
                    legenda("Esta corrida", cor: corCorrida, tracejada: false)
                    legenda("Média", cor: corMedia, tracejada: true)
                }
                ForEach(radar.eixos) { e in
                    Divider()
                    GridRow {
                        Text(e.nome).foregroundStyle(Tema.textoSuave).frame(maxWidth: .infinity, alignment: .leading)
                        Text(e.valor).fontWeight(.semibold).foregroundStyle(Tema.texto)
                        Text(e.media).foregroundStyle(Tema.textoSuave)
                    }
                    .font(.subheadline).monospacedDigit()
                    .accessibilityElement(children: .combine)
                }
            }

            Text("Média das \(radar.corridas) corridas dos 12 meses anteriores. Quanto mais perto da borda, mais alto para o seu normal; no ritmo, a borda é o mais rápido.")
                .font(.caption).foregroundStyle(Tema.textoSuave)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func legenda(_ texto: String, cor: Color, tracejada: Bool) -> some View {
        HStack(spacing: 6) {
            Path { $0.move(to: CGPoint(x: 0, y: 1)); $0.addLine(to: CGPoint(x: 18, y: 1)) }
                .stroke(cor, style: StrokeStyle(lineWidth: 2.5, dash: tracejada ? [5, 3] : []))
                .frame(width: 18, height: 2)
            Text(texto).font(.caption.weight(.semibold)).foregroundStyle(Tema.textoSuave)
        }
        .fixedSize()
    }
}

private struct DesenhoRadar: View {
    let eixos: [RadarCorrida.Eixo]
    let corCorrida: Color
    let corMedia: Color

    /// O primeiro eixo aponta para cima; os outros seguem no sentido do relógio.
    private func direcao(_ i: Int) -> CGPoint {
        let a = -Double.pi / 2 + 2 * .pi * Double(i) / Double(eixos.count)
        return CGPoint(x: cos(a), y: sin(a))
    }

    var body: some View {
        GeometryReader { g in
            let centro = CGPoint(x: g.size.width / 2, y: g.size.height / 2)
            let raio = max(10, min(g.size.height / 2 - 30, g.size.width / 2 - 62))
            let ponto = { (i: Int, f: Double) -> CGPoint in
                let d = direcao(i)
                return CGPoint(x: centro.x + d.x * raio * f, y: centro.y + d.y * raio * f)
            }
            let forma = { (f: (RadarCorrida.Eixo) -> Double) -> Path in
                Path { p in
                    p.addLines(eixos.indices.map { ponto($0, f(eixos[$0])) })
                    p.closeSubpath()
                }
            }

            ZStack {
                // grade
                ForEach([0.25, 0.5, 0.75], id: \.self) { f in
                    forma { _ in f }.stroke(Tema.texto.opacity(0.14), style: StrokeStyle(lineWidth: 1, dash: [4, 5]))
                }
                Path { p in
                    for i in eixos.indices { p.move(to: centro); p.addLine(to: ponto(i, 1)) }
                }
                .stroke(Tema.texto.opacity(0.12), lineWidth: 1)
                forma { _ in 1 }.stroke(Tema.texto.opacity(0.4), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))

                // a corrida
                forma(\.fracao)
                    .fill(RadialGradient(colors: [corCorrida.opacity(0.25), corCorrida.opacity(0.6)], center: .center, startRadius: 0, endRadius: raio))
                forma(\.fracao)
                    .stroke(corCorrida, style: StrokeStyle(lineWidth: 3, lineJoin: .round))
                    .shadow(color: corCorrida.opacity(0.5), radius: 5)

                // a média fica por cima do preenchimento, para não sumir
                forma(\.fracaoMedia)
                    .stroke(corMedia, style: StrokeStyle(lineWidth: 2, lineJoin: .round, dash: [7, 5]))

                ForEach(eixos.indices, id: \.self) { i in
                    Circle().fill(.white).overlay(Circle().stroke(corCorrida, lineWidth: 3))
                        .frame(width: 9, height: 9)
                        .position(ponto(i, eixos[i].fracao))
                }

                ForEach(eixos.indices, id: \.self) { i in
                    let d = direcao(i), p = ponto(i, 1)
                    Text(eixos[i].nome)
                        .font(.footnote.weight(.semibold)).foregroundStyle(Tema.texto)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .frame(width: abs(d.x) < 0.2 ? 120 : 60)
                        .position(x: p.x + d.x * 38, y: p.y + d.y * 18)
                }
            }
        }
    }
}
