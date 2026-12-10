import SwiftUI
import WatchKit

/// Durante a corrida: controles à esquerda, tela principal no meio, lista de etapas à direita.
struct TelaCorrida: View {
    private let g = Gravador.shared
    @State private var pagina = 1

    var body: some View {
        NavigationStack {
            TabView(selection: $pagina) {
                Controles(voltar: { withAnimation { pagina = 1 } }).tag(0)
                Principal().tag(1)
                Metricas().tag(2)
                if !g.passos.isEmpty { ListaPassos().tag(3) }
            }
            .tabViewStyle(.page)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        Text(Fmt.tempo(g.decorrido(em: ctx.date)))
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(g.estado == .pausado ? .orange : .yellow)
                            .fixedSize()
                    }
                }
            }
            .overlay {
                if g.estado == .terminando || g.estado == .preparando {
                    ProgressView().controlSize(.large).frame(maxWidth: .infinity, maxHeight: .infinity).background(.black.opacity(0.6))
                }
            }
        }
    }
}

// MARK: - tela principal

private struct Principal: View {
    private let g = Gravador.shared
    @Environment(\.isLuminanceReduced) private var aod

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            if g.passos.isEmpty {
                livre
            } else if g.planoCompleto {
                completo
            } else if let p = g.passoAtual {
                if let t = g.transicao, t.ate > ctx.date, g.estado == .correndo {
                    TelaTransicao(t: t)
                } else {
                    guiada(p, agora: ctx.date)
                }
            }
        }
        .padding(.horizontal, 2)
    }

    // corrida com treino: etapa, quanto falta, faixa, pace da etapa, progresso
    private func guiada(_ p: Passo, agora: Date) -> some View {
        let f = g.falta(em: agora)
        return PainelGuiado(d: DadosPainel(
            passo: p, pausado: g.estado == .pausado, faltaMetros: f.metros, faltaSegundos: f.segundos,
            paceAtual: g.paceAtual, situacao: g.situacao, paceEtapa: g.paceDoPasso(em: agora),
            passos: g.passos, indice: g.indice, progresso: g.progressoDoPasso(em: agora),
            distancia: g.distancia, fc: g.fc, proximo: g.passoSeguinte, gpsOk: g.temSinalGPS), aod: aod,
            continuar: { g.proximoPasso() })
    }


    // volta em andamento e a última fechada
    private var voltaAtual: some View {
        HStack(spacing: 6) {
            Text("VOLTA \(g.voltas.count + 1)").foregroundStyle(.yellow)
            Text("\(Fmt.km(g.distanciaNaVolta)) km")
            if let u = g.voltas.last, let p = u.pace {
                Spacer(minLength: 0)
                Text("ant. \(Fmt.pace(p))").foregroundStyle(.secondary)
            }
        }
        .font(.system(size: 17, weight: .bold, design: .rounded))
        .minimumScaleFactor(0.7)
    }

    // todos os passos cumpridos
    private var completo: some View {
        VStack(spacing: 6) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 34)).foregroundStyle(.green)
            Text("Treino completo!").font(.headline)
            if let u = g.voltas.last?.pace {
                Text("Última etapa \(Fmt.pace(u)) /km").font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            Text("\(Fmt.km(g.distancia)) km").font(.system(size: 30, weight: .bold, design: .rounded)).monospacedDigit()
            Text("Deslize para a esquerda para terminar.").font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // corrida livre: pace atual grande, distância e FC
    private var livre: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(g.estado == .pausado ? "PAUSADO" : "CORRIDA LIVRE")
                .font(.system(size: 16, weight: .heavy))
                .foregroundStyle(g.estado == .pausado ? .orange : .green)
            grande(Fmt.pace(g.paceAtual), unidade: "/km", tamanho: 54, rotulo: "PACE\nATUAL")
            voltaAtual
            Spacer(minLength: 2)
            grande(Fmt.km(g.distancia), unidade: "km", tamanho: 44, rotulo: "TOTAL")
                .frame(maxWidth: .infinity)
        }
        .monospacedDigit()
        .lineLimit(1)
    }

    private func grande(_ valor: String, unidade: String, tamanho: CGFloat, rotulo: String) -> some View {
        HStack(alignment: .lastTextBaseline, spacing: 2) {
            Text(valor).font(.system(size: tamanho, weight: .bold, design: .rounded)).minimumScaleFactor(0.6)
            Text(unidade).font(.system(size: tamanho * 0.42, weight: .bold, design: .rounded))
            Text(rotulo).font(.system(size: 12, weight: .heavy)).foregroundStyle(.secondary).lineLimit(2).fixedSize().padding(.leading, 4)
        }
    }
}

// MARK: - métricas (FC, pace atual, pace médio, distância)

private struct Metricas: View {
    private let g = Gravador.shared

    private func linha(_ valor: String, _ unidade: String, _ nome: String, cor: Color = .white) -> some View {
        HStack(alignment: .lastTextBaseline, spacing: 3) {
            Text(valor).font(.system(size: 30, weight: .bold, design: .rounded)).foregroundStyle(cor)
            Text(unidade).font(.system(size: 12, weight: .semibold))
            Spacer(minLength: 0)
            Text(nome).font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    private func metrica(_ valor: String?, _ unidade: String) -> some View {
        HStack(alignment: .lastTextBaseline, spacing: 1) {
            Text(valor ?? "--").font(.system(size: 14, weight: .semibold, design: .rounded))
            Text(unidade).font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
        }
        .monospacedDigit()
        .lineLimit(1)
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .lastTextBaseline, spacing: 3) {
                    Text(g.fc.map { "\(Int($0))" } ?? "--").font(.system(size: 30, weight: .bold, design: .rounded))
                    Text("bpm").font(.system(size: 12, weight: .semibold))
                    Image(systemName: "heart.fill").foregroundStyle(.red)
                }
                .monospacedDigit()
                linha(Fmt.pace(g.paceAtual), "/km", "PACE\nATUAL", cor: g.situacao == .semFaixa ? .white : g.situacao.cor)
                linha(Fmt.pace(g.paceMedio(em: ctx.date)), "/km", "PACE\nMÉDIO")
                linha(Fmt.km(g.distancia), "km", "TOTAL", cor: .green)
                // métricas de corrida do relógio, numa linha só
                HStack(spacing: 8) {
                    metrica(g.potencia.map { "\(Int($0))" }, "W")
                    metrica(g.cadencia.map { "\(Int($0))" }, "spm")
                    metrica(g.contatoSolo.map { "\(Int($0))" }, "ms")
                    metrica("\(Int(g.subida.rounded()))", "m↑")
                }
                .padding(.top, 2)
            }
            .padding(.horizontal, 2)
        }
    }
}

// MARK: - controles

private struct Controles: View {
    private let g = Gravador.shared
    var voltar: () -> Void
    @State private var confirmar = false

    var body: some View {
        // Como no Exercício da Apple: grade 2×2, botão com fundo da cor e o nome embaixo.
        Grid(horizontalSpacing: 8, verticalSpacing: 10) {
            GridRow {
                botao("Bloquear", icone: "drop.fill", cor: .cyan) {
                    WKInterfaceDevice.current().enableWaterLock()
                }
                if !g.passos.isEmpty && !g.planoCompleto {
                    botao("Próxima", icone: "forward.end.fill", cor: .green) {
                        g.proximoPasso()
                        voltar()
                    }
                } else {
                    botao("Volta", icone: "flag.fill", cor: .green) {
                        g.marcarVolta()
                        voltar()
                    }
                }
            }
            GridRow {
                botao("Terminar", icone: "xmark", cor: .red) { confirmar = true }
                botao(g.estado == .pausado ? "Retomar" : "Pausar",
                      icone: g.estado == .pausado ? "arrow.clockwise" : "pause.fill", cor: .yellow) {
                    if g.estado == .pausado { g.retomar() } else { g.pausar() }
                    voltar()
                }
            }
        }
        .padding(.horizontal, 4)
        .confirmationDialog("Terminar a corrida?", isPresented: $confirmar, titleVisibility: .visible) {
            Button("Salvar") { Task { await g.terminar(salvar: true) } }
            Button("Descartar", role: .destructive) { Task { await g.terminar(salvar: false) } }
            Button("Continuar correndo", role: .cancel) {}
        }
    }

    private func botao(_ titulo: String, icone: String, cor: Color, acao: @escaping () -> Void) -> some View {
        Button(action: acao) {
            VStack(spacing: 5) {
                Image(systemName: icone)
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(cor)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(cor.opacity(0.22)))
                Text(titulo)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - lista de etapas

private struct ListaPassos: View {
    private let g = Gravador.shared

    var body: some View {
        ScrollViewReader { leitor in
            List(g.passos) { p in
                let estado: LinhaPasso.EstadoLinha = (p.id < g.indice || g.planoCompleto) ? .feito : (p.id == g.indice ? .atual : .futuro)
                LinhaPasso(p: p, estado: estado).id(p.id)
            }
            .onAppear { leitor.scrollTo(g.indice, anchor: .center) }
            .onChange(of: g.indice) { _, i in withAnimation { leitor.scrollTo(i, anchor: .center) } }
        }
    }
}

// MARK: - resumo

struct TelaResumo: View {
    let resumo: Resumo
    var fechar: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Label(resumo.salvo ? "Salvo no app Saúde" : "Não salvo",
                      systemImage: resumo.salvo ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(resumo.salvo ? .green : .orange)
                Text(resumo.titulo).font(.headline)
                item("Distância", "\(Fmt.km(resumo.distancia)) km")
                item("Tempo", Fmt.tempo(resumo.duracao))
                item("Pace médio", "\(Fmt.pace(resumo.paceMedio)) /km")
                if let fc = resumo.fcMedia { item("FC média", "\(Int(fc)) bpm") }
                if let s = resumo.subidaM { item("Subida", "\(Int(s.rounded())) m") }
                if resumo.voltas.count > 1 {
                    Text("SEGMENTOS").font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary).padding(.top, 4)
                    ForEach(resumo.voltas) { LinhaVolta(v: $0) }
                }
                Button("OK", action: fechar).padding(.top, 6)
            }
        }
    }

    private func item(_ nome: String, _ valor: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(nome.uppercased()).font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary)
            Text(valor).font(.system(size: 22, weight: .bold, design: .rounded)).monospacedDigit()
        }
    }
}

/// Segmento no resumo: número (ou etapa), tempo, pace e distância.
struct LinhaVolta: View {
    let v: Volta

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let r = v.rotulo { Text(r).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary) }
            HStack(spacing: 6) {
                if v.rotulo == nil { Text("\(v.id)").foregroundStyle(.secondary).frame(width: 16, alignment: .leading) }
                Text(Fmt.tempo(v.duracao)).foregroundStyle(.yellow)
                Spacer(minLength: 0)
                Text(Fmt.pace(v.pace)).foregroundStyle(.cyan)
                Text(Fmt.km(v.distancia, casas: 2)).frame(minWidth: 34, alignment: .trailing)
            }
            .font(.system(size: 14, weight: .semibold, design: .rounded))
            .monospacedDigit()
        }
        .padding(.vertical, 2)
    }
}
