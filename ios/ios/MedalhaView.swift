import CoreImage
import CoreLocation
import PhotosUI
import SwiftUI
import Vision

// MARK: - Medalhas das maratonas
// A foto da medalha usa a mesma guarda das outras fotos (/api/fotos-treino), com chave própria: uma por prova.

extension Maratona {
    var chaveMedalha: String { "medalha-\(chaveFotos)" }
}

extension FotosStore {
    func medalha(_ m: Maratona) -> FotoTreino? { fotos(m.chaveMedalha).max { $0.criadaEm < $1.criadaEm } }
}

/// Recorta a medalha do fundo e a põe sobre o escuro das provas, com um brilho dourado atrás.
/// As bordas ficam da mesma cor do cartaz, então a imagem se funde com ele sem emenda.
enum RecorteMedalha {
    nonisolated static func recortar(_ dados: Data) -> Data? {
        guard let original = UIImage(data: dados)?.cgImage else { return nil }
        let leitor = VNImageRequestHandler(cgImage: original)
        let pedido = VNGenerateForegroundInstanceMaskRequest()
        guard (try? leitor.perform([pedido])) != nil, let achado = pedido.results?.first, !achado.allInstances.isEmpty,
              let buffer = try? achado.generateMaskedImage(ofInstances: achado.allInstances, from: leitor, croppedToInstancesExtent: true)
        else { return nil }
        let ci = CIImage(cvPixelBuffer: buffer)
        guard let recorte = CIContext().createCGImage(ci, from: ci.extent) else { return nil }
        return compor(UIImage(cgImage: recorte))
    }

    nonisolated static func compor(_ recorte: UIImage) -> Data? {
        let lado: CGFloat = 1200
        let fundo = UIColor(red: 0.10, green: 0.11, blue: 0.14, alpha: 1) // = escuroProva
        let formato = UIGraphicsImageRendererFormat()
        formato.scale = 1
        formato.opaque = true
        formato.preferredRange = .standard
        return UIGraphicsImageRenderer(size: CGSize(width: lado, height: lado), format: formato).jpegData(withCompressionQuality: 0.88) { ctx in
            fundo.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: lado, height: lado))
            let brilho = [UIColor(red: 0.42, green: 0.33, blue: 0.14, alpha: 1).cgColor, fundo.cgColor] as CFArray
            if let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: brilho, locations: [0, 1]) {
                let centro = CGPoint(x: lado / 2, y: lado / 2)
                ctx.cgContext.drawRadialGradient(g, startCenter: centro, startRadius: 0, endCenter: centro, endRadius: lado * 0.48, options: [])
            }
            let area = lado * 0.88
            let escala = min(area / recorte.size.width, area / recorte.size.height)
            let t = CGSize(width: recorte.size.width * escala, height: recorte.size.height * escala)
            recorte.draw(in: CGRect(x: (lado - t.width) / 2, y: (lado - t.height) / 2, width: t.width, height: t.height))
        }
    }
}

// MARK: - Bloco no detalhe da maratona

struct BlocoMedalha: View {
    let m: Maratona
    let store: MaratonasStore
    private let fotos = FotosStore.comum
    @State private var escolhida: PhotosPickerItem?
    @State private var preparando = false
    @State private var previa: PreviaMedalha?
    @State private var cartaz: CartazPronto?
    @State private var montando = false
    @State private var aviso: String?
    @State private var confirmarExclusao = false

    var body: some View {
        Group {
            if let foto = fotos.medalha(m) { comMedalha(foto) } else { semMedalha }
        }
        .onChange(of: escolhida) { _, item in
            guard let item else { return }
            escolhida = nil
            Task { await preparar(item) }
        }
        .sheet(item: $previa) { p in PreviaMedalhaView(m: m, previa: p) }
        .fullScreenCover(item: $cartaz) { CartazCheio(cartaz: $0, titulo: m.rotulo) }
        .confirmationDialog("Excluir a foto da medalha? A original continua na sua Fototeca.", isPresented: $confirmarExclusao, titleVisibility: .visible) {
            Button("Excluir", role: .destructive) { Task { if let f = fotos.medalha(m) { aviso = await fotos.apagar(f) } } }
            Button("Cancelar", role: .cancel) {}
        }
    }

    private var semMedalha: some View {
        VStack(spacing: 8) {
            PhotosPicker(selection: $escolhida, matching: .images, preferredItemEncoding: .compatible) {
                HStack(spacing: 14) {
                    Image(systemName: "medal").font(.system(size: 34)).foregroundStyle(Tema.ouro)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Colocar a foto da medalha").font(.headline).foregroundStyle(Tema.texto)
                        Text("Com ela o app monta um cartaz da prova").font(.footnote).foregroundStyle(Tema.textoSuave)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    if preparando { ProgressView() } else { Image(systemName: "plus").font(.headline).foregroundStyle(Tema.ouro) }
                }
                .padding(16)
                .frame(maxWidth: .infinity)
                .background(Tema.ouro.opacity(0.08), in: RoundedRectangle(cornerRadius: 20))
                .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Tema.ouro.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, dash: [7, 5])))
            }
            .disabled(preparando)
            avisoTexto
        }
    }

    private func comMedalha(_ foto: FotoTreino) -> some View {
        VStack(spacing: 12) {
            FotoTreinoView(foto: foto, miniatura: false)
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: 280)
                .clipShape(RoundedRectangle(cornerRadius: 18))
                .accessibilityLabel("Medalha: \(m.nome)")
            HStack(spacing: 10) {
                Button { Task { await montar(foto) } } label: {
                    HStack { if montando { ProgressView() }; Label("Ver o cartaz", systemImage: "photo.artframe") }
                }
                .buttonStyle(BotaoPrincipal())
                .disabled(montando || preparando)
                PhotosPicker(selection: $escolhida, matching: .images, preferredItemEncoding: .compatible) {
                    Group { if preparando { ProgressView().tint(.white) } else { Image(systemName: "arrow.triangle.2.circlepath.camera") } }.modifier(BotaoRedondoEscuro())
                }
                .accessibilityLabel("Trocar a foto da medalha")
                Button { confirmarExclusao = true } label: { Image(systemName: "trash").modifier(BotaoRedondoEscuro()) }
                    .accessibilityLabel("Excluir a foto da medalha")
            }
            avisoTexto
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(escuroProva, in: RoundedRectangle(cornerRadius: 22))
    }

    @ViewBuilder private var avisoTexto: some View {
        if let aviso { Text(aviso).font(.footnote).foregroundStyle(Tema.vermelho) }
    }

    private func preparar(_ item: PhotosPickerItem) async {
        preparando = true
        aviso = nil
        defer { preparando = false }
        guard let dados = try? await item.loadTransferable(type: Data.self) else { aviso = "Não consegui abrir essa foto."; return }
        let pronta = await Task.detached { () -> PreviaMedalha? in
            guard let r = RedutorFoto.reduzir(dados) else { return nil }
            return PreviaMedalha(original: r.jpeg, recortada: RecorteMedalha.recortar(r.jpeg))
        }.value
        if let pronta { previa = pronta } else { aviso = "Formato de foto não reconhecido." }
    }

    private func montar(_ foto: FotoTreino) async {
        montando = true
        aviso = nil
        defer { montando = false }
        guard let img = await fotos.imagem(foto, miniatura: false) else { aviso = "Não consegui baixar a medalha."; return }
        cartaz = CartazPronto(m: m, medalha: img, rota: store.rotas[m.id] ?? [], recorde: store.melhor?.id == m.id, total: store.todas.count)
        if cartaz == nil { aviso = "Não consegui montar o cartaz." }
    }
}

private struct BotaoRedondoEscuro: ViewModifier {
    func body(content: Content) -> some View {
        content.font(.headline).foregroundStyle(.white).frame(width: 52, height: 52).background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 18))
    }
}

struct PreviaMedalha: Identifiable, Sendable {
    let id = UUID()
    let original: Data
    /// nil = o iPhone não conseguiu separar a medalha do fundo
    let recortada: Data?
}

/// Mostra a medalha recortada (ou a foto inteira) antes de enviar.
private struct PreviaMedalhaView: View {
    let m: Maratona
    let previa: PreviaMedalha
    @Environment(\.dismiss) private var dismiss
    @State private var recortar = true
    @State private var salvando = false
    @State private var aviso: String?

    private var escolhida: Data { recortar ? (previa.recortada ?? previa.original) : previa.original }

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                if let img = UIImage(data: escolhida) {
                    Color.clear.aspectRatio(1, contentMode: .fit)
                        .overlay { Image(uiImage: img).resizable().scaledToFill() }
                        .clipShape(RoundedRectangle(cornerRadius: 22))
                }
                if previa.recortada != nil {
                    Toggle("Recortar do fundo", isOn: $recortar).font(.headline).foregroundStyle(.white).tint(Tema.ouro)
                } else {
                    Text("Não deu para separar a medalha do fundo. Uma foto com fundo liso costuma funcionar melhor.")
                        .font(.footnote).foregroundStyle(.white.opacity(0.7))
                }
                if let aviso { Text(aviso).font(.footnote).foregroundStyle(Tema.laranja) }
                Spacer(minLength: 0)
                Button { Task { await salvar() } } label: { HStack { if salvando { ProgressView() }; Text(salvando ? "Enviando…" : "Usar esta medalha") } }
                    .buttonStyle(BotaoPrincipal())
                    .disabled(salvando)
            }
            .padding(20)
            .background(escuroProva)
            .navigationTitle(m.rotulo)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() }.disabled(salvando) } }
        }
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(salvando)
    }

    private func salvar() async {
        salvando = true
        defer { salvando = false }
        aviso = await FotosStore.comum.guardarUnica(escolhida, chave: m.chaveMedalha)
        if aviso == nil { dismiss() }
    }
}

// MARK: - Cartaz

/// A montagem: medalha, percurso, tempo e os números da prova. 360 × 450 pontos, exportado em 1080 × 1350.
struct CartazMedalha: View {
    let m: Maratona
    let medalha: UIImage
    let rota: [CLLocationCoordinate2D]
    let recorde: Bool

    private var numeros: [(String, String)] {
        var n = [("PACE", "\(formatarPace(m.paceSeg))/km")]
        if let v = m.fcMedia { n.append(("FC MÉDIA", "\(Int(v.rounded())) bpm")) }
        if let v = m.elevacaoM, v > 0 { n.append(("SUBIDA", "\(Int(v)) m")) }
        if let v = m.temperatura { n.append(("TEMPERATURA", "\(Int(v.rounded()))°C")) }
        n.append(("VPONTO", numeroBR(m.vponto)))
        return Array(n.prefix(4))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(m.nome).font(.system(size: 21, weight: .heavy)).foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.7)
                    Text([m.cidade.map { c in m.pais.map { "\(c), \($0)" } ?? c }, m.dataLonga].compactMap { $0 }.joined(separator: " · "))
                        .font(.system(size: 10.5, weight: .medium)).foregroundStyle(.white.opacity(0.65)).lineLimit(1).minimumScaleFactor(0.7)
                }
                Spacer(minLength: 0)
                Text(m.bandeira).font(.system(size: 34))
            }

            Image(uiImage: medalha).resizable().scaledToFill()
                .frame(width: 224, height: 224)
                .clipShape(RoundedRectangle(cornerRadius: 18))
                .padding(.vertical, 6)

            HStack(alignment: .center, spacing: 14) {
                if rota.count > 1 {
                    TracoRota(pontos: rota).stroke(Tema.ouro, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        .frame(width: 74, height: 62)
                }
                VStack(alignment: rota.count > 1 ? .leading : .center, spacing: 1) {
                    Text(recorde ? "\(m.numero)ª MARATONA · RECORDE PESSOAL" : "\(m.numero)ª MARATONA")
                        .font(.system(size: 9.5, weight: .bold)).tracking(0.8).foregroundStyle(.white.opacity(0.75)).lineLimit(1).minimumScaleFactor(0.7)
                    Text(formatarDuracao(m.tempoSeg)).font(.system(size: 50, weight: .heavy)).monospacedDigit().foregroundStyle(Tema.ouro)
                        .lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            .frame(maxWidth: .infinity, alignment: rota.count > 1 ? .leading : .center)

            Spacer(minLength: 6)
            HStack(spacing: 0) {
                ForEach(numeros, id: \.0) { n in
                    VStack(spacing: 2) {
                        Text(n.0).font(.system(size: 7.5, weight: .bold)).tracking(0.6).foregroundStyle(.white.opacity(0.55))
                        Text(n.1).font(.system(size: 13, weight: .bold)).monospacedDigit().foregroundStyle(.white)
                    }
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.top, 9)
            .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.16)).frame(height: 1) }
        }
        .padding(22)
        .frame(width: 360, height: 450)
        .background(escuroProva)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Tema.ouro.opacity(0.55), lineWidth: 1).padding(9))
        .environment(\.dynamicTypeSize, .large)
    }
}

/// Fundo da Tela Bloqueada: do tamanho exato da tela, com o alto livre para o relógio e os widgets
/// e o pé livre para a lanterna e a câmera.
struct FundoMedalha: View {
    let m: Maratona
    let medalha: UIImage
    let rota: [CLLocationCoordinate2D]
    let recorde: Bool
    let tela: CGSize

    var body: some View {
        let k = tela.width / 393 // desenhado sobre uma tela de 393 pontos
        let lado = min(300 * k, tela.height * 0.36)
        VStack(spacing: 0) {
            Color.clear.frame(height: tela.height * 0.33)
            Image(uiImage: medalha).resizable().scaledToFill()
                .frame(width: lado, height: lado)
                .clipShape(RoundedRectangle(cornerRadius: 24 * k))
            HStack(spacing: 16 * k) {
                if rota.count > 1 {
                    TracoRota(pontos: rota).stroke(Tema.ouro, style: StrokeStyle(lineWidth: 2 * k, lineCap: .round, lineJoin: .round))
                        .frame(width: 58 * k, height: 58 * k)
                }
                VStack(alignment: rota.count > 1 ? .leading : .center, spacing: 0) {
                    Text(m.rotulo).font(.system(size: 17 * k, weight: .bold)).foregroundStyle(.white)
                    Text(formatarDuracao(m.tempoSeg)).font(.system(size: 46 * k, weight: .heavy)).monospacedDigit().foregroundStyle(Tema.ouro)
                    if recorde {
                        Text("RECORDE PESSOAL").font(.system(size: 10 * k, weight: .bold)).tracking(k).foregroundStyle(.white.opacity(0.75))
                    }
                }
                .lineLimit(1).minimumScaleFactor(0.6)
            }
            .padding(.top, 10 * k)
            .padding(.horizontal, 28 * k)
            Spacer(minLength: 0)
        }
        .frame(width: tela.width, height: tela.height)
        .background(escuroProva)
        .environment(\.dynamicTypeSize, .large)
    }
}

/// O percurso só como traço, sem mapa.
private struct TracoRota: Shape {
    let pontos: [CLLocationCoordinate2D]

    nonisolated func path(in r: CGRect) -> Path {
        // a longitude encolhe com a latitude: corrige para o traçado não achatar
        let k = cos((pontos.first?.latitude ?? 0) * .pi / 180)
        let xy = pontos.map { CGPoint(x: $0.longitude * k, y: -$0.latitude) }
        guard let x0 = xy.map(\.x).min(), let x1 = xy.map(\.x).max(), let y0 = xy.map(\.y).min(), let y1 = xy.map(\.y).max() else { return Path() }
        let e = min(r.width / max(x1 - x0, 1e-6), r.height / max(y1 - y0, 1e-6))
        let dx = r.midX - (x0 + x1) / 2 * e, dy = r.midY - (y0 + y1) / 2 * e
        var p = Path()
        p.addLines(xy.map { CGPoint(x: $0.x * e + dx, y: $0.y * e + dy) })
        return p
    }
}

/// Uma imagem pronta e o arquivo dela para o menu de compartilhar.
struct ImagemPronta {
    let imagem: UIImage
    let arquivo: URL

    init?(_ conteudo: some View, escala: CGFloat, nome: String) {
        let r = ImageRenderer(content: conteudo)
        r.scale = escala
        r.isOpaque = true
        guard let img = r.uiImage, let jpeg = img.jpegData(compressionQuality: 0.93) else { return nil }
        let url = FileManager.default.temporaryDirectory.appending(path: "\(nome.replacingOccurrences(of: "/", with: "-")).jpg")
        guard (try? jpeg.write(to: url)) != nil else { return nil }
        imagem = img
        arquivo = url
    }
}

struct CartazPronto: Identifiable {
    let id = UUID()
    let cartaz: ImagemPronta
    let fundo: ImagemPronta

    init?(m: Maratona, medalha: UIImage, rota: [CLLocationCoordinate2D], recorde: Bool, total: Int) {
        let tela = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen }.first
        let pixels = tela?.nativeBounds.size ?? CGSize(width: 1179, height: 2556)
        let escala = tela?.nativeScale ?? 3
        let pontos = CGSize(width: pixels.width / escala, height: pixels.height / escala)
        guard let cartaz = ImagemPronta(CartazMedalha(m: m, medalha: medalha, rota: rota, recorde: recorde), escala: 3, nome: "Medalha \(m.rotulo)"),
              let fundo = ImagemPronta(FundoMedalha(m: m, medalha: medalha, rota: rota, recorde: recorde, tela: pontos), escala: escala, nome: "Fundo \(m.rotulo)")
        else { return nil }
        self.cartaz = cartaz
        self.fundo = fundo
    }
}

private struct CartazCheio: View {
    let cartaz: CartazPronto
    let titulo: String
    @Environment(\.dismiss) private var dismiss
    @State private var comoFundo = false

    private var atual: ImagemPronta { comoFundo ? cartaz.fundo : cartaz.cartaz }

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 12) {
                Picker("Formato", selection: $comoFundo) {
                    Text("Cartaz").tag(false)
                    Text("Fundo de tela").tag(true)
                }
                .pickerStyle(.segmented)
                Button { dismiss() } label: { Image(systemName: "xmark").modifier(BotaoRedondoEscuro()) }.accessibilityLabel("Fechar")
            }
            Spacer(minLength: 0)
            Image(uiImage: atual.imagem).resizable().scaledToFit()
                .overlay { if comoFundo { RelogioDeExemplo() } }
                .clipShape(RoundedRectangle(cornerRadius: comoFundo ? 34 : 14))
                .overlay { if comoFundo { RoundedRectangle(cornerRadius: 34).stroke(.white.opacity(0.3), lineWidth: 1) } }
                .accessibilityLabel(comoFundo ? "Fundo de tela com a medalha: \(titulo)" : "Cartaz da medalha: \(titulo)")
            Spacer(minLength: 0)
            if comoFundo {
                Text("O relógio é só um exemplo e não sai na imagem. Salve a imagem, abra-a no app Fotos, toque em Compartilhar e escolha usar como fundo de tela.")
                    .font(.footnote).foregroundStyle(.white.opacity(0.7)).multilineTextAlignment(.center)
            }
            ShareLink(item: atual.arquivo, preview: SharePreview(titulo, image: Image(uiImage: atual.imagem))) {
                Label("Compartilhar ou salvar", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(BotaoPrincipal())
        }
        .padding(20)
        .background(.black)
        .preferredColorScheme(.dark)
    }
}

/// Mostra na prévia onde o relógio e os botões da Tela Bloqueada vão ficar.
private struct RelogioDeExemplo: View {
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            Text("9:41").font(.system(size: w * 0.25, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
                .position(x: w / 2, y: h * 0.165)
            ForEach([0.17, 0.83], id: \.self) { x in
                Circle().fill(.white.opacity(0.18)).frame(width: w * 0.125).position(x: w * x, y: h * 0.92)
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Quadro de medalhas (aba Maratonas)

struct QuadroMedalhas: View {
    let store: MaratonasStore
    var abrir: (Maratona) -> Void

    var body: some View {
        let fotos = FotosStore.comum
        let quantas = store.todas.filter { fotos.medalha($0) != nil }.count
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Medalhas").font(.title3.bold()).foregroundStyle(.white)
                Spacer()
                Text("\(quantas) de \(store.todas.count)").font(.subheadline).monospacedDigit().foregroundStyle(.white.opacity(0.65))
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 10, alignment: .top)], spacing: 14) {
                ForEach(store.todas.reversed()) { m in
                    Button { abrir(m) } label: {
                        VStack(spacing: 5) {
                            if let f = fotos.medalha(m) {
                                FotoTreinoView(foto: f).aspectRatio(1, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 14))
                            } else {
                                RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.22), style: StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
                                    .aspectRatio(1, contentMode: .fit)
                                    .overlay { Image(systemName: "plus").font(.title3).foregroundStyle(.white.opacity(0.45)) }
                            }
                            Text("\(m.bandeira) \(m.rotuloCurto)").font(.caption2.weight(.semibold)).foregroundStyle(.white.opacity(0.85)).lineLimit(1).minimumScaleFactor(0.7)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(fotos.medalha(m) == nil ? "\(m.rotulo): colocar medalha" : "Medalha de \(m.rotulo)")
                }
            }
        }
        .padding(18)
        .background(escuroProva, in: RoundedRectangle(cornerRadius: 22))
    }
}
