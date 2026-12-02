import SwiftUI

// Mapa-múndi plano (projeção Natural Earth, a mesma do site) desenhado em Canvas.
// Os países onde já houve maratona ficam pintados; cada prova é uma bandeira no mapa.

/// Coordenadas projetadas: x para a direita, y para baixo, em unidades da projeção.
enum MapaMundi {
    /// Natural Earth I (igual ao `geoNaturalEarth1` do d3).
    static func projetar(lat: Double, lng: Double) -> CGPoint {
        let l = lng * .pi / 180, f = lat * .pi / 180
        let f2 = f * f, f4 = f2 * f2
        let x = l * (0.8707 - 0.131979 * f2 + f4 * (-0.013791 + f4 * (0.003971 * f2 - 0.001529 * f4)))
        let y = f * (1.007226 + f2 * (0.015085 + f4 * (-0.044475 + 0.028874 * f2 - 0.005916 * f4)))
        return CGPoint(x: x, y: -y)
    }

    /// Recorte do mundo: sem a Antártida.
    static let latNorte = 84.0
    static let latSul = -58.0
    static let metadeLargura = Double(projetar(lat: 0, lng: 180).x)
    static let topo = Double(projetar(lat: latNorte, lng: 0).y)
    static let base = Double(projetar(lat: latSul, lng: 0).y)
    static var largura: Double { 2 * metadeLargura }
    static var altura: Double { base - topo }
    static var centroY: Double { (topo + base) / 2 }

    struct Pais {
        let codigo: String
        let aneis: [[CGPoint]]
    }

    private struct Bruto: Decodable { var c: String; var r: [[Double]] }

    static let paises: [Pais] = {
        guard let url = Bundle.main.url(forResource: "mundo", withExtension: "json"),
              let d = try? Data(contentsOf: url),
              let l = try? JSONDecoder().decode([Bruto].self, from: d) else { return [] }
        return l.compactMap { b in
            let aneis: [[CGPoint]] = b.r.compactMap { r in
                var pts = stride(from: 0, to: r.count - 1, by: 2).map { (lng: r[$0], lat: r[$0 + 1]) }
                guard pts.contains(where: { $0.lat > -60 }) else { return nil } // Antártida
                // anéis que cruzam a linha de 180° (Rússia, Fiji): encosta o pedaço do outro lado na borda
                let cruza = zip(pts, pts.dropFirst()).contains { abs($0.lng - $1.lng) > 180 }
                if cruza {
                    let leste = pts.filter { $0.lng > 0 }.count * 2 >= pts.count
                    pts = pts.map { p in
                        if leste, p.lng < 0 { return (lng: 180, lat: p.lat) }
                        if !leste, p.lng > 0 { return (lng: -180, lat: p.lat) }
                        return p
                    }
                }
                return pts.map { projetar(lat: $0.lat, lng: $0.lng) }
            }
            return aneis.isEmpty ? nil : Pais(codigo: b.c, aneis: aneis)
        }
    }()

    /// Meridianos e paralelos a cada 30°.
    static let grade: [[CGPoint]] = {
        let meridianos = stride(from: -180.0, through: 180, by: 30).map { ln in
            stride(from: latSul, through: latNorte, by: 2).map { projetar(lat: $0, lng: ln) }
        }
        let paralelos = stride(from: -30.0, through: 60, by: 30).map { la in
            stride(from: -180.0, through: 180, by: 5).map { projetar(lat: la, lng: $0) }
        }
        return meridianos + paralelos
    }()

    /// Escala (pontos por unidade) com o mundo inteiro cabendo na tela em zoom 1.
    static func escala(_ tamanho: CGSize, zoom: Double) -> Double {
        guard tamanho.width > 0, tamanho.height > 0 else { return 1 }
        return min(tamanho.width / largura, tamanho.height / altura) * zoom
    }

    /// Mantém o mapa dentro da tela: não deixa arrastar para fora do mundo.
    static func limitar(x: Double, y: Double, zoom: Double, tamanho: CGSize) -> (x: Double, y: Double) {
        let e = escala(tamanho, zoom: zoom)
        let meiaL = tamanho.width / e / 2, meiaA = tamanho.height / e / 2
        let nx = meiaL >= metadeLargura ? 0 : min(metadeLargura - meiaL, max(-metadeLargura + meiaL, x))
        let ny = meiaA >= altura / 2 ? centroY : min(base - meiaA, max(topo + meiaA, y))
        return (nx, ny)
    }
}

/// Desenha o mapa centrado em (x, y) projetados. `Animatable` para o voo entre cidades ser suave.
struct MapaMundiDesenho: View, Animatable {
    let store: MaratonasStore
    var x: Double
    var y: Double
    var zoom: Double
    let selecionada: String?
    var tocar: (Maratona) -> Void

    var animatableData: AnimatablePair<Double, AnimatablePair<Double, Double>> {
        get { AnimatablePair(x, AnimatablePair(y, zoom)) }
        set { x = newValue.first; y = newValue.second.first; zoom = newValue.second.second }
    }

    var body: some View {
        let visitados = Array(Set(store.todas.compactMap(\.codigoPais))).sorted()
        GeometryReader { geo in
            let e = MapaMundi.escala(geo.size, zoom: zoom)
            let meio = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let tela: (CGPoint) -> CGPoint = { p in
                CGPoint(x: meio.x + (p.x - x) * e, y: meio.y + (p.y - y) * e)
            }
            ZStack {
                Canvas { ctx, t in desenhar(&ctx, t, tela, e, visitados) }
                ForEach(store.todas) { m in
                    if let c = store.pontos[m.id] {
                        let p = tela(MapaMundi.projetar(lat: c.latitude, lng: c.longitude))
                        if p.x > -30, p.x < geo.size.width + 30, p.y > -30, p.y < geo.size.height + 30 {
                            Button { tocar(m) } label: {
                                Pino(m: m, ativo: m.id == selecionada, recorde: m.id == store.melhor?.id, rotulo: zoom >= 5)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(m.nome), \(m.ano)")
                            .position(x: p.x, y: p.y)
                            .zIndex(m.id == selecionada ? 1 : 0)
                        }
                    }
                }
            }
        }
    }

    private func desenhar(_ ctx: inout GraphicsContext, _ t: CGSize, _ tela: (CGPoint) -> CGPoint, _ e: Double, _ visitados: [String]) {
        func caminho(_ pts: [CGPoint], fechar: Bool) -> Path {
            var p = Path()
            for (i, pt) in pts.enumerated() {
                if i == 0 { p.move(to: tela(pt)) } else { p.addLine(to: tela(pt)) }
            }
            if fechar { p.closeSubpath() }
            return p
        }

        // ondinhas no mar (desenhadas antes da terra, que as cobre)
        var ondas = Path()
        let passo = 0.26
        var linha = 0
        for wy in stride(from: MapaMundi.topo, through: MapaMundi.base, by: passo) {
            let desloca = linha % 2 == 0 ? 0 : passo / 2
            for wx in stride(from: -MapaMundi.metadeLargura + desloca, through: MapaMundi.metadeLargura, by: passo) {
                let c = tela(CGPoint(x: wx, y: wy))
                guard c.x > -10, c.x < t.width + 10, c.y > -10, c.y < t.height + 10 else { continue }
                for k in 0..<2 {
                    let y0 = c.y + CGFloat(k) * 3
                    ondas.move(to: CGPoint(x: c.x - 6, y: y0))
                    ondas.addQuadCurve(to: CGPoint(x: c.x, y: y0), control: CGPoint(x: c.x - 3, y: y0 - 2.5))
                    ondas.addQuadCurve(to: CGPoint(x: c.x + 6, y: y0), control: CGPoint(x: c.x + 3, y: y0 - 2.5))
                }
            }
            linha += 1
        }
        ctx.stroke(ondas, with: .color(Ilustrado.onda.opacity(0.45)), style: StrokeStyle(lineWidth: 0.9, lineCap: .round))

        // terra: sombra deslocada (dá relevo de papel recortado), depois o país com contorno de tinta
        let conjunto = Set(visitados)
        var sombra = Path()
        for pais in MapaMundi.paises { for anel in pais.aneis { sombra.addPath(caminho(anel, fechar: true)) } }
        ctx.fill(sombra.offsetBy(dx: 1.5, dy: 2), with: .color(Ilustrado.onda.opacity(0.35)))
        let ordem = MapaMundi.paises.sorted { !conjunto.contains($0.codigo) && conjunto.contains($1.codigo) }
        for pais in ordem {
            let visitado = conjunto.contains(pais.codigo)
            var p = Path()
            for anel in pais.aneis { p.addPath(caminho(anel, fechar: true)) }
            ctx.fill(p, with: .color(visitado ? Ilustrado.cor(pais: pais.codigo, entre: visitados) : Ilustrado.terra))
            ctx.stroke(p, with: .color(Ilustrado.tinta.opacity(visitado ? 0.9 : 0.45)), style: StrokeStyle(lineWidth: visitado ? 1.1 : 0.6, lineJoin: .round))
        }

        // rotas entre as provas, na ordem em que foram corridas: tracejado com aviãozinho no meio
        let pts: [CGPoint] = store.todas.compactMap { m -> CGPoint? in
            guard let c = store.pontos[m.id] else { return nil }
            return tela(MapaMundi.projetar(lat: c.latitude, lng: c.longitude))
        }
        let aviao = ctx.resolve(Image(systemName: "airplane"))
        for (a, b) in zip(pts, pts.dropFirst()) {
            let dist = hypot(b.x - a.x, b.y - a.y)
            guard dist > 2 else { continue }
            let meioX: CGFloat = (a.x + b.x) / 2
            let meioY: CGFloat = (a.y + b.y) / 2 - dist * 0.22
            let controle = CGPoint(x: meioX, y: meioY)
            var arco = Path()
            arco.move(to: a)
            arco.addQuadCurve(to: b, control: controle)
            ctx.stroke(arco, with: .color(Ilustrado.coral.opacity(0.75)), style: StrokeStyle(lineWidth: 1.1, lineCap: .round, dash: [3, 4]))
            guard dist > 160 else { continue }
            // no meio da curva (t = 0,5) a direção é a da corda a → b
            let topo = CGPoint(x: (a.x + 2 * controle.x + b.x) / 4, y: (a.y + 2 * controle.y + b.y) / 4)
            var c2 = ctx
            c2.translateBy(x: topo.x, y: topo.y)
            c2.rotate(by: .radians(atan2(b.y - a.y, b.x - a.x)))
            c2.draw(aviao, in: CGRect(x: -5, y: -5, width: 10, height: 10))
        }
    }
}

/// Cidade no mapa: um adesivo redondo com o desenhinho e, de perto, o nome em letra de mão.
struct Pino: View {
    let m: Maratona
    let ativo: Bool
    let recorde: Bool
    var rotulo = true

    var body: some View {
        let lado: CGFloat = ativo ? 42 : 25
        VStack(spacing: 2) {
            Text(Ilustrado.simbolo(m.local))
                .font(.system(size: ativo ? 24 : 13))
                .frame(width: lado, height: lado)
                .background(Ilustrado.papel, in: Circle())
                .overlay(Circle().stroke(recorde ? Tema.ouro : Ilustrado.tinta, lineWidth: recorde || ativo ? 2.2 : 1.2))
                .shadow(color: Ilustrado.tinta.opacity(0.35), radius: 0, x: 1.5, y: 2)
                .overlay(alignment: .topTrailing) {
                    if recorde {
                        Image(systemName: "star.fill").font(.system(size: 8)).foregroundStyle(.white)
                            .padding(3).background(Tema.ouro, in: Circle())
                            .overlay(Circle().stroke(Ilustrado.tinta, lineWidth: 0.8))
                            .offset(x: 5, y: -5)
                    }
                }
            if rotulo || ativo {
                Text(m.local)
                    .font(Ilustrado.letra(ativo ? 12 : 9))
                    .foregroundStyle(Ilustrado.tinta)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 5)
                    .background(Ilustrado.papel.opacity(0.9), in: Capsule())
            }
        }
        // o centro do adesivo fica sobre a cidade
        .offset(y: rotulo || ativo ? (ativo ? 9 : 7) : 0)
    }
}
