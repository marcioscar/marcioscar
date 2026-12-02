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
        let visitados = Set(store.todas.compactMap(\.codigoPais))
        GeometryReader { geo in
            let e = MapaMundi.escala(geo.size, zoom: zoom)
            let meio = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let tela: (CGPoint) -> CGPoint = { p in
                CGPoint(x: meio.x + (p.x - x) * e, y: meio.y + (p.y - y) * e)
            }
            ZStack {
                Canvas { ctx, _ in desenhar(&ctx, tela, e, visitados) }
                ForEach(store.todas) { m in
                    if let c = store.pontos[m.id] {
                        let p = tela(MapaMundi.projetar(lat: c.latitude, lng: c.longitude))
                        if p.x > -20, p.x < geo.size.width + 20, p.y > -20, p.y < geo.size.height + 20 {
                            Button { tocar(m) } label: { Pino(m: m, ativo: m.id == selecionada, recorde: m.id == store.melhor?.id) }
                                .buttonStyle(.plain)
                                .accessibilityLabel("\(m.nome), \(m.ano)")
                                .position(p)
                                .zIndex(m.id == selecionada ? 1 : 0)
                        }
                    }
                }
            }
        }
    }

    private func desenhar(_ ctx: inout GraphicsContext, _ tela: (CGPoint) -> CGPoint, _ e: Double, _ visitados: Set<String>) {
        func caminho(_ pts: [CGPoint], fechar: Bool) -> Path {
            var p = Path()
            for (i, pt) in pts.enumerated() {
                if i == 0 { p.move(to: tela(pt)) } else { p.addLine(to: tela(pt)) }
            }
            if fechar { p.closeSubpath() }
            return p
        }
        for l in MapaMundi.grade { ctx.stroke(caminho(l, fechar: false), with: .color(.white.opacity(0.08)), lineWidth: 0.6) }

        // os não visitados primeiro, para a borda dos pintados ficar por cima
        let ordem = MapaMundi.paises.sorted { !visitados.contains($0.codigo) && visitados.contains($1.codigo) }
        for pais in ordem {
            let visitado = visitados.contains(pais.codigo)
            var p = Path()
            for anel in pais.aneis { p.addPath(caminho(anel, fechar: true)) }
            ctx.fill(p, with: .color(visitado ? Tema.lima : Color(red: 0.36, green: 0.47, blue: 0.56)))
            ctx.stroke(p, with: .color(visitado ? .black.opacity(0.35) : Color(red: 0.08, green: 0.15, blue: 0.27).opacity(0.7)), lineWidth: visitado ? 0.8 : 0.5)
        }

        // ligações entre as provas, na ordem em que foram corridas: arcos de "voo"
        let pts: [CGPoint] = store.todas.compactMap { m -> CGPoint? in
            guard let c = store.pontos[m.id] else { return nil }
            return tela(MapaMundi.projetar(lat: c.latitude, lng: c.longitude))
        }
        for (a, b) in zip(pts, pts.dropFirst()) {
            let dist = hypot(b.x - a.x, b.y - a.y)
            guard dist > 2 else { continue }
            let meioX: CGFloat = (a.x + b.x) / 2
            let meioY: CGFloat = (a.y + b.y) / 2 - dist * 0.22
            let controle = CGPoint(x: meioX, y: meioY)
            var arco = Path()
            arco.move(to: a)
            arco.addQuadCurve(to: b, control: controle)
            ctx.stroke(arco, with: .color(Tema.laranja.opacity(0.85)), style: StrokeStyle(lineWidth: 1.4, lineCap: .round, dash: [5, 4]))
        }
    }
}

struct Pino: View {
    let m: Maratona
    let ativo: Bool
    let recorde: Bool

    var body: some View {
        Text(m.bandeira)
            .font(.system(size: ativo ? 22 : 14))
            .frame(width: ativo ? 40 : 25, height: ativo ? 40 : 25)
            .background(.white, in: Circle())
            .overlay(Circle().stroke(recorde ? Tema.ouro : (ativo ? Tema.laranja : .white), lineWidth: recorde || ativo ? 3 : 1))
            .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
            .overlay(alignment: .topTrailing) {
                if recorde {
                    Image(systemName: "star.fill").font(.system(size: 8)).foregroundStyle(.white)
                        .padding(3).background(Tema.ouro, in: Circle()).offset(x: 5, y: -5)
                }
            }
    }
}
