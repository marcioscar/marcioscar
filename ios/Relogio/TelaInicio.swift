import SwiftUI

/// Lista de treinos (hoje primeiro) e a corrida livre.
struct TelaInicio: View {
    private let treinos = TreinosRelogio.shared

    var body: some View {
        NavigationStack {
            List {
                // erro no topo e em destaque (antes ficava escondido no fim da lista)
                if let erro = Gravador.shared.erro {
                    Section {
                        Label(erro, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                        Button("OK") { Gravador.shared.erro = nil }
                    }
                }
                if !treinos.hoje.isEmpty {
                    Section("Hoje") {
                        ForEach(treinos.hoje) { s in
                            NavigationLink(value: s) { LinhaTreino(s: s, destaque: true) }
                        }
                    }
                }
                if !treinos.proximas.isEmpty {
                    Section("Próximos dias") {
                        ForEach(treinos.proximas) { s in
                            NavigationLink(value: s) { LinhaTreino(s: s, destaque: false) }
                        }
                    }
                }
                Section {
                    Button {
                        Task { await Gravador.shared.comecar(nil) }
                    } label: {
                        Label("Corrida livre", systemImage: "figure.run")
                    }
                }
                if treinos.sessoes.isEmpty {
                    Text("Abra o app Treino Watch no iPhone para trazer os treinos da semana.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .listRowBackground(Color.clear)
                }
                Section {
                    Button {
                        treinos.atualizar()
                    } label: {
                        HStack {
                            Label("Atualizar", systemImage: "arrow.clockwise")
                            if treinos.buscando { Spacer(); ProgressView().frame(width: 20) }
                        }
                    }
                } footer: {
                    if let d = treinos.atualizadoEm {
                        Text("Recebido \(d.formatted(.relative(presentation: .named, unitsStyle: .abbreviated)))")
                    }
                }
            }
            .navigationTitle("Treino")
            .navigationDestination(for: Sessao.self) { PreviaTreino(s: $0) }
        }
    }
}

private struct LinhaTreino: View {
    let s: Sessao
    let destaque: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if !destaque {
                Text(s.dataComoDate.formatted(.dateTime.weekday(.wide).locale(Locale(identifier: "pt_BR"))).capitalized)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Text(s.titulo).font(.headline).lineLimit(2)
            HStack(spacing: 4) {
                Image(systemName: s.tipo.icone)
                Text("\(Fmt.km(s.distanciaPrevistaKm * 1000, casas: 1)) km")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}

/// Os passos do treino e o botão de começar.
struct PreviaTreino: View {
    let s: Sessao

    var body: some View {
        List {
            Section {
                Button {
                    Task { await Gravador.shared.comecar(s) }
                } label: {
                    Label("Começar", systemImage: "play.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .listRowBackground(RoundedRectangle(cornerRadius: 12).fill(Color.green.opacity(0.35)))
            }
            if let o = s.observacao, !o.isEmpty {
                Text(o).font(.footnote).foregroundStyle(.secondary)
            }
            Section("\(s.passos.count) etapas") {
                ForEach(s.passos) { p in LinhaPasso(p: p, estado: .futuro) }
            }
        }
        .navigationTitle(s.titulo)
    }
}

/// Uma linha de passo: cor do tipo, nome, meta e faixa de pace.
struct LinhaPasso: View {
    enum EstadoLinha { case feito, atual, futuro }
    let p: Passo
    let estado: EstadoLinha

    var body: some View {
        HStack(spacing: 8) {
            Capsule().fill(p.cor).frame(width: 4)
            VStack(alignment: .leading, spacing: 1) {
                Text(p.rotulo).font(.system(.footnote, weight: .semibold))
                HStack(spacing: 6) {
                    Text(p.meta)
                    if let f = p.faixa { Text("\(Fmt.pace(f.lento))–\(Fmt.pace(f.rapido))").foregroundStyle(p.cor) }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if estado == .feito { Image(systemName: "checkmark").foregroundStyle(.green) }
            if estado == .atual { Image(systemName: "figure.run").foregroundStyle(.yellow) }
        }
        .opacity(estado == .feito ? 0.55 : 1)
    }
}
