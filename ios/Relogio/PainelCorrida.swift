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

/// Aviso de troca de etapa: como foi a que acabou e o que vem agora (fica uns segundos na tela).
struct Transicao: Equatable {
    var anterior: String
    var paceAnterior: Double?
    var agora: Passo?
    var ate: Date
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
    var proximo: Passo? = nil
    /// o GPS tem sinal (independe de já haver pace: ele só sai depois de alguns segundos correndo)
    var gpsOk: Bool = true
}

/// Etapa e meta, quanto falta, faixa de pace com o marcador, pace da etapa, barra de etapas, total e FC.
struct PainelGuiado: View {
    let d: DadosPainel
    var aod = false
    /// Etapa sem meta (ex.: "corra até a base do morro"): botão para seguir
    var continuar: (() -> Void)? = nil

    var body: some View {
        if d.passo.etapa.papel == .recuperacao, d.faltaSegundos != nil, !d.pausado {
            AnelDescanso(d: d, aod: aod)
        } else {
            principal
        }
    }

    private var semMeta: Bool { d.faltaMetros == nil && d.faltaSegundos == nil }

    private var principal: some View {
        let p = d.passo
        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(d.pausado ? "PAUSADO" : p.rotulo.uppercased())
                    .font(.system(size: 16, weight: .heavy))
                    .foregroundStyle(d.pausado ? .orange : p.cor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 4)
                Text(p.meta).font(.system(size: 15, weight: .semibold)).foregroundStyle(.secondary).lineLimit(1)
            }

            falta

            if let f = p.faixa {
                FaixaPace(rapido: f.rapido, lento: f.lento, pace: d.paceAtual, situacao: d.situacao, gpsOk: d.gpsOk, aod: aod)
            } else {
                numeroComRotulo(Fmt.pace(d.paceAtual), tamanho: 34, rotulo: "PACE\nATUAL")
            }

            numeroComRotulo(Fmt.pace(d.paceEtapa), unidade: "/km", tamanho: 44, rotulo: "PACE\nETAPA")

            if semMeta, let continuar, !d.pausado {
                Button(action: continuar) {
                    Text("Continuar").font(.system(size: 17, weight: .bold)).frame(maxWidth: .infinity)
                }
                .tint(p.cor)
            }

            BarraPassos(passos: d.passos, indice: d.indice, progresso: d.progresso)
                .padding(.top, 2)

            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text("\(Fmt.km(d.distancia)) km").font(.system(size: 28, weight: .bold, design: .rounded))
                Text("TOTAL").font(.system(size: 13, weight: .heavy)).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
    }

    /// Número grande com um rótulo curto em duas linhas ao lado (como "NEXT LAP").
    private func numeroComRotulo(_ valor: String, unidade: String? = nil, tamanho: CGFloat, rotulo: String) -> some View {
        HStack(alignment: .lastTextBaseline, spacing: 4) {
            Text(valor)
                .font(.system(size: tamanho, weight: .bold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if let unidade {
                Text(unidade).font(.system(size: tamanho * 0.42, weight: .bold, design: .rounded)).padding(.leading, -3)
            }
            Text(rotulo)
                .font(.system(size: 12, weight: .heavy))
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .fixedSize()
                .padding(.leading, 2)
        }
    }

    private var falta: some View {
        Group {
            if let m = d.faltaMetros {
                numeroComRotulo(Fmt.restante(m), tamanho: 38, rotulo: "PARA A\nPRÓXIMA")
            } else if let s = d.faltaSegundos {
                numeroComRotulo(Fmt.tempo(s), tamanho: 38, rotulo: "PARA A\nPRÓXIMA")
            } else {
                numeroComRotulo("Livre", tamanho: 32, rotulo: "PULE NOS\nCONTROLES")
            }
        }
    }
}

/// Descanso por tempo: contagem regressiva grande num anel e o que vem a seguir.
struct AnelDescanso: View {
    let d: DadosPainel
    var aod = false

    var body: some View {
        let total = d.passo.etapa.tempoSeg ?? 1
        let falta = d.faltaSegundos ?? 0
        VStack(spacing: 4) {
            ZStack {
                Circle().stroke(.white.opacity(0.15), lineWidth: 8)
                Circle()
                    .trim(from: 0, to: CGFloat(max(min(falta / max(total, 1), 1), 0)))
                    .stroke(d.passo.cor, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(aod ? nil : .linear(duration: 1), value: falta)
                VStack(spacing: 0) {
                    Text(falta >= 60 ? Fmt.tempo(falta) : "\(Int(falta.rounded(.up)))s")
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    Text(d.passo.rotulo.uppercased())
                        .font(.system(size: 10, weight: .heavy))
                        .foregroundStyle(d.passo.cor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    IndicadorFC(fc: d.fc).padding(.top, 2)
                }
                .padding(.horizontal, 14)
            }
            if let n = d.proximo {
                VStack(spacing: 0) {
                    Text("A SEGUIR").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
                    Text("\(n.rotulo) · \(n.meta)")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(n.cor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
        }
    }
}

/// Troca de etapa: o pace da que acabou e a que começa agora.
struct TelaTransicao: View {
    let t: Transicao

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(t.anterior.uppercased()).font(.system(size: 11, weight: .heavy)).foregroundStyle(.secondary)
            HStack(alignment: .lastTextBaseline, spacing: 3) {
                Text(Fmt.pace(t.paceAnterior)).font(.system(size: 36, weight: .bold, design: .rounded)).monospacedDigit()
                Text("/km").font(.system(size: 13, weight: .semibold))
            }
            Spacer(minLength: 4)
            if let a = t.agora {
                Text("AGORA").font(.system(size: 11, weight: .heavy)).foregroundStyle(.secondary)
                Text(a.rotulo).font(.system(size: 22, weight: .bold)).foregroundStyle(a.cor)
                    .lineLimit(2).minimumScaleFactor(0.7)
                HStack(spacing: 6) {
                    Text(a.meta)
                    if let f = a.faixa { Text("\(Fmt.pace(f.lento))–\(Fmt.pace(f.rapido))").foregroundStyle(a.cor) }
                }
                .font(.system(size: 14, weight: .semibold))
                .monospacedDigit()
            } else {
                Text("TREINO COMPLETO").font(.system(size: 13, weight: .heavy)).foregroundStyle(.green)
                Text("Bom trabalho! 🙌").font(.system(size: 22, weight: .bold))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.black)
    }
}

struct IndicadorFC: View {
    let fc: Double?

    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: "heart.fill").font(.system(size: 14)).foregroundStyle(.red)
            Text(fc.map { "\(Int($0))" } ?? "--").font(.system(size: 20, weight: .bold, design: .rounded))
        }
    }
}

/// Barra da faixa de pace: mais lento à esquerda, mais rápido à direita; o marcador é o seu pace agora.
struct FaixaPace: View {
    let rapido: Double
    let lento: Double
    let pace: Double?
    let situacao: Situacao
    var gpsOk = true
    var aod = false

    /// Sem pace ainda: com sinal, está medindo (ou parado); sem sinal, falta GPS.
    private var semPace: String { gpsOk ? "MEDINDO…" : "SEM GPS" }

    var body: some View {
        VStack(spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(Fmt.pace(lento)).foregroundStyle(Situacao.lento.cor)
                Spacer(minLength: 2)
                Text(pace == nil ? semPace : situacao.texto)
                    .foregroundStyle(pace == nil ? .secondary : situacao.cor)
                    .lineLimit(1)
                    .fixedSize()
                    .layoutPriority(1)
                Spacer(minLength: 2)
                Text(Fmt.pace(rapido)).foregroundStyle(Situacao.rapido.cor)
            }
            .font(.system(size: 15, weight: .heavy, design: .rounded))
            .monospacedDigit()
            GeometryReader { geo in
                let w = geo.size.width
                let margem = max(lento - rapido, 15)
                let maisLento = lento + margem, maisRapido = rapido - margem
                let x = { (p: Double) -> CGFloat in CGFloat((maisLento - p) / (maisLento - maisRapido)) * w }
                let meio = geo.size.height / 2
                ZStack {
                    Capsule().fill(.white.opacity(0.18)).frame(width: w, height: 16).position(x: w / 2, y: meio)
                    Capsule().fill(Situacao.noRitmo.cor.opacity(aod ? 0.45 : 0.9))
                        .frame(width: x(rapido) - x(lento), height: 16)
                        .position(x: (x(rapido) + x(lento)) / 2, y: meio)
                    if let pace {
                        // o pace atual é o número que mais se olha correndo: grande, sobre a barra
                        Text(Fmt.pace(pace))
                            .font(.system(size: 32, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.black)
                            .padding(.horizontal, 7)
                            .background(Capsule().fill(situacao.cor))
                            .overlay(Capsule().stroke(.black, lineWidth: 2.5))
                            .position(x: min(max(x(pace), 44), w - 44), y: meio)
                            .animation(aod ? nil : .easeOut(duration: 0.6), value: pace)
                    }
                }
            }
            .frame(height: 40)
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

