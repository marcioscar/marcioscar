import ImageIO
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

enum RedutorFoto {
    /// No máximo 2.000 px (o texto do recibo continua legível) e sem os dados da foto, como a localização.
    nonisolated static func reduzir(_ dados: Data) -> Data? {
        guard let fonte = CGImageSourceCreateWithData(dados as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let img = CGImageSourceCreateThumbnailAtIndex(fonte, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: 2000,
              ] as CFDictionary) else { return nil }
        let saida = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(saida, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, img, [kCGImageDestinationLossyCompressionQuality: 0.75] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? saida as Data : nil
    }
}

struct CameraView: UIViewControllerRepresentable {
    var aoTirar: (Data) -> Void
    @Environment(\.dismiss) private var fechar

    static var disponivel: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let c = UIImagePickerController()
        c.sourceType = .camera
        c.delegate = context.coordinator
        return c
    }

    func updateUIViewController(_ c: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordenador { Coordenador(self) }

    final class Coordenador: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let pai: CameraView
        init(_ pai: CameraView) { self.pai = pai }

        func imagePickerController(_ p: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let d = (info[.originalImage] as? UIImage)?.jpegData(compressionQuality: 0.95) { pai.aoTirar(d) }
            pai.fechar()
        }

        func imagePickerControllerDidCancel(_ p: UIImagePickerController) { pai.fechar() }
    }
}

/// Linha do formulário: fotografar ou escolher o comprovante.
struct CampoComprovante: View {
    @Binding var foto: Data?
    @Binding var url: String
    @State private var item: PhotosPickerItem?
    @State private var camera = false
    @State private var falhou = false

    var body: some View {
        Section {
            if let foto, let img = UIImage(data: foto) {
                Image(uiImage: img).resizable().scaledToFit().frame(maxHeight: 180).frame(maxWidth: .infinity)
                    .accessibilityLabel("Foto do comprovante")
                Button("Remover foto", role: .destructive) { self.foto = nil }
            } else {
                if let u = URL(string: url), !url.isEmpty {
                    Link(destination: u) { Label("Ver comprovante", systemImage: "doc.text.image") }
                    Button("Remover comprovante", role: .destructive) { url = "" }
                }
                if CameraView.disponivel {
                    Button { camera = true } label: { Label("Fotografar", systemImage: "camera") }
                }
                PhotosPicker(selection: $item, matching: .images) { Label("Escolher da Fototeca", systemImage: "photo") }
            }
        } header: {
            // aqui, e não na Section: ela repetiria a câmera em cada linha, e as linhas mudam quando a foto chega
            Text("Comprovante")
                .fullScreenCover(isPresented: $camera) { CameraView { usar($0) }.ignoresSafeArea() }
                .onChange(of: item) { _, novo in
                    guard let novo else { return }
                    Task {
                        if let d = try? await novo.loadTransferable(type: Data.self) { usar(d) } else { falhou = true }
                        item = nil
                    }
                }
        } footer: {
            if falhou { Text("Não consegui abrir essa foto.").foregroundStyle(.red) }
        }
    }

    private func usar(_ dados: Data) {
        Task {
            let r = await Task.detached { RedutorFoto.reduzir(dados) }.value
            falhou = r == nil
            if let r { foto = r }
        }
    }
}
