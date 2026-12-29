import SwiftUI

private let ptBR = Locale(identifier: "pt_BR")

// Km de cada tênis (GET/POST /api/tenis). As contas são do site; aqui só mostra e escolhe.

struct TenisCorrida: Codable, Identifiable, Hashable {
    var id: String
    var nome: String
    var kmInicial: Double
    var kmCorridas: Double
    var kmTotal: Double
    var corridas: Int
    var padrao: Bool
    var aposentado: Bool
}

struct PainelTenis: Codable {
    struct Corrida: Codable {
        var chaves: [String]
        var inicio: String
        var tenisId: String?
        var manual: Bool
    }
    var tenis: [TenisCorrida]
    var padraoId: String?
    var padraoDesde: String?
    var corridas: [Corrida]
}

private func formatarKm(_ km: Double) -> String {
    km.formatted(.number.precision(.fractionLength(1)).locale(ptBR))
}

@Observable
@MainActor
final class TenisStore {
    static let comum = TenisStore()

    private(set) var painel: PainelTenis?
    private(set) var salvando = false
    var erro: String?

    var tenis: [TenisCorrida] { painel?.tenis ?? [] }

    func carregar() async {
        guard Servidor.configurado else { erro = Servidor.Erro.semToken.localizedDescription; return }
        do {
            painel = try JSONDecoder().decode(PainelTenis.self, from: try await Servidor.executar(try Servidor.requisicao("api/tenis")))
            erro = nil
        } catch {
            if !Task.isCancelled { erro = error.localizedDescription }
        }
    }

    /// Manda uma mudança ao site e fica com o painel atualizado. Devolve se deu certo.
    @discardableResult
    func enviar(_ corpo: [String: Any]) async -> Bool {
        salvando = true
        defer { salvando = false }
        do {
            var req = try Servidor.requisicao("api/tenis", metodo: "POST")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: corpo)
            painel = try JSONDecoder().decode(PainelTenis.self, from: try await Servidor.executar(req))
            erro = nil
            return true
        } catch {
            erro = error.localizedDescription
            return false
        }
    }

    /// O tênis de uma corrida: o que o site diz ou, se ela ainda não chegou lá, o padrão atual.
    func escolha(de r: ResumoCorrida) -> (tenis: TenisCorrida?, manual: Bool) {
        guard let painel else { return (nil, false) }
        if let c = painel.corridas.first(where: { $0.chaves.contains(r.id) }) ?? maisProxima(de: r.data, em: painel.corridas) {
            return (tenis.first { $0.id == c.tenisId }, c.manual)
        }
        if let desde = painel.padraoDesde.flatMap(ISO8601DateFormatter.comFracao.date(from:)), r.data >= desde {
            return (tenis.first { $0.id == painel.padraoId }, false)
        }
        return (nil, false)
    }

    /// corridas antigas podem estar no site só com a chave do Strava: acha pelo horário (até 15 min)
    private func maisProxima(de data: Date, em corridas: [PainelTenis.Corrida]) -> PainelTenis.Corrida? {
        corridas
            .compactMap { c in ISO8601DateFormatter.comFracao.date(from: c.inicio).map { (c, abs($0.timeIntervalSince(data))) } }
            .filter { $0.1 <= 15 * 60 }
            .min { $0.1 < $1.1 }?.0
    }

    func escolher(_ tenisId: String?, para r: ResumoCorrida) async {
        await enviar([
            "acao": "escolher", "chave": r.id, "tenisId": tenisId ?? "",
            "inicio": ISO8601DateFormatter.comFracao.string(from: r.data),
        ])
    }
}

// MARK: - Na corrida

struct BlocoTenis: View {
    let resumo: ResumoCorrida
    private var store: TenisStore { .comum }
    @State private var cadastrando = false

    var body: some View {
        let atual = store.escolha(de: resumo)
        HStack(spacing: 12) {
            IconeTreino(simbolo: "shoe.fill", cor: Tema.azul)
            VStack(alignment: .leading, spacing: 2) {
                Text(atual.tenis?.nome ?? "Sem tênis").font(.headline).foregroundStyle(Tema.texto).lineLimit(2)
                if let t = atual.tenis {
                    Text("\(formatarKm(t.kmTotal)) km" + (atual.manual ? "" : " · tênis padrão")).font(.subheadline).foregroundStyle(Tema.textoSuave)
                }
                if let erro = store.erro { Text(erro).font(.caption).foregroundStyle(Tema.vermelho) }
            }
            Spacer(minLength: 6)
            if store.salvando {
                ProgressView()
            } else if store.painel != nil {
                if store.tenis.contains(where: { !$0.aposentado }) {
                    Menu("Trocar") {
                        ForEach(store.tenis.filter { !$0.aposentado || $0.id == atual.tenis?.id }) { t in
                            Button { Task { await store.escolher(t.id, para: resumo) } } label: {
                                if t.id == atual.tenis?.id { Label(t.nome, systemImage: "checkmark") } else { Text(t.nome) }
                            }
                        }
                        Divider()
                        Button("Sem tênis") { Task { await store.escolher(nil, para: resumo) } }
                    }
                    .font(.subheadline.weight(.semibold))
                } else {
                    Button("Cadastrar") { cadastrando = true }.font(.subheadline.weight(.semibold))
                }
            }
        }
        .padding(14)
        .cartao()
        .task { await store.carregar() }
        .sheet(isPresented: $cadastrando) { EditarTenisView(tenis: nil) }
    }
}

// MARK: - Lista e cadastro

struct TenisView: View {
    @Environment(\.dismiss) private var dismiss
    private var store: TenisStore { .comum }
    @State private var editando: TenisCorrida?
    @State private var cadastrando = false

    var body: some View {
        NavigationStack {
            List {
                if let erro = store.erro {
                    Label(erro, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.footnote)
                }
                if store.painel == nil, store.erro == nil { ProgressView().frame(maxWidth: .infinity) }
                Section {
                    ForEach(store.tenis) { t in
                        Button { editando = t } label: { linha(t) }
                    }
                    Button("Cadastrar tênis", systemImage: "plus") { cadastrando = true }.disabled(store.painel == nil)
                } footer: {
                    Text("Cada corrida soma no tênis padrão do dia. Para trocar, abra a corrida em Resultados. Mudar o padrão vale das próximas corridas em diante.")
                }
            }
            .navigationTitle("Tênis")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fechar") { dismiss() } } }
            .refreshable { await store.carregar() }
            .task { await store.carregar() }
            .sheet(item: $editando) { EditarTenisView(tenis: $0) }
            .sheet(isPresented: $cadastrando) { EditarTenisView(tenis: nil) }
        }
        .preferredColorScheme(.light)
    }

    private func linha(_ t: TenisCorrida) -> some View {
        HStack(spacing: 12) {
            IconeTreino(simbolo: "shoe.fill", cor: t.aposentado ? Tema.cinzaPausa : Tema.azul)
            VStack(alignment: .leading, spacing: 4) {
                Text(t.nome).font(.headline).foregroundStyle(Tema.texto)
                Text(t.corridas == 1 ? "1 corrida" : "\(t.corridas) corridas").font(.subheadline).foregroundStyle(Tema.textoSuave)
                if t.padrao { Selo(texto: "Padrão", cor: Tema.aqua) } else if t.aposentado { Selo(texto: "Aposentado", cor: Tema.cinzaPausa) }
            }
            Spacer()
            Text("\(formatarKm(t.kmTotal)) km").font(.title3.bold()).monospacedDigit().foregroundStyle(Tema.texto)
        }
        .contentShape(Rectangle())
    }
}

struct EditarTenisView: View {
    /// nil = cadastrar
    let tenis: TenisCorrida?
    @Environment(\.dismiss) private var dismiss
    private var store: TenisStore { .comum }
    @State private var nome: String
    @State private var kmInicial: String
    @State private var padrao: Bool
    @State private var desde = Date()

    init(tenis: TenisCorrida?) {
        self.tenis = tenis
        _nome = State(initialValue: tenis?.nome ?? "")
        _kmInicial = State(initialValue: tenis.map { $0.kmInicial.formatted(.number.precision(.fractionLength(0...2)).grouping(.never).locale(ptBR)) } ?? "")
        // o primeiro tênis já sugere ser o padrão
        _padrao = State(initialValue: tenis == nil && TenisStore.comum.tenis.isEmpty)
    }

    private var km: Double? {
        let s = kmInicial.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        if s.isEmpty { return 0 }
        guard let v = Double(s), (0...10_000).contains(v) else { return nil }
        return v
    }

    private var nomeLimpo: String { nome.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Nome", text: $nome)
                    LabeledContent("Km inicial") {
                        TextField("0", text: $kmInicial).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                    }
                } footer: {
                    if let tenis {
                        Text("\(formatarKm(tenis.kmCorridas)) km em corridas + \(formatarKm(tenis.kmInicial)) km iniciais = \(formatarKm(tenis.kmTotal)) km.")
                    } else {
                        Text("Km inicial é o que o tênis já rodou antes de ser cadastrado.")
                    }
                }
                if let tenis {
                    Section {
                        if !tenis.padrao, !tenis.aposentado { Button("Tornar padrão") { agir("padrao") } }
                        Button(tenis.aposentado ? "Reativar" : "Aposentar") { agir(tenis.aposentado ? "reativar" : "aposentar") }
                        if tenis.corridas == 0 { Button("Excluir", role: .destructive) { agir("excluir") } }
                    }
                } else {
                    Section {
                        Toggle("Usar como tênis padrão", isOn: $padrao)
                        if padrao { DatePicker("A partir de", selection: $desde, in: ...Date(), displayedComponents: .date) }
                    } footer: {
                        if padrao { Text("As corridas desse dia em diante contam neste tênis, menos as que você trocar à mão. O km inicial é o que ele já tinha antes dessa data.") }
                    }
                }
                if let erro = store.erro {
                    Section { Label(erro, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.footnote) }
                }
            }
            .disabled(store.salvando)
            .navigationTitle(tenis == nil ? "Cadastrar tênis" : "Editar tênis")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(store.salvando ? "Salvando…" : "Salvar") { salvar() }
                        .disabled(store.salvando || nomeLimpo.isEmpty || km == nil)
                }
            }
        }
        .environment(\.locale, ptBR)
        .preferredColorScheme(.light)
    }

    private func salvar() {
        guard let km else { return }
        var corpo: [String: Any] = ["acao": tenis == nil ? "criar" : "editar", "nome": nomeLimpo, "kmInicial": km]
        if let tenis {
            corpo["id"] = tenis.id
        } else if padrao {
            let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: desde)
            corpo["padrao"] = true
            corpo["desde"] = String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
        }
        Task { if await store.enviar(corpo) { dismiss() } }
    }

    private func agir(_ acao: String) {
        guard let tenis else { return }
        Task { if await store.enviar(["acao": acao, "id": tenis.id]) { dismiss() } }
    }
}
