import CoreLocation
import SwiftUI

// Passaporte de uma maratona: abre a capa e vira as páginas, cada uma com um pedaço da prova
// (identidade, o país, a distância de casa, as metades, o ritmo km a km, o preparo e o carimbo).

private enum Folha {
    static let papel = Color(red: 0.965, green: 0.962, blue: 0.945)
    static let linha = Color(red: 0.62, green: 0.70, blue: 0.68)
    static let azul = Color(red: 0.13, green: 0.30, blue: 0.70)
    static let tinta = Color(red: 0.06, green: 0.06, blue: 0.08)
    static let cinza = Color(red: 0.55, green: 0.56, blue: 0.58)
    static let laranja = Color(red: 0.99, green: 0.38, blue: 0.05)
    static let rosa = Color(red: 0.98, green: 0.30, blue: 0.36)
    static let capa = Color(red: 0.07, green: 0.16, blue: 0.33)
    static let ouro = Color(red: 0.86, green: 0.71, blue: 0.40)

    static func rotulo(_ t: CGFloat) -> Font { .custom("DINCondensed-Bold", size: t) }
    static func numero(_ t: CGFloat) -> Font { .custom("DINAlternate-Bold", size: t) }
    static func maquina(_ t: CGFloat) -> Font { .system(size: t, weight: .regular, design: .monospaced) }

    /// Brasília: a "casa" de onde se mede a viagem.
    static let casa = CLLocationCoordinate2D(latitude: -15.79, longitude: -47.88)
}

struct PassaporteAberto: View {
    let m: Maratona
    let store: MaratonasStore
    var verProva: () -> Void

    @Environment(\.dismiss) private var fechar
    @State private var aberto = false
    @State private var pagina: Int? = 0

    private var paginas: [AnyView] {
        var p: [AnyView] = [AnyView(PaginaIdentidade(m: m, rota: store.rotas[m.id] ?? [])),
                            AnyView(PaginaPais(m: m, store: store)),
                            AnyView(PaginaViagem(m: m, ponto: store.pontos[m.id]))]
        if let l = m.leitura { p.append(AnyView(PaginaMetades(m: m, l: l))) }
        if let paces = m.pacesKm { p.append(AnyView(PaginaRitmo(m: m, paces: paces))) }
        if let pr = m.preparo, !pr.semanasKm.isEmpty { p.append(AnyView(PaginaPreparo(m: m, pr: pr))) }
        p.append(AnyView(PaginaCarimbo(m: m, recorde: m.id == store.melhor?.id, verProva: verProva)))
        return p
    }

    var body: some View {
        let lista = paginas
        ZStack {
            Color(white: 0.985).ignoresSafeArea()
            GeometryReader { g in
                let largura = g.size.width - 40
                ZStack {
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 0) {
                            ForEach(lista.indices, id: \.self) { i in
                                lista[i]
                                    .frame(width: largura, height: g.size.height - 60)
                                    .background(FundoFolha(semente: i))
                                    .clipShape(UnevenRoundedRectangle(cornerRadii: .init(topLeading: 4, bottomLeading: 4, bottomTrailing: 26, topTrailing: 26)))
                                    .overlay(alignment: .leading) { Dobra() }
                                    .shadow(color: .black.opacity(0.12), radius: 14, x: 0, y: 10)
                                    .frame(width: g.size.width)
                                    .scrollTransition(.interactive, axis: .horizontal) { c, fase in
                                        c.rotation3DEffect(.degrees(fase.value < 0 ? fase.value * 75 : 0),
                                                           axis: (0, 1, 0), anchor: .leading, perspective: 0.5)
                                            .opacity(fase.value < 0 ? 1 + fase.value * 0.6 : 1)
                                            .scaleEffect(fase.value > 0 ? 1 - fase.value * 0.06 : 1)
                                    }
                                    .id(i)
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .scrollTargetBehavior(.paging)
                    .scrollPosition(id: $pagina)
                    .frame(maxHeight: .infinity, alignment: .center)
                    .opacity(aberto ? 1 : 0)

                    Capa(m: m)
                        .frame(width: largura, height: g.size.height - 60)
                        .rotation3DEffect(.degrees(aberto ? -100 : 0), axis: (0, 1, 0), anchor: .leading, perspective: 0.5)
                        .opacity(aberto ? 0 : 1)
                        .onTapGesture { abrir() }
                        .allowsHitTesting(!aberto)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(.top, 30)
        }
        .overlay(alignment: .topTrailing) {
            Button { fechar() } label: {
                Image(systemName: "xmark").font(.system(size: 14, weight: .bold)).foregroundStyle(Folha.tinta)
                    .frame(width: 34, height: 34).background(.ultraThinMaterial, in: Circle())
            }
            .padding(.trailing, 18).padding(.top, 4)
        }
        .overlay(alignment: .bottom) {
            HStack(spacing: 6) {
                ForEach(lista.indices, id: \.self) { i in
                    Capsule().fill(i == (pagina ?? 0) ? Folha.azul : Folha.cinza.opacity(0.35))
                        .frame(width: i == (pagina ?? 0) ? 16 : 6, height: 6)
                }
            }
            .animation(.snappy, value: pagina)
            .opacity(aberto ? 1 : 0)
            .padding(.bottom, 6)
        }
        .task {
            try? await Task.sleep(for: .milliseconds(900))
            abrir()
            #if DEBUG
            let n = UserDefaults.standard.integer(forKey: "passaportePagina")
            if n > 0 { try? await Task.sleep(for: .milliseconds(900)); pagina = n }
            UserDefaults.standard.removeObject(forKey: "passaportePagina")
            #endif
        }
    }

    private func abrir() {
        guard !aberto else { return }
        withAnimation(.spring(duration: 0.9, bounce: 0.15)) { aberto = true }
    }
}

// MARK: - Capa e papel

private struct Capa: View {
    let m: Maratona
    var body: some View {
        ZStack {
            UnevenRoundedRectangle(cornerRadii: .init(topLeading: 6, bottomLeading: 6, bottomTrailing: 26, topTrailing: 26))
                .fill(LinearGradient(colors: [Folha.capa, Folha.capa.opacity(0.85)], startPoint: .topLeading, endPoint: .bottomTrailing))
            VStack(spacing: 18) {
                Text("PASSAPORTE").font(Folha.rotulo(30)).tracking(6)
                Text("MARATONISTA · RUNNER · CORREDOR").font(Folha.rotulo(13)).tracking(2).opacity(0.8)
                ZStack {
                    Circle().stroke(Folha.ouro, lineWidth: 2).frame(width: 130, height: 130)
                    Circle().stroke(Folha.ouro, lineWidth: 0.8).frame(width: 112, height: 112)
                    VStack(spacing: 0) {
                        Image(systemName: "figure.run").font(.system(size: 44, weight: .light))
                        Text("42,195").font(Folha.numero(16))
                    }
                }
                .padding(.vertical, 20)
                Text(m.local.uppercased()).font(Folha.rotulo(26)).tracking(3)
                Text(m.ano).font(Folha.numero(18)).tracking(4)
                Text("Toque para abrir").font(.caption).opacity(0.6).padding(.top, 30)
            }
            .foregroundStyle(Folha.ouro)
        }
        .shadow(color: .black.opacity(0.3), radius: 16, x: 0, y: 12)
    }
}

/// Papel de passaporte: linhas onduladas finas (guilhochê).
private struct FundoFolha: View {
    let semente: Int
    var body: some View {
        Canvas { ctx, t in
            ctx.fill(Path(CGRect(origin: .zero, size: t)), with: .color(Folha.papel))
            let fase = Double(semente) * 1.7
            for k in stride(from: -20.0, to: t.height + 20, by: 7) {
                var p = Path()
                p.move(to: CGPoint(x: 0, y: k))
                for x in stride(from: 0.0, through: t.width, by: 6) {
                    let y = k + 6 * sin(x / 48 + fase + k / 90) + 3 * sin(x / 17 + k / 40)
                    p.addLine(to: CGPoint(x: x, y: y))
                }
                ctx.stroke(p, with: .color(Folha.linha.opacity(0.16)), lineWidth: 0.5)
            }
        }
    }
}

/// Sombra da costura do passaporte, na borda esquerda.
private struct Dobra: View {
    var body: some View {
        LinearGradient(colors: [.black.opacity(0.10), .clear], startPoint: .leading, endPoint: .trailing)
            .frame(width: 18)
            .allowsHitTesting(false)
    }
}

/// Rodapé pontilhado, como o "FLIGHTY APP" dos prints, mas nosso.
private struct Rodape: View {
    var body: some View {
        Text("MARATONAS · 42K")
            .font(.system(size: 26, weight: .ultraLight, design: .monospaced))
            .tracking(4)
            .foregroundStyle(Folha.tinta.opacity(0.55))
            .frame(maxWidth: .infinity)
    }
}

private struct Rotulo: View {
    let texto: String
    var cor: Color = Folha.azul
    init(_ texto: String, cor: Color = Folha.azul) { self.texto = texto; self.cor = cor }
    var body: some View { Text(texto.uppercased()).font(Folha.rotulo(19)).foregroundStyle(cor) }
}

// MARK: - 1. Identidade

private struct PaginaIdentidade: View {
    let m: Maratona
    let rota: [CLLocationCoordinate2D]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                if rota.count > 1 {
                    RotaDesenho(pontos: rota).padding(.vertical, 28).padding(.leading, 48).padding(.trailing, 28)
                } else {
                    Text(Ilustrado.simbolo(m.local)).font(.system(size: 90))
                }
                Text("PASSAPORTE DE MARATONA")
                    .font(.system(size: 13, weight: .light, design: .monospaced)).tracking(3)
                    .foregroundStyle(Folha.tinta.opacity(0.4))
                    .fixedSize()
                    .rotationEffect(.degrees(-90))
                    .frame(width: 20)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .padding(.leading, 14)
                Text(m.bandeira).font(.system(size: 26))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing).padding(18)
            }
            .frame(maxHeight: .infinity)

            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(m.ano) \(m.local.uppercased())").font(Folha.rotulo(30)).foregroundStyle(Folha.azul)
                            .lineLimit(1).minimumScaleFactor(0.6)
                        Text("PASSAPORTE · PASSPORT · \(m.numero)ª MARATONA").font(Folha.rotulo(14)).foregroundStyle(Folha.cinza)
                    }
                    Spacer()
                    Text(Ilustrado.simbolo(m.local)).font(.system(size: 30))
                        .frame(width: 52, height: 52).background(.white, in: Circle())
                        .overlay(Circle().stroke(Folha.linha.opacity(0.5)))
                }
                Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 10) {
                    GridRow {
                        campo("Tempo", formatarDuracao(m.tempoSeg))
                        campo("Pace", "\(formatarPace(m.paceSeg))", unidade: "/km")
                    }
                    GridRow {
                        campo("FC média", m.fcMedia.map { "\(Int($0))" } ?? "—", unidade: "bpm")
                        campo("Subida", m.elevacaoM.map { "\(Int($0))" } ?? "—", unidade: "m")
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(mrz.0)
                    Text(mrz.1)
                }
                .font(Folha.maquina(12.5)).foregroundStyle(Folha.tinta)
                .lineLimit(1).minimumScaleFactor(0.5)
                .padding(.top, 4)
            }
            .padding(22)
        }
    }

    private func campo(_ rotulo: String, _ valor: String, unidade: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Rotulo(rotulo)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(valor).font(Folha.numero(34)).foregroundStyle(Folha.tinta).monospacedDigit()
                if let unidade { Text(unidade).font(Folha.numero(17)).foregroundStyle(Folha.tinta) }
            }
        }
    }

    /// Linhas de leitura de máquina, como no pé do passaporte.
    private var mrz: (String, String) {
        func limpo(_ s: String) -> String {
            s.folding(options: [.diacriticInsensitive], locale: nil).uppercased()
                .map { $0.isLetter || $0.isNumber ? String($0) : "<" }.joined()
        }
        func encher(_ s: String) -> String { s.count >= 40 ? String(s.prefix(40)) : s + String(repeating: "<", count: 40 - s.count) }
        let tempo = formatarDuracao(m.tempoSeg).replacingOccurrences(of: ":", with: "")
        let data = m.data.replacingOccurrences(of: "-", with: "").dropFirst(2)
        let l1 = encher("P<42K<<\(limpo(m.local))<<\(m.numero)A<MARATONA")
        let l2 = encher("\(data)<<\(m.codigoPais ?? "XX")<<\(tempo)<<V\(String(format: "%.1f", m.vponto).replacingOccurrences(of: ".", with: ""))")
        return (l1, l2)
    }
}

/// O percurso da prova em traço fino com sombra hachurada, cabendo no quadro.
private struct RotaDesenho: View {
    let pontos: [CLLocationCoordinate2D]
    var body: some View {
        Canvas { ctx, t in
            let pts = pontos.map { MapaMundi.projetar(lat: $0.latitude, lng: $0.longitude) }
            let xs = pts.map(\.x), ys = pts.map(\.y)
            guard let x0 = xs.min(), let x1 = xs.max(), let y0 = ys.min(), let y1 = ys.max() else { return }
            let e = min(t.width / max(x1 - x0, 1e-9), t.height / max(y1 - y0, 1e-9))
            let dx = (t.width - (x1 - x0) * e) / 2, dy = (t.height - (y1 - y0) * e) / 2
            var p = Path()
            for (i, q) in pts.enumerated() {
                let s = CGPoint(x: dx + (q.x - x0) * e, y: dy + (q.y - y0) * e)
                if i == 0 { p.move(to: s) } else { p.addLine(to: s) }
            }
            for k in 1...6 {
                ctx.stroke(p.offsetBy(dx: CGFloat(k) * 1.6, dy: CGFloat(k) * 1.6),
                           with: .color(Folha.azul.opacity(0.07)), lineWidth: 1)
            }
            ctx.stroke(p, with: .linearGradient(Gradient(colors: [Color(red: 0.70, green: 0.55, blue: 0.95), Folha.azul, Color(red: 0.25, green: 0.75, blue: 0.80)]),
                                                startPoint: .zero, endPoint: CGPoint(x: t.width, y: t.height)),
                       style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
            if let a = pts.first, let b = pts.last {
                for (q, cor) in [(a, Folha.rosa), (b, Folha.laranja)] {
                    let s = CGPoint(x: dx + (q.x - x0) * e, y: dy + (q.y - y0) * e)
                    let r = CGRect(x: s.x - 6, y: s.y - 6, width: 12, height: 12)
                    ctx.fill(Path(ellipseIn: r), with: .color(cor))
                    ctx.stroke(Path(ellipseIn: r), with: .color(Color(red: 0.6, green: 0.1, blue: 0.1)), lineWidth: 1)
                }
            }
        }
    }
}

// MARK: - 2. O país

private struct PaginaPais: View {
    let m: Maratona
    let store: MaratonasStore

    private var noPais: [Maratona] { store.todas.filter { $0.codigoPais != nil && $0.codigoPais == m.codigoPais } }

    var body: some View {
        let ordem = (noPais.firstIndex(of: m) ?? 0) + 1
        VStack(alignment: .leading, spacing: 10) {
            MapaPais(codigo: m.codigoPais, pontos: noPais.compactMap { store.pontos[$0.id] }, destaque: store.pontos[m.id])
                .frame(maxHeight: .infinity)
            Rotulo("Você correu em")
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(m.pais ?? m.local).font(Folha.numero(54)).foregroundStyle(Folha.tinta)
                    .lineLimit(1).minimumScaleFactor(0.5)
            }
            Text(noPais.count > 1 ? "\(ordem)ª DE \(noPais.count) MARATONAS NESTE PAÍS" : "A ÚNICA MARATONA NESTE PAÍS")
                .font(Folha.rotulo(18)).foregroundStyle(Folha.cinza)
            HStack(spacing: 14) {
                ForEach(noPais.suffix(5)) { o in
                    VStack(spacing: 4) {
                        Text(o.bandeira).font(.system(size: 26))
                            .frame(width: 44, height: 44)
                            .background(Circle().fill(o == m ? Folha.laranja.opacity(0.25) : .white))
                            .overlay(Circle().stroke(o == m ? Folha.laranja : Folha.linha.opacity(0.5), lineWidth: o == m ? 2 : 1))
                        Text("’\(o.ano.suffix(2))").font(Folha.rotulo(15)).foregroundStyle(o == m ? Folha.tinta : Folha.cinza)
                    }
                }
            }
            .padding(.vertical, 6)
            Text(frasePais).font(Folha.maquina(15)).foregroundStyle(Folha.tinta)
            Rodape().padding(.top, 8)
        }
        .padding(22)
    }

    private var frasePais: String {
        if m.codigoPais == "BR" { return "Em casa, mas 42 km continuam sendo 42 km." }
        return noPais.count > 1 ? "Já conhece o caminho do hotel até a largada." : "Carimbo novo no passaporte."
    }
}

/// O país em cinza sobre o mapa do continente, com um ponto em cada prova.
private struct MapaPais: View {
    let codigo: String?
    let pontos: [CLLocationCoordinate2D]
    let destaque: CLLocationCoordinate2D?

    var body: some View {
        Canvas { ctx, t in
            let alvo = destaque.map { MapaMundi.projetar(lat: $0.latitude, lng: $0.longitude) } ?? .zero
            // só os pedaços do país perto da prova (a França tem a Guiana do outro lado do oceano)
            let pais = MapaMundi.paises.first { $0.codigo == codigo }?.aneis.filter { anel in
                anel.contains { hypot($0.x - alvo.x, $0.y - alvo.y) < 0.35 }
            } ?? []
            var todos = pais.flatMap { $0 }
            if todos.isEmpty { todos = [CGPoint(x: alvo.x - 0.12, y: alvo.y - 0.1), CGPoint(x: alvo.x + 0.12, y: alvo.y + 0.1)] }
            let xs = todos.map(\.x), ys = todos.map(\.y)
            var x0 = xs.min()!, x1 = xs.max()!, y0 = ys.min()!, y1 = ys.max()!
            let folga = max(x1 - x0, y1 - y0) * 0.45
            x0 -= folga; x1 += folga; y0 -= folga; y1 += folga
            let e = min(t.width / (x1 - x0), t.height / (y1 - y0))
            let cx = (x0 + x1) / 2, cy = (y0 + y1) / 2
            func tela(_ p: CGPoint) -> CGPoint { CGPoint(x: t.width / 2 + (p.x - cx) * e, y: t.height / 2 + (p.y - cy) * e) }
            func caminho(_ a: [CGPoint]) -> Path {
                var p = Path()
                p.addLines(a.map(tela))
                p.closeSubpath()
                return p
            }
            for k in stride(from: 0.0, to: t.height, by: 9) {
                var p = Path()
                p.move(to: CGPoint(x: 0, y: k))
                for x in stride(from: 0.0, through: t.width, by: 8) {
                    p.addLine(to: CGPoint(x: x, y: k + 4 * sin(x / 37 + k / 23) * cos(k / 61)))
                }
                ctx.stroke(p, with: .color(Folha.linha.opacity(0.28)), lineWidth: 0.6)
            }
            for outro in MapaMundi.paises where outro.codigo != codigo || codigo == nil {
                for anel in outro.aneis {
                    let c = caminho(anel)
                    guard c.boundingRect.intersects(CGRect(origin: .zero, size: t)) else { continue }
                    ctx.fill(c, with: .color(Color(white: 0.88)))
                    ctx.stroke(c, with: .color(Color(white: 0.70)), lineWidth: 0.6)
                }
            }
            for anel in pais {
                ctx.fill(caminho(anel), with: .color(Color(white: 0.62)))
                ctx.stroke(caminho(anel), with: .color(Color(white: 0.45)), lineWidth: 0.6)
            }
            for p in pontos {
                let s = tela(MapaMundi.projetar(lat: p.latitude, lng: p.longitude))
                let r = CGRect(x: s.x - 6, y: s.y - 6, width: 12, height: 12)
                ctx.fill(Path(ellipseIn: r), with: .color(Folha.laranja))
                ctx.stroke(Path(ellipseIn: r), with: .color(Color(red: 0.6, green: 0.1, blue: 0.1)), lineWidth: 1.2)
            }
            if destaque != nil {
                let s = tela(alvo)
                ctx.stroke(Path(ellipseIn: CGRect(x: s.x - 13, y: s.y - 13, width: 26, height: 26)), with: .color(Folha.rosa), lineWidth: 2)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

// MARK: - 3. A viagem

private struct PaginaViagem: View {
    let m: Maratona
    let ponto: CLLocationCoordinate2D?

    private var km: Double {
        guard let ponto else { return 0 }
        return CLLocation(latitude: Folha.casa.latitude, longitude: Folha.casa.longitude)
            .distance(from: CLLocation(latitude: ponto.latitude, longitude: ponto.longitude)) / 1000
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Rotulo("Longe de casa")
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(km.formatted(.number.precision(.fractionLength(0)).locale(Locale(identifier: "pt_BR"))))
                    .font(Folha.numero(74)).foregroundStyle(Folha.tinta)
                Text("km").font(Folha.numero(36)).foregroundStyle(Folha.tinta)
            }
            Text("DE BRASÍLIA ATÉ A LARGADA EM \(m.local.uppercased())").font(Folha.rotulo(17)).foregroundStyle(Folha.cinza)
                .lineLimit(1).minimumScaleFactor(0.6)
            if let ponto {
                MapaViagem(destino: ponto).frame(maxHeight: .infinity).padding(.vertical, 8)
            } else {
                Spacer()
            }
            Text(frase).font(Folha.maquina(15)).foregroundStyle(Folha.tinta)
            Rodape().padding(.top, 8)
        }
        .padding(22)
    }

    private var frase: String {
        let vezes = km / Maratona.distanciaKm
        if km < 60 { return "Foi correndo de casa. Quase." }
        return "A viagem foi \(Int(vezes.rounded())) vezes mais longa que a prova."
    }
}

/// Mapa da região entre casa e a prova, com o arco do voo.
private struct MapaViagem: View {
    let destino: CLLocationCoordinate2D

    var body: some View {
        Canvas { ctx, t in
            let a = MapaMundi.projetar(lat: Folha.casa.latitude, lng: Folha.casa.longitude)
            let b = MapaMundi.projetar(lat: destino.latitude, lng: destino.longitude)
            let lado = max(abs(a.x - b.x), abs(a.y - b.y), 0.25) * 1.5
            let cx = (a.x + b.x) / 2, cy = (a.y + b.y) / 2
            let e = min(t.width, t.height) / lado
            func tela(_ p: CGPoint) -> CGPoint { CGPoint(x: t.width / 2 + (p.x - cx) * e, y: t.height / 2 + (p.y - cy) * e) }
            let quadro = CGRect(origin: .zero, size: t)
            for linha in MapaMundi.grade {
                var p = Path()
                p.addLines(linha.map(tela))
                ctx.stroke(p, with: .color(Folha.linha.opacity(0.35)), lineWidth: 0.5)
            }
            for pais in MapaMundi.paises {
                for anel in pais.aneis {
                    var p = Path()
                    p.addLines(anel.map(tela))
                    p.closeSubpath()
                    guard p.boundingRect.intersects(quadro) else { continue }
                    ctx.fill(p, with: .color(Color(white: 0.90)))
                    ctx.stroke(p, with: .color(Color(white: 0.62)), lineWidth: 0.6)
                }
            }
            let sa = tela(a), sb = tela(b)
            let meio = CGPoint(x: (sa.x + sb.x) / 2, y: (sa.y + sb.y) / 2)
            let d = hypot(sb.x - sa.x, sb.y - sa.y)
            var arco = Path()
            arco.move(to: sa)
            arco.addQuadCurve(to: sb, control: CGPoint(x: meio.x, y: meio.y - d * 0.35))
            ctx.stroke(arco, with: .color(Folha.laranja), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            for s in [sa, sb] {
                let r = CGRect(x: s.x - 8, y: s.y - 8, width: 16, height: 16)
                ctx.fill(Path(ellipseIn: r), with: .color(Folha.rosa))
                ctx.stroke(Path(ellipseIn: r), with: .color(Color(red: 0.6, green: 0.1, blue: 0.1)), lineWidth: 1.4)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

// MARK: - 4. As metades

private struct PaginaMetades: View {
    let m: Maratona
    let l: Maratona.Leitura
    @State private var desenhar = false

    var body: some View {
        let maior = max(l.primeiraMetadeSeg, l.segundaMetadeSeg)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 16) {
                legenda("1ª metade", Folha.rosa)
                legenda("2ª metade", Folha.laranja)
            }
            ZStack(alignment: .topLeading) {
                Serpentina(trilho: 0).trim(from: 0, to: desenhar ? l.primeiraMetadeSeg / maior : 0)
                    .stroke(Folha.rosa, style: StrokeStyle(lineWidth: 16, lineCap: .round, lineJoin: .round))
                Serpentina(trilho: 1).trim(from: 0, to: desenhar ? l.segundaMetadeSeg / maior : 0)
                    .stroke(Folha.laranja, style: StrokeStyle(lineWidth: 16, lineCap: .round, lineJoin: .round))
            }
            .padding(.top, 14)
            .frame(maxHeight: .infinity)

            Rotulo(l.diferencaSeg > 0 ? "A segunda metade foi" : "A segunda metade foi mais rápida:")
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(formatarDiferenca(l.diferencaSeg)).font(Folha.numero(60)).foregroundStyle(Folha.tinta)
                Text(l.diferencaSeg > 0 ? "mais lenta" : "negative split").font(Folha.numero(28)).foregroundStyle(Folha.tinta)
            }
            Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow {
                    ForEach(["Metade", "Tempo", "Pace"], id: \.self) {
                        Text($0.uppercased()).font(Folha.rotulo(16)).foregroundStyle(Folha.cinza)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(8)
                    }
                }
                Divider()
                linha("0–21 km", l.primeiraMetadeSeg, Folha.rosa)
                Divider()
                linha("21–42 km", l.segundaMetadeSeg, Folha.laranja)
            }
            .overlay(Rectangle().stroke(Folha.linha.opacity(0.5)))
            Rodape().padding(.top, 8)
        }
        .padding(22)
        .task {
            // espera a página assentar: aberta no meio de uma rolagem, a animação se perderia
            try? await Task.sleep(for: .milliseconds(350))
            withAnimation(.easeInOut(duration: 1.6)) { desenhar = true }
        }
    }

    private func legenda(_ t: String, _ cor: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(cor).frame(width: 10, height: 10)
            Text(t.uppercased()).font(Folha.rotulo(18)).foregroundStyle(cor)
        }
    }

    private func linha(_ nome: String, _ seg: Double, _ cor: Color) -> some View {
        GridRow {
            Text(nome)
            Text(formatarDuracao(seg))
            Text(formatarPace(seg / (Maratona.distanciaKm / 2)) + "/km")
        }
        .font(Folha.numero(19)).foregroundStyle(cor)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
    }
}

/// Pista em zigue-zague (como os voos mais curto e mais longo dos prints). As duas pistas correm lado a lado:
/// em cada curva a de fora tem o raio cheio e a de dentro, o raio menos o vão.
private struct Serpentina: Shape {
    let trilho: Int
    static let vao: CGFloat = 22

    func path(in r: CGRect) -> Path {
        let voltas = 5
        let passo = (r.height - Self.vao) / CGFloat(voltas - 1)
        let raio = passo / 2
        var y = r.minY + (trilho == 1 ? Self.vao : 0)
        var p = Path()
        p.move(to: CGPoint(x: r.minX + 8, y: y))
        for i in 0..<voltas {
            let indo = i % 2 == 0
            let xFim = indo ? r.maxX - raio - 8 : r.minX + raio + 8
            p.addLine(to: CGPoint(x: xFim, y: y))
            guard i < voltas - 1 else { break }
            let fora = (indo && trilho == 0) || (!indo && trilho == 1)
            let rr = fora ? raio : max(raio - Self.vao, 4)
            p.addArc(center: CGPoint(x: xFim, y: y + rr), radius: rr,
                     startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: !indo)
            y += 2 * rr
        }
        return p
    }
}

// MARK: - 5. Ritmo km a km

private struct PaginaRitmo: View {
    let m: Maratona
    let paces: [Double]

    var body: some View {
        let rapido = paces.enumerated().min { $0.element < $1.element }!
        let lento = paces.enumerated().max { $0.element < $1.element }!
        VStack(alignment: .leading, spacing: 8) {
            Rotulo("Km a km")
            BarrasRitmo(paces: paces, media: m.paceSeg, altitude: nil)
                .frame(maxHeight: .infinity)
                .padding(.vertical, 6)
            Rotulo("O km mais rápido foi o")
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(rapido.offset + 1)º").font(Folha.numero(64)).foregroundStyle(Folha.tinta)
                Text("em \(formatarPace(rapido.element))/km").font(Folha.numero(30)).foregroundStyle(Folha.tinta)
            }
            Text("O MAIS LENTO, O \(lento.offset + 1)º: \(formatarPace(lento.element))/KM")
                .font(Folha.rotulo(18)).foregroundStyle(Folha.cinza)
            Rodape().padding(.top, 8)
        }
        .padding(22)
    }
}

private struct BarrasRitmo: View {
    let paces: [Double]
    let media: Double
    let altitude: [Double]?

    var body: some View {
        Canvas { ctx, t in
            let lo = (paces.min() ?? 0) - 10, hi = (paces.max() ?? 1) + 5
            let w = t.width / CGFloat(paces.count)
            if let alt = altitude, alt.count > 1, let a0 = alt.min(), let a1 = alt.max(), a1 > a0 {
                var p = Path()
                p.move(to: CGPoint(x: 0, y: t.height))
                for (i, a) in alt.enumerated() {
                    p.addLine(to: CGPoint(x: (CGFloat(i) + 0.5) * w, y: t.height - (a - a0) / (a1 - a0) * t.height * 0.35))
                }
                p.addLine(to: CGPoint(x: t.width, y: t.height))
                p.closeSubpath()
                ctx.fill(p, with: .color(Folha.linha.opacity(0.25)))
            }
            for (i, s) in paces.enumerated() {
                // mais rápido = barra mais alta
                let h = max(4, (hi - s) / (hi - lo) * t.height * 0.95)
                let r = CGRect(x: CGFloat(i) * w + w * 0.15, y: t.height - h, width: w * 0.7, height: h)
                let cor = s <= media ? Folha.azul : (i >= 30 ? Folha.laranja : Folha.rosa)
                ctx.fill(Path(roundedRect: r, cornerRadius: w * 0.35), with: .color(cor.opacity(0.85)))
            }
            let ym = t.height - (hi - media) / (hi - lo) * t.height * 0.95
            var linha = Path()
            linha.move(to: CGPoint(x: 0, y: ym))
            linha.addLine(to: CGPoint(x: t.width, y: ym))
            ctx.stroke(linha, with: .color(Folha.tinta.opacity(0.6)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            for k in [10, 21, 30, 42] where k <= paces.count {
                ctx.draw(Text("\(k)").font(Folha.rotulo(12)).foregroundColor(Folha.cinza),
                         at: CGPoint(x: (CGFloat(k) - 0.5) * w, y: t.height + 8))
            }
        }
        .padding(.bottom, 14)
    }
}

// MARK: - 6. O preparo

private struct PaginaPreparo: View {
    let m: Maratona
    let pr: Maratona.Preparo

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Rotulo("Até a largada você correu")
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(pr.km.formatted(.number.precision(.fractionLength(0)).locale(Locale(identifier: "pt_BR"))))
                    .font(Folha.numero(74)).foregroundStyle(Folha.tinta)
                Text("km").font(Folha.numero(36)).foregroundStyle(Folha.tinta)
            }
            Text("EM \(pr.corridas) CORRIDAS NAS \(pr.semanasKm.count) SEMANAS ANTES DA PROVA").font(Folha.rotulo(17)).foregroundStyle(Folha.cinza)
                .lineLimit(1).minimumScaleFactor(0.6)
            Canvas { ctx, t in
                let maior = max(pr.semanasKm.max() ?? 1, 1)
                let w = t.width / CGFloat(pr.semanasKm.count)
                for (i, km) in pr.semanasKm.enumerated() {
                    let h = km / maior * (t.height - 40)
                    let r = CGRect(x: CGFloat(i) * w + w * 0.18, y: t.height - 18 - h, width: w * 0.64, height: h)
                    ctx.fill(Path(roundedRect: r, cornerRadius: 4), with: .color(i == pr.semanasKm.count - 1 ? Folha.laranja : Folha.azul.opacity(0.75)))
                    if km > 0 {
                        ctx.draw(Text("\(Int(km.rounded()))").font(Folha.rotulo(12)).foregroundColor(Folha.tinta),
                                 at: CGPoint(x: r.midX, y: r.minY - 8))
                    }
                }
            }
            .frame(maxHeight: .infinity)
            .padding(.vertical, 8)
            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 4) {
                GridRow { Rotulo("Maior longão"); Rotulo("Longões de 30+") }
                GridRow {
                    Text("\(String(format: "%.1f", pr.longaoKm).replacingOccurrences(of: ".", with: ",")) km").font(Folha.numero(34))
                    Text("\(pr.longoes30)").font(Folha.numero(34))
                }
                .foregroundStyle(Folha.tinta)
            }
            Rodape().padding(.top, 8)
        }
        .padding(22)
    }
}

// MARK: - 7. O carimbo

private struct PaginaCarimbo: View {
    let m: Maratona
    let recorde: Bool
    var verProva: () -> Void
    @State private var batido = false

    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            ZStack {
                RoundedRectangle(cornerRadius: 14).stroke(Folha.azul, lineWidth: 3)
                RoundedRectangle(cornerRadius: 10).stroke(Folha.azul, lineWidth: 1).padding(6)
                VStack(spacing: 6) {
                    Text("ENTRADA · ARRIVAL").font(Folha.rotulo(16)).tracking(2)
                    Text(m.local.uppercased()).font(Folha.rotulo(34)).lineLimit(1).minimumScaleFactor(0.5)
                    Text(m.dataLonga.uppercased()).font(Folha.rotulo(15))
                    Divider().overlay(Folha.azul)
                    Text(formatarDuracao(m.tempoSeg)).font(Folha.numero(46))
                    Text("42,195 KM · \(m.numero)ª MARATONA").font(Folha.rotulo(15)).tracking(1)
                }
                .padding(22)
            }
            .foregroundStyle(Folha.azul)
            .frame(width: 250, height: 230)
            .rotationEffect(.degrees(-8))
            .scaleEffect(batido ? 1 : 1.8)
            .opacity(batido ? 0.85 : 0)

            if recorde {
                Text("★ RECORDE PESSOAL")
                    .font(Folha.rotulo(22)).foregroundStyle(Folha.rosa)
                    .padding(.horizontal, 14).padding(.vertical, 6)
                    .overlay(Capsule().stroke(Folha.rosa, lineWidth: 2))
                    .rotationEffect(.degrees(6))
                    .opacity(batido ? 1 : 0)
            }
            Spacer()
            Button(action: verProva) {
                Label("Ver a prova completa", systemImage: "arrow.right")
                    .font(.headline)
                    .padding(.horizontal, 20).padding(.vertical, 12)
                    .background(Folha.azul, in: Capsule())
                    .foregroundStyle(.white)
            }
            Rodape()
        }
        .padding(22)
        .onAppear {
            withAnimation(.spring(duration: 0.35, bounce: 0.35).delay(0.25)) { batido = true }
        }
        .sensoryFeedback(.impact(weight: .heavy), trigger: batido)
    }
}
