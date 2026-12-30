import SwiftUI

struct MesView: View {
    @Environment(Loja.self) private var loja
    @State private var corte = Corte.categoria
    @State private var filtro: String?
    @State private var busca = ""
    @State private var aberta: Despesa?
    @State private var confirmarSaida = false

    enum Corte: String, CaseIterable, Identifiable {
        case categoria = "Categoria", conta = "Conta", pessoa = "Quem"
        var id: Self { self }
        func valor(_ d: Despesa) -> String {
            let t = switch self { case .categoria: d.categoria; case .conta: d.conta; case .pessoa: d.pessoa ?? "" }
            return t.isEmpty ? "Não informado" : t
        }
    }

    private var despesas: [Despesa] {
        let t = busca.trimmingCharacters(in: .whitespaces)
        return (loja.mes?.despesas ?? []).filter { d in
            (filtro == nil || corte.valor(d) == filtro)
                && (t.isEmpty || [d.nome, d.categoria, d.conta, d.pessoa ?? "", d.obs].contains {
                    $0.range(of: t, options: [.caseInsensitive, .diacriticInsensitive]) != nil
                })
        }
    }

    var body: some View {
        List {
            if let mes = loja.mes {
                Section { resumo(mes) }
                if !mes.despesas.isEmpty { Section { partes(mes) } }
                lista
            } else if loja.carregando {
                HStack { Spacer(); ProgressView(); Spacer() }.listRowBackground(Color.clear)
            }
            if let e = loja.erro {
                Section {
                    Text(e).foregroundStyle(.red)
                    Button("Tentar de novo") { Task { await loja.carregar() } }
                }
            }
        }
        .navigationTitle(loja.mesAno.titulo)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $busca, prompt: "Procurar no mês")
        .refreshable { await loja.carregar() }
        .toolbar {
            ToolbarItemGroup(placement: .topBarLeading) {
                Button { mudar(-1) } label: { Image(systemName: "chevron.left") }.accessibilityLabel("Mês anterior")
                Button { mudar(1) } label: { Image(systemName: "chevron.right") }.accessibilityLabel("Próximo mês")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if loja.mesAno != .atual { Button("Ir para o mês atual", systemImage: "calendar") { filtro = nil; Task { await loja.irPara(.atual) } } }
                    Button("Sair da conta", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) { confirmarSaida = true }
                } label: { Image(systemName: "ellipsis.circle") }
                .accessibilityLabel("Mais opções")
            }
        }
        .confirmationDialog("Sair da conta neste iPhone?", isPresented: $confirmarSaida, titleVisibility: .visible) {
            Button("Sair", role: .destructive) { loja.sair() }
        }
        .sheet(item: $aberta) { d in NavigationStack { LancarView(editando: d) } }
        .onChange(of: corte) { filtro = nil }
    }

    private func mudar(_ n: Int) {
        filtro = nil
        Task { await loja.irPara(loja.mesAno.somando(n)) }
    }

    private func resumo(_ mes: MesFinancas) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Total do mês").font(.subheadline).foregroundStyle(Color.secondary)
                Text(Dinheiro.texto(mes.total)).font(.system(size: 36, weight: .bold, design: .rounded)).monospacedDigit()
                    .minimumScaleFactor(0.6).lineLimit(1)
                Text("\(mes.despesas.count) despesa\(mes.despesas.count == 1 ? "" : "s")").font(.footnote).foregroundStyle(Color.secondary)
            }
            Divider()
            HStack(alignment: .top) {
                numero("\(loja.mesAno.somando(-1).nome.capitalized) inteiro", mes.totalMesAnterior)
                Spacer()
                numero("Saldo Brassaco em aberto", mes.saldoBrassaco)
            }
        }
        .padding(.vertical, 6)
    }

    private func numero(_ titulo: String, _ v: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(titulo).font(.caption).foregroundStyle(Color.secondary)
            Text(Dinheiro.texto(v)).font(.subheadline.weight(.semibold)).monospacedDigit()
        }
    }

    @ViewBuilder
    private func partes(_ mes: MesFinancas) -> some View {
        Picker("Dividir por", selection: $corte) { ForEach(Corte.allCases) { Text($0.rawValue).tag($0) } }
            .pickerStyle(.segmented).listRowSeparator(.hidden)
        let grupos = Dictionary(grouping: mes.despesas, by: corte.valor)
            .map { (nome: $0.key, total: $0.value.reduce(0) { $0 + $1.valor }) }
            .sorted { ($0.total, $1.nome) > ($1.total, $0.nome) }
        let maior = max(grupos.first?.total ?? 1, 0.01)
        ForEach(grupos, id: \.nome) { g in
            Button { filtro = filtro == g.nome ? nil : g.nome } label: {
                VStack(spacing: 6) {
                    HStack {
                        Text(g.nome).fontWeight(filtro == g.nome ? .semibold : .regular)
                        if filtro == g.nome { Image(systemName: "checkmark").font(.caption.bold()) }
                        Spacer()
                        Text(Dinheiro.texto(g.total)).monospacedDigit()
                        Text(mes.total > 0 ? "\(Int((g.total / mes.total * 100).rounded()))%" : "").foregroundStyle(Color.secondary)
                            .monospacedDigit().frame(width: 42, alignment: .trailing)
                    }
                    .font(.subheadline).foregroundStyle(Color.primary)
                    GeometryReader { geo in
                        Capsule().fill(Color.accentColor.opacity(filtro == nil || filtro == g.nome ? 1 : 0.3))
                            .frame(width: max(geo.size.width * g.total / maior, 4))
                    }
                    .frame(height: 6)
                }
            }
            .listRowSeparator(.hidden)
            .accessibilityLabel("\(g.nome), \(Dinheiro.texto(g.total))")
            .accessibilityHint(filtro == g.nome ? "Mostra todas as despesas" : "Mostra só estas despesas")
        }
    }

    @ViewBuilder
    private var lista: some View {
        let itens = despesas
        if filtro != nil || !busca.isEmpty {
            Section {
                HStack {
                    Text(filtro ?? "Resultado da busca").fontWeight(.semibold)
                    Spacer()
                    Text(Dinheiro.texto(itens.reduce(0) { $0 + $1.valor })).monospacedDigit()
                }
                if filtro != nil { Button("Mostrar todas") { filtro = nil } }
            }
        }
        if itens.isEmpty { Text("Nenhuma despesa.").foregroundStyle(Color.secondary) }
        ForEach(Dictionary(grouping: itens, by: \.data).sorted { $0.key > $1.key }, id: \.key) { dia, ds in
            Section(Dia.titulo(dia)) {
                ForEach(ds) { d in Button { aberta = d } label: { linha(d) } }
            }
        }
    }

    private func linha(_ d: Despesa) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(d.nome).foregroundStyle(Color.primary).lineLimit(1)
                Text([d.categoria, d.conta, d.pessoa ?? "", d.brassaco ? "Brassaco" : ""].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(Color.secondary).lineLimit(1)
            }
            Spacer()
            if !d.comprovante.isEmpty { Image(systemName: "paperclip").font(.caption).foregroundStyle(Color.secondary).accessibilityLabel("Com comprovante") }
            Text(Dinheiro.texto(d.valor)).foregroundStyle(Color.primary).monospacedDigit()
        }
    }
}
