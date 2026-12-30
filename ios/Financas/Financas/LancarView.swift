import SwiftUI

/// Formulário de despesa: na aba Lançar cria; aberto pela lista, edita.
struct LancarView: View {
    var editando: Despesa?

    @Environment(Loja.self) private var loja
    @Environment(\.dismiss) private var fechar
    @AppStorage("ultimaConta") private var ultimaConta = ""

    @State private var id = novoId()
    @State private var centavos = 0
    @State private var nome = ""
    @State private var categoria = ""
    @State private var conta = ""
    @State private var pessoa = "Marcio"
    @State private var data = Date.now
    @State private var brassaco = false
    @State private var obs = ""
    @State private var foto: Data?
    @State private var comprovante = ""

    @State private var preparado = false
    @State private var gravando = false
    @State private var erro: String?
    @State private var aviso: String?
    @State private var confirmarExcluir = false
    @FocusState private var foco: Campo?
    private enum Campo { case valor, nome, obs }

    private var falta: String? {
        if centavos == 0 { return "Informe o valor." }
        if nome.trimmingCharacters(in: .whitespaces).isEmpty { return "Informe o nome." }
        if categoria.isEmpty { return "Escolha a categoria." }
        if conta.isEmpty { return "Escolha a conta." }
        return nil
    }

    private var sugestoes: [Sugestao] {
        let t = nome.trimmingCharacters(in: .whitespaces)
        guard foco == .nome, t.count >= 2 else { return [] }
        return Array(loja.opcoes.sugestoes.filter {
            $0.nome != nome && $0.nome.range(of: t, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }.prefix(3))
    }

    var body: some View {
        Form {
            Section {
                // o campo de verdade fica invisível e sem toque: assim o cursor está sempre no fim e o número entra pela direita
                ZStack {
                    TextField("Valor", text: Binding(
                        get: { centavos == 0 ? "" : String(centavos) },
                        set: { centavos = Dinheiro.centavos(de: $0) }
                    ), prompt: Text(verbatim: ""))
                    .keyboardType(.numberPad)
                    .foregroundStyle(.clear).tint(.clear)
                    .focused($foco, equals: .valor)
                    .allowsHitTesting(false)
                    .accessibilityLabel("Valor")
                    .accessibilityValue(Dinheiro.texto(centavos: centavos))
                    Text(Dinheiro.texto(centavos: centavos))
                        .font(.system(size: 40, weight: .bold, design: .rounded)).monospacedDigit()
                        .minimumScaleFactor(0.6).lineLimit(1)
                        .foregroundStyle(centavos == 0 ? .secondary : .primary)
                        .accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .onTapGesture { foco = .valor }
            } footer: {
                if let erro { Text(erro).font(.subheadline).foregroundStyle(.red) }
            }
            Section {
                TextField("Nome (ex.: Padaria)", text: $nome).focused($foco, equals: .nome).submitLabel(.done)
                ForEach(sugestoes, id: \.self) { s in
                    Button {
                        nome = s.nome
                        if loja.opcoes.categorias.contains(s.categoria) { categoria = s.categoria }
                        foco = nil
                    } label: {
                        HStack {
                            Text(s.nome).foregroundStyle(Color.primary)
                            Spacer()
                            Text(s.categoria).foregroundStyle(Color.secondary)
                        }
                        .font(.subheadline)
                    }
                }
                seletor("Categoria", $categoria, loja.opcoes.categorias)
                seletor("Conta", $conta, loja.opcoes.contas)
                seletor("Quem", $pessoa, loja.opcoes.pessoas, vazio: editando?.pessoa == nil && editando != nil ? "Não informado" : nil)
                DatePicker("Data", selection: $data, displayedComponents: .date)
                Toggle("Brassaco", isOn: $brassaco)
                TextField("Observação", text: $obs, axis: .vertical).focused($foco, equals: .obs)
            }
            CampoComprovante(foto: $foto, url: $comprovante)
            if editando != nil {
                Section { Button("Apagar despesa", role: .destructive) { confirmarExcluir = true } }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .disabled(gravando)
        .navigationTitle(editando == nil ? "Nova despesa" : "Editar despesa")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if editando != nil {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { fechar() }.disabled(gravando) }
            }
            ToolbarItem(placement: .confirmationAction) {
                if gravando { ProgressView() } else { Button("Salvar", action: salvar).fontWeight(.semibold) }
            }
            ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("OK") { foco = nil } }
        }
        .overlay(alignment: .top) {
            if let aviso {
                Label(aviso, systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold)).padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.regularMaterial, in: Capsule()).padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .sensoryFeedback(.success, trigger: aviso) { _, novo in novo != nil }
        .confirmationDialog("Apagar esta despesa?", isPresented: $confirmarExcluir, titleVisibility: .visible) {
            Button("Apagar", role: .destructive, action: excluir)
        } message: { Text("Não dá para desfazer.") }
        .onAppear(perform: preparar)
        .onChange(of: [String(centavos), nome, categoria, conta]) { erro = nil }
        .interactiveDismissDisabled(gravando)
    }

    private func seletor(_ titulo: String, _ valor: Binding<String>, _ lista: [String], vazio: String? = nil) -> some View {
        Picker(titulo, selection: valor) {
            if let vazio { Text(vazio).tag("") } else if valor.wrappedValue.isEmpty { Text("Escolher").tag("") }
            ForEach(lista, id: \.self) { Text($0).tag($0) }
            // contas e categorias antigas, que saíram da lista
            if !valor.wrappedValue.isEmpty, !lista.contains(valor.wrappedValue) { Text(valor.wrappedValue).tag(valor.wrappedValue) }
        }
    }

    private func preparar() {
        guard !preparado else { return }
        preparado = true
        guard let d = editando else {
            conta = ultimaConta
            return
        }
        id = d.id
        centavos = Int((d.valor * 100).rounded())
        nome = d.nome
        categoria = d.categoria
        conta = d.conta
        pessoa = d.pessoa ?? ""
        data = Dia.data(d.data)
        brassaco = d.brassaco
        obs = d.obs
        comprovante = d.comprovante
    }

    private func salvar() {
        foco = nil
        if let falta { erro = falta; return }
        erro = nil
        gravando = true
        Task {
            defer { gravando = false }
            do {
                if let f = foto {
                    comprovante = try await loja.enviarComprovante(f)
                    foto = nil // se a despesa falhar, a foto já está guardada
                }
                let d = Despesa(id: id, nome: nome, categoria: categoria, valor: Double(centavos) / 100, data: Dia.chave(data),
                                brassaco: brassaco, comprovante: comprovante, conta: conta, pessoa: pessoa.isEmpty ? nil : pessoa, obs: obs)
                try await loja.gravar(d, nova: editando == nil)
                if editando != nil { fechar(); return }
                ultimaConta = conta
                limpar()
                await avisar("\(d.nome): \(Dinheiro.texto(d.valor))")
            } catch { erro = error.localizedDescription }
        }
    }

    private func limpar() {
        id = novoId()
        centavos = 0
        nome = ""; categoria = ""; obs = ""; comprovante = ""
        pessoa = "Marcio"
        brassaco = false
        foto = nil
        data = .now
    }

    private func avisar(_ texto: String) async {
        withAnimation { aviso = texto }
        Task {
            try? await Task.sleep(for: .seconds(2.5))
            withAnimation { aviso = nil }
        }
    }

    private func excluir() {
        guard let d = editando else { return }
        gravando = true
        Task {
            defer { gravando = false }
            do { try await loja.excluir(d); fechar() } catch { erro = error.localizedDescription }
        }
    }
}
