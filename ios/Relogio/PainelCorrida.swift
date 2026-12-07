import SwiftUI

// Desenho da tela principal da corrida guiada. Só SwiftUI e os dados prontos, sem HealthKit:
// dá para pré-visualizar fora do relógio.

/// Situação do pace atual em relação à faixa do passo.
enum Situacao {
    case semFaixa, noRitmo, lento, rapido

    var texto: String {
        switch self {
        case .semFaixa: ""
        case .noRitmo: "NO RITMO"
        case .lento: "ACELERE"
        case .rapido: "SEGURE"
        }
    }

    var cor: Color {
        switch self {
        case .semFaixa: .gray
        case .noRitmo: Color(red: 0.30, green: 0.85, blue: 0.45)
        case .lento: Color(red: 1.00, green: 0.62, blue: 0.20)
        case .rapido: Color(red: 0.35, green: 0.70, blue: 1.00)
        }
    }
}

struct DadosPainel {
    var passo: Passo
    var pausado: Bool
    var faltaMetros: Double?
    var faltaSegundos: Double?
    var paceAtual: Double?
    var situacao: Situacao
    var paceEtapa: Double?
    var passos: [Passo]
    var indice: Int
    var progresso: Double
    var distancia: Double
    var fc: Double?
}

/// Etapa e meta, quanto falta, faixa de pace com o marcador, pace da etapa, barra de etapas, total e FC.
struct PainelGuiado: View {
    let d: DadosPainel
    var aod = false

    var body: some View {
        let p = d.passo
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(d.pausado ? "PAUSADO" : p.rotulo.uppercased())
                    .font(.system(size: 13, weight: .heavy))
                    .foregroundStyle(d.pausado ? .orange : p.cor)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Text(p.meta).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
            }

            falta

            if let f = p.faixa {
                FaixaPace(rapido: f.rapido, lento: f.lento, pace: d.paceAtual, situacao: d.situacao, aod: aod)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("PACE ATUAL").font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary)
                    Text(Fmt.pace(d.paceAtual)).font(.system(size: 18, weight: .bold, design: .rounded)).monospacedDigit()
                }
                .frame(height: 40, alignment: .center)
            }

            HStack(alignment: .lastTextBaseline, spacing: 3) {
                Text(Fmt.pace(d.paceEtapa))
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                VStack(alignment: .leading, spacing: 0) {
                    Text("/km").font(.system(size: 12, weight: .semibold))
                    Text("PACE DA\nETAPA").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
                        .fixedSize()
                }
            }

            BarraPassos(passos: d.passos, indice: d.indice, progresso: d.progresso)

            HStack {
                Text("\(Fmt.km(d.distancia)) km").font(.system(size: 14, weight: .semibold, design: .rounded))
                Text("TOTAL").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                IndicadorFC(fc: d.fc)
            }
            .monospacedDigit()
        }
    }

    private var falta: some View {
        HStack(alignment: .lastTextBaseline, spacing: 4) {
            if let m = d.faltaMetros {
                Text(Fmt.restante(m)).font(.system(size: 22, weight: .bold, design: .rounded))
            } else if let s = d.faltaSegundos {
                Text(Fmt.tempo(s)).font(.system(size: 22, weight: .bold, design: .rounded))
            } else {
                Text("Livre").font(.system(size: 20, weight: .bold, design: .rounded))
            }
            Text(d.faltaMetros == nil && d.faltaSegundos == nil ? "pule nos controles" : "para a próxima")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .monospacedDigit()
        .lineLimit(1)
    }
}

struct IndicadorFC: View {
    let fc: Double?

    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: "heart.fill").font(.system(size: 10)).foregroundStyle(.red)
            Text(fc.map { "\(Int($0))" } ?? "--").font(.system(size: 14, weight: .semibold, design: .rounded))
        }
    }
}

/// Barra da faixa de pace: mais lento à esquerda, mais rápido à direita; o marcador é o seu pace agora.
struct FaixaPace: View {
    let rapido: Double
    let lento: Double
    let pace: Double?
    let situacao: Situacao
    var aod = false

    var body: some View {
        VStack(spacing: 1) {
            Text(pace == nil ? "AGUARDANDO GPS" : situacao.texto)
                .font(.system(size: 11, weight: .heavy))
                .foregroundStyle(pace == nil ? .secondary : situacao.cor)
                .frame(maxWidth: .infinity)
            GeometryReader { geo in
                let w = geo.size.width
                let margem = max(lento - rapido, 15)
                let maisLento = lento + margem, maisRapido = rapido - margem
                let x = { (p: Double) -> CGFloat in CGFloat((maisLento - p) / (maisLento - maisRapido)) * w }
                let meio = geo.size.height / 2
                ZStack {
                    Capsule().fill(.white.opacity(0.18)).frame(width: w, height: 8).position(x: w / 2, y: meio)
                    Capsule().fill(Situacao.noRitmo.cor.opacity(aod ? 0.45 : 0.9))
                        .frame(width: x(rapido) - x(lento), height: 8)
                        .position(x: (x(rapido) + x(lento)) / 2, y: meio)
                    if let pace {
                        Text(Fmt.pace(pace))
                            .font(.system(size: 11, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.black)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(situacao.cor))
                            .overlay(Capsule().stroke(.black, lineWidth: 1.5))
                            .position(x: min(max(x(pace), 18), w - 18), y: meio)
                            .animation(aod ? nil : .easeOut(duration: 0.6), value: pace)
                    }
                }
            }
            .frame(height: 18)
            GeometryReader { geo in
                let w = geo.size.width
                let margem = max(lento - rapido, 15)
                let maisLento = lento + margem, maisRapido = rapido - margem
                let x = { (p: Double) -> CGFloat in CGFloat((maisLento - p) / (maisLento - maisRapido)) * w }
                Text(Fmt.pace(lento)).position(x: x(lento), y: 6)
                Text(Fmt.pace(rapido)).position(x: x(rapido), y: 6)
            }
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.secondary)
            .monospacedDigit()
            .frame(height: 12)
        }
    }
}

/// Barra de etapas: um segmento por passo, largura pela distância estimada.
struct BarraPassos: View {
    let passos: [Passo]
    let indice: Int
    let progresso: Double

    var body: some View {
        GeometryReader { geo in
            let total = max(passos.reduce(0) { $0 + $1.peso }, 1)
            let espaco: CGFloat = 2
            let util = geo.size.width - espaco * CGFloat(max(passos.count - 1, 0))
            HStack(spacing: espaco) {
                ForEach(passos) { p in
                    let w = max(util * CGFloat(p.peso / total), 2)
                    let cheio: Double = p.id < indice ? 1 : (p.id == indice ? progresso : 0)
                    ZStack(alignment: .leading) {
                        Capsule().fill(p.cor.opacity(0.3))
                        Capsule().fill(p.cor).frame(width: w * CGFloat(cheio))
                    }
                    .frame(width: w)
                }
            }
        }
        .frame(height: 6)
    }
}

