import SwiftUI
import WidgetKit

@main
struct TreinoWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ProximoTreino", provider: ProvedorTreino()) { entrada in
            TelaWidget(entrada: entrada)
                .widgetURL(entrada.estado.link)
        }
        .configurationDisplayName("Próximo treino")
        .description("Dia, tipo, distância e pace do seu próximo treino, e os km da semana.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

extension EstadoWidget {
    /// O que o app abre ao tocar no widget: o treino mostrado ou, sem treino, a semana.
    var link: URL? {
        if case .treino(let s, _, _) = self { return s.linkNoApp }
        return URL(string: "treinowatch://semana")
    }
}

struct TelaWidget: View {
    let entrada: EntradaTreino
    @Environment(\.widgetFamily) private var familia

    private var naTelaBloqueada: Bool {
        [.accessoryRectangular, .accessoryCircular, .accessoryInline].contains(familia)
    }

    var body: some View {
        Group {
            switch entrada.estado {
            case .treino(let s, let extras, let seguinte):
                let dia = DiaTreino(sessao: s, agora: entrada.date)
                switch familia {
                case .accessoryInline: Label("\(dia.curto): \(s.linhaCurta)", systemImage: s.tipo.icone)
                case .accessoryCircular: Circular(sessao: s, dia: dia)
                case .accessoryRectangular: Retangular(sessao: s, dia: dia)
                case .systemMedium: Medio(sessao: s, dia: dia, extras: extras, seguinte: seguinte, agora: entrada.date, volume: entrada.volume)
                default: Pequeno(sessao: s, dia: dia, extras: extras, volume: entrada.volume)
                }
            case .semTreinos(let texto): Vazio(icone: "checkmark.circle", texto: texto, volume: entrada.volume)
            case .semToken: Vazio(icone: "key.fill", texto: "Abra o app e salve o token")
            case .semDados: Vazio(icone: "arrow.clockwise", texto: "Abra o app para atualizar")
            }
        }
        .containerBackground(for: .widget) { if !naTelaBloqueada { Tema.cartao } }
        // o app é sempre claro; na tela bloqueada quem manda é o sistema
        .environment(\.colorScheme, naTelaBloqueada ? .dark : .light)
    }
}

/// "Hoje", "Amanhã" ou o dia da semana.
struct DiaTreino {
    let longo: String
    let curto: String
    let ehHoje: Bool

    init(sessao: Sessao, agora: Date) {
        let cal = Calendar.current
        let data = sessao.dataComoDate
        let dias = cal.dateComponents([.day], from: cal.startOfDay(for: agora), to: cal.startOfDay(for: data)).day ?? 0
        ehHoje = dias == 0
        let pt = Locale(identifier: "pt_BR")
        switch dias {
        case 0: longo = "Hoje"; curto = "Hoje"
        case 1: longo = "Amanhã"; curto = "Amanhã"
        default:
            let nome = data.formatted(.dateTime.weekday(.wide).locale(pt)).replacingOccurrences(of: "-feira", with: "")
            longo = "\(nome.prefix(1).uppercased())\(nome.dropFirst()), \(cal.component(.day, from: data))"
            curto = data.formatted(.dateTime.weekday(.abbreviated).locale(pt)).replacingOccurrences(of: ".", with: "").capitalized
        }
    }
}

extension Sessao {
    /// "10 km", "8,5 km" ou "6 exercícios"; nil quando o treino é livre, sem meta.
    var medida: String? {
        if ehMusculacao { return blocos.isEmpty ? nil : kmTexto }
        return distanciaKm > 0 ? kmTexto.replacingOccurrences(of: ",0 km", with: " km") : nil
    }

    /// "6 × 800 m · 4:45–4:25": a parte principal e o pace dela.
    var principal: String? {
        guard !ehMusculacao else { return nil }
        let vezes = (blocoPrincipal?.repeticoes ?? 1) > 1 ? resumoTrabalho : nil
        let partes = [vezes, paceTrabalho].compactMap { $0 }
        return partes.isEmpty ? nil : partes.joined(separator: " · ")
    }

    var linhaCurta: String { [tipo.rotulo, medida].compactMap { $0 }.joined(separator: " ") }
}

// MARK: - Tela de Início

private struct Pequeno: View {
    let sessao: Sessao
    let dia: DiaTreino
    var extras: [Sessao] = []
    var volume: VolumeSemana? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(dia.longo)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Tema.texto)
                    Text(sessao.tipo.rotulo)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(sessao.tipo.cor)
                }
                Spacer(minLength: 4)
                IconeTreino(simbolo: sessao.tipo.icone, cor: sessao.tipo.cor, tamanho: 34)
            }
            Spacer(minLength: 6)
            Text(sessao.medida ?? "Livre")
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .foregroundStyle(Tema.texto)
            if let pace = sessao.paceTrabalho, !sessao.ehMusculacao {
                Text("\(pace) /km")
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(Tema.textoSuave)
            }
            if let extra = extras.first {
                Label(extra.tipo.rotulo, systemImage: "plus")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(extra.tipo.cor)
                    .padding(.top, 2)
            }
            if let volume { LinhaSemana(volume: volume).padding(.top, 6) }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

private struct Medio: View {
    let sessao: Sessao
    let dia: DiaTreino
    let extras: [Sessao]
    let seguinte: Sessao?
    let agora: Date
    let volume: VolumeSemana?

    var body: some View {
        VStack(spacing: 8) {
            treinos
            if let volume { LinhaSemana(volume: volume, larga: true) }
        }
    }

    private var treinos: some View {
        HStack(spacing: 16) {
            Pequeno(sessao: sessao, dia: dia, extras: extras)
                .frame(maxWidth: 135)
            VStack(alignment: .leading, spacing: 4) {
                Text(sessao.titulo)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Tema.texto)
                    .lineLimit(2)
                if !sessao.ehMusculacao {
                    // só quando o título ainda não diz isso
                    if let trabalho = sessao.resumoTrabalho, (sessao.blocoPrincipal?.repeticoes ?? 1) > 1, !sessao.titulo.contains(trabalho) {
                        Text(trabalho).font(.caption).monospacedDigit().foregroundStyle(Tema.textoSuave)
                    }
                    Spacer(minLength: 2)
                    GraficoEstrutura(sessao: sessao, altura: volume == nil ? 38 : 28)
                }
                Spacer(minLength: 2)
                if let seguinte {
                    let linha = Text("\(Text("Depois").foregroundStyle(Tema.textoSuave)) \(DiaTreino(sessao: seguinte, agora: agora).curto) · \(seguinte.linhaCurta)")
                        .font(.caption)
                        .foregroundStyle(Tema.texto)
                        .frame(maxWidth: .infinity, minHeight: 22, alignment: .bottomLeading)
                        .contentShape(Rectangle())
                    if let link = seguinte.linkNoApp { Link(destination: link) { linha } } else { linha }
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}

/// Km corridos na semana, de quanto estava planejado.
private struct LinhaSemana: View {
    let volume: VolumeSemana
    /// tudo numa linha só (widget médio); senão a barra fica embaixo do texto
    var larga = false

    private static func km(_ v: Double) -> String {
        String(format: "%.1f", v).replacingOccurrences(of: ".", with: ",").replacingOccurrences(of: ",0", with: "")
    }

    private var texto: Text {
        let feito = Text(Self.km(volume.feitoKm)).foregroundStyle(Tema.texto).fontWeight(.bold)
        return volume.planejadoKm > 0 ? Text("\(feito) de \(Self.km(volume.planejadoKm)) km") : Text("\(feito) km")
    }

    private var barra: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Tema.aqua.opacity(0.2))
                Capsule().fill(Tema.aqua).frame(width: g.size.width * min(1, volume.feitoKm / max(volume.planejadoKm, 0.1)))
            }
        }
        .frame(height: 5)
    }

    var body: some View {
        Group {
            if larga {
                HStack(spacing: 8) {
                    Text("Semana")
                    if volume.planejadoKm > 0 { barra } else { Spacer(minLength: 0) }
                    texto.layoutPriority(1)
                }
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 4) { Text("Semana"); Spacer(minLength: 0); texto }
                    if volume.planejadoKm > 0 { barra }
                }
            }
        }
        .font(.caption2.weight(.medium))
        .monospacedDigit()
        .foregroundStyle(Tema.textoSuave)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Na semana: \(Self.km(volume.feitoKm))" + (volume.planejadoKm > 0 ? " de \(Self.km(volume.planejadoKm))" : "") + " quilômetros")
    }
}

// MARK: - Tela Bloqueada

private struct Retangular: View {
    let sessao: Sessao
    let dia: DiaTreino

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Label("\(dia.longo) · \(sessao.tipo.rotulo)", systemImage: sessao.tipo.icone)
                .font(.caption.weight(.semibold))
                .widgetAccentable()
            Text(sessao.medida ?? "Livre")
                .font(.system(.title3, design: .rounded).weight(.bold))
            if let p = sessao.principal {
                Text(p).font(.caption).monospacedDigit()
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct Circular: View {
    let sessao: Sessao
    let dia: DiaTreino

    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                Image(systemName: sessao.tipo.icone).font(.system(size: 13, weight: .semibold)).widgetAccentable()
                if !sessao.ehMusculacao, sessao.distanciaKm > 0 {
                    Text("\(Int(sessao.distanciaKm.rounded())) km").font(.system(size: 14, weight: .bold, design: .rounded))
                }
                Text(dia.ehHoje ? "hoje" : dia.curto.lowercased()).font(.system(size: 10, weight: .medium))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(5)
        }
    }
}

// MARK: - Sem treino para mostrar

private struct Vazio: View {
    let icone: String
    let texto: String
    var volume: VolumeSemana? = nil
    @Environment(\.widgetFamily) private var familia

    var body: some View {
        switch familia {
        case .accessoryInline: Label(texto, systemImage: icone)
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: icone).font(.title3)
            }
            .accessibilityLabel(texto)
        case .accessoryRectangular:
            Label(texto, systemImage: icone).font(.caption.weight(.semibold)).frame(maxWidth: .infinity, alignment: .leading)
        default:
            VStack(alignment: .leading, spacing: 8) {
                IconeTreino(simbolo: icone, cor: Tema.aqua, tamanho: 34)
                Spacer(minLength: 0)
                Text(texto).font(.subheadline.weight(.semibold)).foregroundStyle(Tema.texto)
                if let volume { LinhaSemana(volume: volume, larga: familia == .systemMedium) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}
