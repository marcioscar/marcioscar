import SwiftUI

/// Um passo da corrida no relógio: uma etapa do treino já "desenrolada" (blocos repetidos viram passos).
struct Passo: Identifiable, Hashable {
    let id: Int
    let etapa: Etapa
    /// "Aquecimento", "Trabalho 2/6", "Recuperação 2/6"…
    let rotulo: String

    /// Faixa de pace da etapa em seg/km: `rapido` ≤ `lento`. Pace explícito vale mais que a zona.
    var faixa: (rapido: Double, lento: Double)? {
        if let r = etapa.paceRapidoSeg, let l = etapa.paceLentoSeg, r > 0, l >= r { return (r, l) }
        guard let z = etapa.zona else { return nil }
        let lim = TabelaZonas.limites[z.rawValue - 1]
        return (lim.rapido, lim.lento)
    }

    var meta: String { etapa.descricaoMeta }

    /// Peso do passo na barra de progresso (metros estimados).
    var peso: Double {
        if let d = etapa.distanciaM { return d }
        let velocidade = faixa.map { 2000 / ($0.rapido + $0.lento) } ?? 2.7 // m/s
        if let t = etapa.tempoSeg { return t * velocidade }
        return 400
    }

    var cor: Color {
        switch etapa.papel {
        case .aquecimento, .desaquecimento: Color(red: 0.45, green: 0.62, blue: 0.78)
        case .recuperacao: Color(white: 0.55)
        case .trabalho: etapa.zona?.cor ?? Color(red: 0.91, green: 0.45, blue: 0.38)
        }
    }
}

extension Sessao {
    /// Passos na ordem em que acontecem.
    var passos: [Passo] {
        var lista: [Passo] = []
        func add(_ e: Etapa, _ rotulo: String) { lista.append(Passo(id: lista.count, etapa: e, rotulo: rotulo)) }
        if let a = aquecimento { add(a, a.nome ?? PapelEtapa.aquecimento.rotulo) }
        for b in blocos {
            let n = max(b.repeticoes, 1)
            for r in 1...n {
                for e in b.etapas {
                    let base = e.nome ?? e.papel.rotulo
                    add(e, n > 1 ? "\(base) \(r)/\(n)" : base)
                }
            }
        }
        if let d = desaquecimento { add(d, d.nome ?? PapelEtapa.desaquecimento.rotulo) }
        return lista
    }

    var distanciaPrevistaKm: Double { passos.reduce(0) { $0 + $1.peso } / 1000 }
}

/// Formatos de número curtos para a tela pequena.
enum Fmt {
    static func pace(_ seg: Double?) -> String {
        guard let seg, seg.isFinite, seg > 0, seg < 1200 else { return "--:--" }
        let t = Int(seg.rounded())
        return "\(t / 60):" + String(format: "%02d", t % 60)
    }

    static func tempo(_ seg: Double) -> String {
        let t = max(Int(seg), 0)
        let h = t / 3600, m = (t % 3600) / 60, s = t % 60
        return h > 0 ? "\(h):" + String(format: "%02d:%02d", m, s) : "\(m):" + String(format: "%02d", s)
    }

    static func km(_ metros: Double, casas: Int = 2) -> String {
        String(format: "%.\(casas)f", max(metros, 0) / 1000).replacingOccurrences(of: ".", with: ",")
    }

    /// Distância restante: metros abaixo de 1 km ("350 m"), km acima ("1,25 km").
    static func restante(_ metros: Double) -> String {
        metros < 1000 ? "\(Int(max(metros, 0).rounded())) m" : "\(km(metros)) km"
    }
}
