import SwiftUI

private let ptBR = Locale(identifier: "pt_BR")

// MARK: - Modelos e chamadas ao site

struct ModeloTreino: Codable, Identifiable {
    var id: String
    var nome: String
    var daniels: String
    var descricao: String
    var treino: Sessao
}

extension Servidor {
    static func listarModelosTreino() async throws -> [ModeloTreino] {
        struct Resposta: Decodable { var modelos: [ModeloTreino] }
        return try JSONDecoder().decode(Resposta.self, from: try await executar(try requisicao("api/treino-planejado"))).modelos
    }

    static func salvarPlanejado(_ s: Sessao, substituir: Bool) async throws {
        struct Corpo: Encodable { var intent = "salvar"; var treino: Sessao; var substituir: Bool }
        try await planejar(Corpo(treino: s, substituir: substituir))
    }

    static func moverPlanejado(de: String, para: String) async throws {
        struct Corpo: Encodable { var intent = "mover"; var de: String; var para: String }
        try await planejar(Corpo(de: de, para: para))
    }

    static func excluirPlanejado(data: String) async throws {
        struct Corpo: Encodable { var intent = "excluir"; var data: String }
        try await planejar(Corpo(data: data))
    }

    private static func planejar(_ corpo: some Encodable) async throws {
        var req = try requisicao("api/treino-planejado", metodo: "POST")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(corpo)
        do {
            _ = try await executar(req)
        } catch Erro.servidor(409) {
            throw ErroPlanejar.ocupado
        } catch Erro.servidor(404) {
            throw ErroPlanejar.sumiu
        }
    }
}

enum ErroPlanejar: LocalizedError {
    case ocupado, sumiu
    var errorDescription: String? {
        switch self {
        case .ocupado: "Esse dia já ganhou um treino no site. Puxe a tela Semana para atualizar."
        case .sumiu: "Esse treino não existe mais no site. Puxe a tela Semana para atualizar."
        }
    }
}

extension Sessao {
    /// Só corridas montadas à mão, de hoje em diante, podem ser mexidas pelo app.
    var editavelNoApp: Bool {
        origem == "manual" && !ehMusculacao && dataComoDate >= Calendar.current.startOfDay(for: Date())
    }

    /// Título com os números do treino: "Longão 24 km", "Cruise 4 × 1.600 m", "Tempo run 20 min", "Fácil 8 km + 6 strides".
    func tituloAtualizado(de base: String) -> String {
        guard blocos.count <= 2, let primeiro = blocos.first, let trabalho = primeiro.etapas.first(where: { $0.papel == .trabalho }) else { return base }
        func trocar(_ t: String, _ padrao: String, _ novo: String) -> String {
            guard let r = t.range(of: padrao, options: .regularExpression) else { return t }
            return t.replacingCharacters(in: r, with: novo)
        }
        // vários ritmos por repetição (fartlek): só o "N ×"
        let meta: String = {
            if let d = trabalho.distanciaM {
                if d >= 1000, primeiro.repeticoes == 1 || d >= 3000 {
                    return (d / 1000).formatted(.number.precision(.fractionLength(0...1)).locale(ptBR)) + " km"
                }
                return Int(d).formatted(.number.locale(ptBR)) + " m"
            }
            return trabalho.descricaoMeta
        }()
        var t = base
        if primeiro.repeticoes > 1 {
            if primeiro.etapas.filter({ $0.papel == .trabalho }).count > 1 {
                t = trocar(t, #"\d+ × "#, "\(primeiro.repeticoes) × ")
            } else {
                t = trocar(t, #"\d+ × [\d.,]+ ?(km|min|m|s)\b"#, "\(primeiro.repeticoes) × \(meta)")
            }
        } else {
            t = trocar(t, trabalho.distanciaM != nil ? #"\d+(,\d+)? ?km\b"# : #"\d+ min\b"#, meta)
        }
        if blocos.count == 2 { t = trocar(t, #"\d+ strides"#, "\(blocos[1].repeticoes) strides") }
        return t
    }
}

extension Sessao {
    /// Título de um treino montado à mão: "6 × 400 m + 6 × 200 m + 6 × 100 m".
    var tituloMontado: String {
        let partes = blocos.compactMap { b -> String? in
            let metas = b.etapas.filter { $0.papel == .trabalho }.map(\.descricaoMeta)
            guard !metas.isEmpty else { return nil }
            let junto = metas.joined(separator: " + ")
            if b.repeticoes == 1 { return junto }
            return "\(b.repeticoes) × " + (metas.count > 1 ? "(\(junto))" : junto)
        }
        return partes.isEmpty ? tipo.rotulo : String(partes.joined(separator: " + ").prefix(80))
    }

    /// Ponto de partida de "Montar do zero".
    static func doZero(_ dia: Date) -> Sessao {
        let data = chave(dia)
        var s = Sessao(
            id: "manual-\(data)", data: data, titulo: "", tipo: .tiros, origem: "manual",
            aquecimento: Etapa(papel: .aquecimento, tempoSeg: 900),
            blocos: [Bloco(repeticoes: 6, etapas: [
                Etapa(papel: .trabalho, distanciaM: 400).na(.z5),
                Etapa(papel: .recuperacao, tempoSeg: 60),
            ])],
            desaquecimento: Etapa(papel: .desaquecimento, distanciaM: 1000).na(.z2)
        )
        s.titulo = s.tituloMontado
        return s
    }
}

extension Etapa {
    /// A mesma etapa com a faixa de pace da zona (nil = ritmo livre, sem alerta no relógio).
    func na(_ z: Zona?) -> Etapa {
        var e = self
        let l = z.map { TabelaZonas.limites[$0.rawValue - 1] }
        e.zona = z
        e.paceRapidoSeg = l?.rapido
        e.paceLentoSeg = l?.lento
        return e
    }

    /// Faixa digitada à mão; a zona (cor e gráfico) é a do pace médio.
    mutating func usarPace(_ a: Double, _ b: Double) {
        let medio = (a + b) / 2
        paceRapidoSeg = min(a, b)
        paceLentoSeg = max(a, b)
        zona = Zona.allCases.first { medio > TabelaZonas.limites[$0.rawValue - 1].rapido } ?? .z6
    }

    var paceEhDaZona: Bool {
        guard let z = zona else { return false }
        guard let r = paceRapidoSeg, let l = paceLentoSeg else { return true }
        let t = TabelaZonas.limites[z.rawValue - 1]
        return abs(t.rapido - r) < 1 && abs(t.lento - l) < 1
    }
}

/// O que a folha de planejamento vai fazer.
enum PlanejarAlvo: Identifiable {
    case novo(Date)
    case editar(Sessao)
    var id: String {
        switch self {
        case .novo(let d): "novo-\(Sessao.chave(d))"
        case .editar(let s): "editar-\(s.id)"
        }
    }
    var dia: Date {
        switch self {
        case .novo(let d): d
        case .editar(let s): s.dataComoDate
        }
    }
}

// MARK: - Folha: escolher modelo → ajustar

struct PlanejarTreinoView: View {
    let alvo: PlanejarAlvo
    var store: TreinosStore
    var aoSalvar: () -> Void = {}
    @Environment(\.dismiss) private var dismiss
    @State private var modelos: [ModeloTreino] = []
    @State private var erro: String?
    @State private var carregando = false

    var body: some View {
        NavigationStack {
            Group {
                switch alvo {
                case .editar(let s):
                    AjustarTreino(base: s, novo: false, store: store, concluir: fechar)
                case .novo(let dia):
                    escolha(dia)
                }
            }
            .background(Tema.fundo)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
            }
        }
        .preferredColorScheme(.light)
    }

    private func fechar() {
        dismiss()
        aoSalvar()
    }

    private func escolha(_ dia: Date) -> some View {
        ScrollView {
            LazyVStack(spacing: 8) {
                if let erro {
                    Label(erro, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.orange)
                    Button("Tentar de novo") { Task { await carregar() } }.buttonStyle(.bordered)
                }
                NavigationLink {
                    AjustarTreino(base: .doZero(dia), novo: true, montado: true, store: store, concluir: fechar)
                } label: {
                    cartaoModelo(icone: "square.stack.3d.up.fill", cor: Tema.texto, nome: "Montar do zero",
                                 descricao: "Quantos blocos e etapas quiser, com o pace de cada um.", letra: nil)
                }
                .buttonStyle(.plain)
                if carregando { ProgressView().padding(.top, 40) }
                ForEach(modelos) { m in
                    NavigationLink {
                        AjustarTreino(base: preparado(m, dia), novo: true, store: store, concluir: fechar)
                    } label: {
                        cartaoModelo(icone: m.treino.tipo.icone, cor: m.treino.tipo.cor, nome: m.nome,
                                     descricao: m.descricao, letra: m.daniels == "—" ? nil : m.daniels)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
        }
        .navigationTitle(dia.formatted(.dateTime.weekday(.wide).day().month().locale(ptBR)).capitalized)
        .navigationBarTitleDisplayMode(.inline)
        .task { await carregar() }
    }

    private func cartaoModelo(icone: String, cor: Color, nome: String, descricao: String, letra: String?) -> some View {
        HStack(spacing: 12) {
            IconeTreino(simbolo: icone, cor: cor)
            VStack(alignment: .leading, spacing: 2) {
                Text(nome).font(.body.weight(.semibold)).foregroundStyle(Tema.texto)
                Text(descricao).font(.caption).foregroundStyle(Tema.textoSuave).multilineTextAlignment(.leading)
            }
            Spacer(minLength: 4)
            if let letra {
                Text(letra).font(.caption.weight(.heavy)).foregroundStyle(cor)
                    .frame(width: 26, height: 26).background(cor.opacity(0.14), in: Circle())
            }
        }
        .padding(.vertical, 12).padding(.leading, 22).padding(.trailing, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cartaoTreino(cor: cor)
    }

    private func preparado(_ m: ModeloTreino, _ dia: Date) -> Sessao {
        var s = m.treino
        s.data = Sessao.chave(dia)
        s.id = "manual-\(s.data)"
        return s
    }

    private func carregar() async {
        guard modelos.isEmpty, !carregando else { return }
        carregando = true
        defer { carregando = false }
        do {
            modelos = try await Servidor.listarModelosTreino()
            erro = nil
        } catch {
            if !Task.isCancelled { erro = error.localizedDescription }
        }
    }
}

// MARK: - Ajuste dos números

private struct AjustarTreino: View {
    let base: Sessao
    let novo: Bool
    var store: TreinosStore
    var concluir: () -> Void

    @State private var s: Sessao
    @State private var tituloManual = false
    /// blocos ou etapas entraram, saíram ou mudaram de lugar: o título passa a sair da estrutura
    @State private var montado: Bool
    @State private var editando: LocalEtapa?
    @State private var salvando = false
    @State private var erro: String?

    init(base: Sessao, novo: Bool, montado: Bool = false, store: TreinosStore, concluir: @escaping () -> Void) {
        self.base = base
        self.novo = novo
        self.store = store
        self.concluir = concluir
        _s = State(initialValue: base)
        _montado = State(initialValue: montado)
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Menu {
                        ForEach([TipoSessao.leve, .limiar, .tiros, .longao, .prova], id: \.self) { t in
                            Button { s.tipo = t } label: { Label(t.rotulo, systemImage: t.icone) }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Selo(texto: s.tipo.rotulo, cor: s.tipo.cor)
                            Image(systemName: "chevron.up.chevron.down").font(.caption2).foregroundStyle(Tema.textoSuave)
                        }
                    }
                    .accessibilityLabel("Tipo de treino: \(s.tipo.rotulo)")
                    TextField("Título", text: Binding(get: { s.titulo }, set: { s.titulo = String($0.prefix(80)); tituloManual = true }))
                        .font(.title2.weight(.heavy))
                        .foregroundStyle(Tema.texto)
                    HStack(spacing: 10) {
                        Metrica(titulo: "Distância", valor: s.kmTexto)
                        Metrica(titulo: "Duração", valor: s.duracaoTexto)
                    }
                    GraficoEstrutura(sessao: s, altura: 64)

                    if s.aquecimento != nil {
                        linha(.aquecimento, nome: "Aquecimento").padding(14).cartao(raio: 16)
                    } else {
                        adicionar("Aquecimento") { s.aquecimento = Etapa(papel: .aquecimento, tempoSeg: 900) }
                    }
                    ForEach(s.blocos.indices, id: \.self) { b in bloco(b) }
                    if s.blocos.count < 10 {
                        adicionar("Bloco") {
                            mudarEstrutura {
                                s.blocos.append(Bloco(repeticoes: 6, etapas: [
                                    Etapa(papel: .trabalho, distanciaM: 400).na(.z5),
                                    Etapa(papel: .recuperacao, tempoSeg: 60),
                                ]))
                            }
                        }
                    }
                    if s.desaquecimento != nil {
                        linha(.desaquecimento, nome: "Desaquecimento").padding(14).cartao(raio: 16)
                    } else {
                        adicionar("Desaquecimento") { s.desaquecimento = Etapa(papel: .desaquecimento, distanciaM: 1000).na(.z2) }
                    }

                    TextField("Observação (opcional)", text: Binding(get: { s.observacao ?? "" }, set: { s.observacao = $0.isEmpty ? nil : String($0.prefix(500)) }), axis: .vertical)
                        .lineLimit(1...4).padding(14).cartao(raio: 16)
                }
                .padding(16)
            }
            VStack(spacing: 8) {
                if let erro { Text(erro).font(.footnote).foregroundStyle(Tema.vermelho).multilineTextAlignment(.center) }
                Button { Task { await salvar() } } label: {
                    HStack { if salvando { ProgressView() }; Text(salvando ? "Salvando…" : (novo ? "Salvar treino" : "Salvar mudanças")) }
                }
                .buttonStyle(BotaoPrincipal())
                .disabled(salvando || s.titulo.trimmingCharacters(in: .whitespaces).isEmpty || (!novo && s == base))
            }
            .padding(16)
            .overlay(alignment: .top) { Divider() }
        }
        .background(Tema.fundo)
        .sheet(item: $editando) { l in
            EditarEtapaView(nome: nome(l), noBloco: l.ehDeBloco, inicial: etapa(l)) { gravar($0, em: l) }
        }
        .navigationTitle(s.dataComoDate.formatted(.dateTime.weekday(.wide).day().month().locale(ptBR)).capitalized)
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: blocos

    @ViewBuilder
    private func bloco(_ b: Int) -> some View {
        // durante a animação de remoção o índice pode já não existir
        if s.blocos.indices.contains(b) {
            let dados = s.blocos[b]
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Stepper(value: Binding(
                        get: { s.blocos.indices.contains(b) ? s.blocos[b].repeticoes : 1 },
                        set: { if s.blocos.indices.contains(b) { s.blocos[b].repeticoes = $0; renomear() } }
                    ), in: 1...50) {
                        Text(dados.repeticoes > 1 ? "Repetir \(dados.repeticoes)×" : "Uma vez")
                            .font(.headline).foregroundStyle(dados.repeticoes > 1 ? Tema.laranja : Tema.textoSuave)
                    }
                    Menu {
                        if s.blocos.count < 10 {
                            Button { mudarEstrutura { s.blocos.insert(dados, at: b + 1) } } label: { Label("Duplicar bloco", systemImage: "plus.square.on.square") }
                        }
                        if b > 0 { Button { mudarEstrutura { s.blocos.swapAt(b, b - 1) } } label: { Label("Subir", systemImage: "arrow.up") } }
                        if b < s.blocos.count - 1 { Button { mudarEstrutura { s.blocos.swapAt(b, b + 1) } } label: { Label("Descer", systemImage: "arrow.down") } }
                        if s.blocos.count > 1 {
                            Button(role: .destructive) { mudarEstrutura { _ = s.blocos.remove(at: b) } } label: { Label("Remover bloco", systemImage: "trash") }
                        }
                    } label: {
                        iconeMenu
                    }
                    .accessibilityLabel("Opções do bloco \(b + 1)")
                }
                ForEach(dados.etapas.indices, id: \.self) { e in
                    Divider()
                    linha(.bloco(b, e), nome: nome(.bloco(b, e)))
                }
                if dados.etapas.count < 12 {
                    Divider()
                    Button {
                        mudarEstrutura {
                            // depois de um esforço costuma vir pausa, e vice-versa
                            let pausa = dados.etapas.last?.papel == .trabalho
                            s.blocos[b].etapas.append(pausa
                                ? Etapa(papel: .recuperacao, tempoSeg: 60)
                                : Etapa(papel: .trabalho, distanciaM: 400).na(.z5))
                        }
                    } label: {
                        Label("Etapa", systemImage: "plus").font(.footnote.weight(.semibold)).foregroundStyle(Tema.textoSuave)
                    }
                    .accessibilityLabel("Adicionar etapa ao bloco \(b + 1)")
                }
            }
            .padding(14)
            .cartao(raio: 16)
        }
    }

    private var iconeMenu: some View {
        Image(systemName: "ellipsis").font(.body.weight(.semibold)).foregroundStyle(Tema.textoSuave)
            .frame(width: 36, height: 36).contentShape(Rectangle())
    }

    private func adicionar(_ nome: String, _ acao: @escaping () -> Void) -> some View {
        Button(action: acao) {
            Label(nome, systemImage: "plus")
                .font(.subheadline.weight(.semibold)).foregroundStyle(Tema.texto)
                .frame(maxWidth: .infinity).padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 16).stroke(Tema.texto.opacity(0.25), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Adicionar \(nome.lowercased())")
    }

    // MARK: etapas

    private func linha(_ l: LocalEtapa, nome: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            EditorEtapa(nome: nome, etapa: Binding(get: { etapa(l) }, set: { gravar($0, em: l) }), abrir: { editando = l })
            Menu {
                Button { editando = l } label: { Label("Editar etapa", systemImage: "slider.horizontal.3") }
                if case .bloco(let b, let e) = l, s.blocos.indices.contains(b) {
                    if e > 0 { Button { mudarEstrutura { s.blocos[b].etapas.swapAt(e, e - 1) } } label: { Label("Subir", systemImage: "arrow.up") } }
                    if e < s.blocos[b].etapas.count - 1 { Button { mudarEstrutura { s.blocos[b].etapas.swapAt(e, e + 1) } } label: { Label("Descer", systemImage: "arrow.down") } }
                }
                if l == .aquecimento, s.blocos.count < 10 {
                    // o treino só tem um aquecimento próprio: o segundo entra como um bloco de uma vez
                    Button {
                        mudarEstrutura { s.blocos.insert(Bloco(repeticoes: 1, etapas: [Etapa(papel: .aquecimento, distanciaM: 1000).na(.z2)]), at: 0) }
                    } label: { Label("Segundo aquecimento", systemImage: "plus") }
                }
                if podeRemover(l) {
                    Button(role: .destructive) { remover(l) } label: { Label("Remover", systemImage: "trash") }
                }
            } label: {
                iconeMenu
            }
            .accessibilityLabel("Opções: \(nome)")
        }
    }

    private func nome(_ l: LocalEtapa) -> String {
        switch etapa(l).papel {
        case .aquecimento: "Aquecimento"
        case .desaquecimento: "Desaquecimento"
        case .recuperacao: "Pausa"
        case .trabalho: "Corrida"
        }
    }

    private func etapa(_ l: LocalEtapa) -> Etapa {
        switch l {
        case .aquecimento: return s.aquecimento ?? Etapa(papel: .aquecimento)
        case .desaquecimento: return s.desaquecimento ?? Etapa(papel: .desaquecimento)
        case .bloco(let b, let e):
            guard s.blocos.indices.contains(b), s.blocos[b].etapas.indices.contains(e) else { return Etapa(papel: .trabalho) }
            return s.blocos[b].etapas[e]
        }
    }

    private func gravar(_ nova: Etapa, em l: LocalEtapa) {
        switch l {
        case .aquecimento: s.aquecimento = nova
        case .desaquecimento: s.desaquecimento = nova
        case .bloco(let b, let e):
            guard s.blocos.indices.contains(b), s.blocos[b].etapas.indices.contains(e) else { return }
            if s.blocos[b].etapas[e].papel != nova.papel { montado = true }
            s.blocos[b].etapas[e] = nova
        }
        renomear()
    }

    private func podeRemover(_ l: LocalEtapa) -> Bool {
        guard case .bloco(let b, _) = l else { return true }
        return s.blocos.indices.contains(b) && s.blocos[b].etapas.count > 1
    }

    private func remover(_ l: LocalEtapa) {
        switch l {
        case .aquecimento: s.aquecimento = nil
        case .desaquecimento: s.desaquecimento = nil
        case .bloco(let b, let e): mudarEstrutura { _ = s.blocos[b].etapas.remove(at: e) }
        }
    }

    private func mudarEstrutura(_ acao: () -> Void) {
        acao()
        montado = true
        renomear()
    }

    private func renomear() {
        guard !tituloManual else { return }
        s.titulo = montado ? s.tituloMontado : s.tituloAtualizado(de: base.titulo)
    }

    private func salvar() async {
        salvando = true
        erro = nil
        do {
            try await Servidor.salvarPlanejado(s, substituir: !novo)
            await store.carregar()
            salvando = false
            concluir()
        } catch {
            salvando = false
            self.erro = error.localizedDescription
        }
    }
}

/// Onde a etapa fica no treino.
private enum LocalEtapa: Identifiable, Hashable {
    case aquecimento, desaquecimento
    case bloco(Int, Int)
    var id: Self { self }
    var ehDeBloco: Bool { if case .bloco = self { true } else { false } }
}

private struct EditorEtapa: View {
    let nome: String
    @Binding var etapa: Etapa
    /// abre a edição completa (digitar a distância, o tempo e o pace)
    var abrir: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if etapa.distanciaM != nil || etapa.tempoSeg != nil {
                Stepper { rotulo } onIncrement: { mudar(1) } onDecrement: { mudar(-1) }
            } else {
                rotulo
            }
            Menu {
                ForEach(Zona.allCases, id: \.self) { z in
                    Button { etapa = etapa.na(z) } label: { Text("Z\(z.rawValue) \(z.nome) · \(z.pace)") }
                }
                Button { etapa = etapa.na(nil) } label: { Text("Ritmo livre") }
                Button(action: abrir) { Label("Digitar o pace…", systemImage: "keyboard") }
            } label: {
                HStack(spacing: 6) {
                    Circle().fill(etapa.zona?.cor ?? Tema.cinzaPausa).frame(width: 10, height: 10)
                    Text(textoRitmo).font(.footnote.weight(.semibold))
                    if let p = etapa.textoPace { Text("\(p) /km").font(.footnote).monospacedDigit().foregroundStyle(Tema.textoSuave) }
                    Image(systemName: "chevron.up.chevron.down").font(.caption2).foregroundStyle(Tema.textoSuave)
                }
                .foregroundStyle(Tema.texto)
                .padding(.vertical, 6)
            }
            .accessibilityLabel("Zona de ritmo")
        }
    }

    private var textoRitmo: String {
        guard let z = etapa.zona else { return etapa.textoPace == nil ? "Ritmo livre" : "Pace" }
        return etapa.paceEhDaZona ? "Z\(z.rawValue) \(z.nome)" : "Z\(z.rawValue)"
    }

    private var rotulo: some View {
        Button(action: abrir) {
            VStack(alignment: .leading, spacing: 1) {
                Text(nome).font(.caption).foregroundStyle(Tema.textoSuave)
                Text(etapa.descricaoMeta).font(.headline).foregroundStyle(Tema.texto).monospacedDigit()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Abre a edição da etapa")
    }

    /// Passo conforme o tamanho: tiros de 100 em 100 m, rodagens de 1 em 1 km; tempos curtos de 5 em 5 s.
    private func mudar(_ sinal: Double) {
        if let d = etapa.distanciaM {
            let passo: Double = sinal > 0 ? (d >= 3000 ? 1000 : (d >= 2000 ? 500 : 100)) : (d > 3000 ? 1000 : (d > 2000 ? 500 : 100))
            etapa.distanciaM = min(60_000, max(100, d + sinal * passo))
        } else if let t = etapa.tempoSeg {
            let passo: Double = sinal > 0 ? (t >= 300 ? 60 : (t >= 60 ? 30 : 5)) : (t > 300 ? 60 : (t > 60 ? 30 : 5))
            etapa.tempoSeg = min(4 * 3600, max(5, t + sinal * passo))
        }
    }
}

// MARK: - Edição completa de uma etapa

private struct EditarEtapaView: View {
    let nome: String
    /// etapas de bloco podem trocar de papel (corrida, pausa, aquecimento extra)
    let noBloco: Bool
    let inicial: Etapa
    var salvar: (Etapa) -> Void

    private enum Medida: Hashable { case metros, km, tempo }
    private enum Ritmo: Hashable { case livre, zona, pace }

    @Environment(\.dismiss) private var dismiss
    @State private var papel: PapelEtapa
    @State private var medida: Medida
    @State private var distancia: String
    @State private var tempo: Int
    @State private var ritmo: Ritmo
    @State private var zona: Zona
    @State private var rapido: Int
    @State private var lento: Int
    @FocusState private var digitando: Bool

    init(nome: String, noBloco: Bool, inicial: Etapa, salvar: @escaping (Etapa) -> Void) {
        self.nome = nome
        self.noBloco = noBloco
        self.inicial = inicial
        self.salvar = salvar
        let d = inicial.distanciaM
        let emKm = (d ?? 0) >= 1000
        _papel = State(initialValue: inicial.papel)
        _medida = State(initialValue: d == nil ? .tempo : (emKm ? .km : .metros))
        _distancia = State(initialValue: d.map { v in
            (emKm ? v / 1000 : v).formatted(.number.precision(.fractionLength(0...3)).grouping(.never).locale(ptBR))
        } ?? "400")
        _tempo = State(initialValue: Int(inicial.tempoSeg ?? 60))
        _ritmo = State(initialValue: inicial.textoPace == nil ? .livre : (inicial.paceEhDaZona ? .zona : .pace))
        let z = inicial.zona ?? .z2
        _zona = State(initialValue: z)
        let l = TabelaZonas.limites[z.rawValue - 1]
        _rapido = State(initialValue: Int(inicial.paceRapidoSeg ?? l.rapido))
        _lento = State(initialValue: Int(inicial.paceLentoSeg ?? l.lento))
    }

    /// A etapa como está na tela; nil enquanto a distância ou o tempo não valem.
    private var resultado: Etapa? {
        var e = inicial
        e.papel = papel
        e.distanciaM = nil
        e.tempoSeg = nil
        switch medida {
        case .tempo:
            guard tempo >= 5 else { return nil }
            e.tempoSeg = Double(tempo)
        case .metros, .km:
            guard let v = Double(distancia.replacingOccurrences(of: ",", with: ".")) else { return nil }
            let m = medida == .km ? v * 1000 : v
            guard (20...60_000).contains(m) else { return nil }
            e.distanciaM = m.rounded()
        }
        switch ritmo {
        case .livre: e = e.na(nil)
        case .zona: e = e.na(zona)
        case .pace: e.usarPace(Double(rapido), Double(lento))
        }
        return e
    }

    var body: some View {
        NavigationStack {
            Form {
                if noBloco {
                    Picker("Etapa", selection: $papel) {
                        Text("Corrida").tag(PapelEtapa.trabalho)
                        Text("Pausa").tag(PapelEtapa.recuperacao)
                        Text("Aquecimento").tag(PapelEtapa.aquecimento)
                    }
                }
                Section("Meta") {
                    Picker("Medida", selection: $medida) {
                        Text("Metros").tag(Medida.metros)
                        Text("Km").tag(Medida.km)
                        Text("Tempo").tag(Medida.tempo)
                    }
                    .pickerStyle(.segmented)
                    if medida == .tempo {
                        RodaTempo(titulo: "Tempo", segundos: $tempo, minutos: 0...180, passo: 5)
                    } else {
                        HStack {
                            TextField("Distância", text: $distancia)
                                .keyboardType(medida == .km ? .decimalPad : .numberPad)
                                .font(.title2.weight(.bold)).monospacedDigit()
                                .focused($digitando)
                            Text(medida == .km ? "km" : "m").foregroundStyle(.secondary)
                        }
                    }
                }
                Section {
                    Picker("Ritmo", selection: $ritmo) {
                        Text("Livre").tag(Ritmo.livre)
                        Text("Zona").tag(Ritmo.zona)
                        Text("Pace").tag(Ritmo.pace)
                    }
                    .pickerStyle(.segmented)
                    switch ritmo {
                    case .livre: EmptyView()
                    case .zona:
                        Picker("Zona", selection: $zona) {
                            ForEach(Zona.allCases, id: \.self) { Text("Z\($0.rawValue) \($0.nome) · \($0.pace)").tag($0) }
                        }
                        .pickerStyle(.inline).labelsHidden()
                    case .pace:
                        RodaTempo(titulo: "De", segundos: $lento, minutos: 2...12, passo: 1)
                        RodaTempo(titulo: "Até", segundos: $rapido, minutos: 2...12, passo: 1)
                    }
                } header: {
                    Text("Ritmo")
                } footer: {
                    switch ritmo {
                    case .livre: Text("O relógio não avisa se você está rápido ou devagar.")
                    case .zona: EmptyView()
                    case .pace: Text("Do mais lento ao mais rápido, em min/km.")
                    }
                }
            }
            .navigationTitle(nome)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Pronto") { if let e = resultado { salvar(e); dismiss() } }.disabled(resultado == nil)
                }
                ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("OK") { digitando = false } }
            }
            // 400 m ↔ 0,4 km: trocar a unidade mantém a distância
            .onChange(of: medida) { antes, depois in
                guard let v = Double(distancia.replacingOccurrences(of: ",", with: ".")) else { return }
                let novo: Double
                switch (antes, depois) {
                case (.metros, .km): novo = v / 1000
                case (.km, .metros): novo = v * 1000
                case (.tempo, .km) where v >= 100: novo = v / 1000
                case (.tempo, .metros) where v < 100: novo = v * 1000
                default: return
                }
                distancia = novo.formatted(.number.precision(.fractionLength(0...3)).grouping(.never).locale(ptBR))
            }
        }
        .preferredColorScheme(.light)
    }
}

/// Minutos e segundos em duas rodas.
private struct RodaTempo: View {
    let titulo: String
    @Binding var segundos: Int
    let minutos: ClosedRange<Int>
    let passo: Int

    var body: some View {
        HStack {
            Text(titulo)
            Spacer()
            Picker("\(titulo): minutos", selection: Binding(get: { segundos / 60 }, set: { segundos = $0 * 60 + segundos % 60 })) {
                ForEach(Array(minutos), id: \.self) { Text("\($0) min").tag($0) }
            }
            .frame(width: 105)
            Picker("\(titulo): segundos", selection: Binding(get: { segundos % 60 }, set: { segundos = segundos / 60 * 60 + $0 })) {
                // um valor fora do passo (ex.: 92 s vindo do site) também precisa aparecer
                ForEach(Array(Set(stride(from: 0, to: 60, by: passo)).union([segundos % 60])).sorted(), id: \.self) { Text(String(format: "%02d s", $0)).tag($0) }
            }
            .frame(width: 90)
        }
        .pickerStyle(.wheel)
        .frame(height: 100)
        .monospacedDigit()
    }
}

// MARK: - Mudar de dia

struct MudarDiaView: View {
    let sessao: Sessao
    var store: TreinosStore
    var concluir: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var salvando = false
    @State private var erro: String?

    var body: some View {
        let hoje = Calendar.current.startOfDay(for: Date())
        NavigationStack {
            List {
                Section {
                    ForEach(store.diasDaSemana.filter { $0 >= hoje }, id: \.self) { dia in
                        let chave = Sessao.chave(dia)
                        let corrida = store.sessoes(em: dia).first { !$0.ehMusculacao }
                        let mesmo = chave == sessao.data
                        // treino do plano da prova não troca de lugar
                        let bloqueado = corrida != nil && corrida?.origem != "manual"
                        Button { Task { await mover(chave) } } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(dia.formatted(.dateTime.weekday(.wide).day().month().locale(ptBR)).capitalized).foregroundStyle(Tema.texto)
                                    Text(mesmo ? "Dia atual" : (corrida.map { bloqueado ? "\($0.titulo) (plano da prova)" : "Troca com: \($0.titulo)" } ?? "Livre"))
                                        .font(.caption).foregroundStyle(Tema.textoSuave)
                                }
                                Spacer()
                                if mesmo { Image(systemName: "checkmark").foregroundStyle(Tema.aqua) }
                                else if corrida != nil, !bloqueado { Image(systemName: "arrow.left.arrow.right").foregroundStyle(Tema.laranja) }
                            }
                        }
                        .disabled(mesmo || bloqueado || salvando)
                    }
                } footer: {
                    if let erro { Text(erro).foregroundStyle(Tema.vermelho) } else { Text("Só os dias desta semana, de hoje em diante.") }
                }
            }
            .overlay { if salvando { ProgressView() } }
            .navigationTitle("Mudar de dia")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } } }
        }
        .preferredColorScheme(.light)
    }

    private func mover(_ para: String) async {
        salvando = true
        erro = nil
        do {
            try await Servidor.moverPlanejado(de: sessao.data, para: para)
            await store.carregar()
            salvando = false
            dismiss()
            concluir()
        } catch {
            salvando = false
            self.erro = error.localizedDescription
        }
    }
}
