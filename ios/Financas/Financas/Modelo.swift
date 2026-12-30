import Foundation

struct Despesa: Codable, Identifiable, Hashable {
    var id: String
    var nome: String
    var categoria: String
    var valor: Double
    /// "2026-12-30": o dia da despesa, sem hora nem fuso
    var data: String
    var brassaco: Bool
    var comprovante: String
    var conta: String
    var pessoa: String?
    var obs: String
}

struct Sugestao: Codable, Hashable {
    var nome: String
    var categoria: String
}

struct MesFinancas: Codable {
    var ano: Int
    var mes: Int
    var despesas: [Despesa]
    var totalMesAnterior: Double
    var saldoBrassaco: Double
    var categorias: [String]
    var contas: [String]
    var pessoas: [String]
    var sugestoes: [Sugestao]

    var total: Double { despesas.reduce(0) { $0 + $1.valor } }
}

/// Listas do formulário. Ficam guardadas para ele abrir pronto, mesmo sem internet (não têm valores).
struct Opcoes: Codable {
    var categorias: [String] = []
    var contas = ["Corrente", "Cartão Itau", "Nubank", "Cartão Camila"]
    var pessoas = ["Marcio", "Janaina", "Arthur", "Camila"]
    var sugestoes: [Sugestao] = []
}

struct MesAno: Hashable {
    var ano: Int
    var mes: Int

    static var atual: MesAno {
        let c = Calendar.gregoriano.dateComponents([.year, .month], from: .now)
        return MesAno(ano: c.year!, mes: c.month!)
    }

    func somando(_ n: Int) -> MesAno {
        let t = ano * 12 + mes - 1 + n
        return MesAno(ano: t / 12, mes: t % 12 + 1)
    }

    var nome: String { Calendar.portugues.standaloneMonthSymbols[mes - 1] }
    var titulo: String { "\(nome.capitalized) de \(ano)" }
}

extension Calendar {
    static let gregoriano = Calendar(identifier: .gregorian)
    static let portugues: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.locale = Locale(identifier: "pt_BR")
        return c
    }()
}

enum Dia {
    private static func formato(_ f: String, _ local: String) -> DateFormatter {
        let d = DateFormatter()
        d.calendar = .gregoriano
        d.locale = Locale(identifier: local)
        d.dateFormat = f
        return d
    }
    private static let chaveF = formato("yyyy-MM-dd", "en_US_POSIX")
    private static let tituloF = formato("EEEE, d 'de' MMMM", "pt_BR")

    static func chave(_ d: Date) -> String { chaveF.string(from: d) }
    static func data(_ s: String) -> Date { chaveF.date(from: s) ?? .now }
    static func titulo(_ s: String) -> String {
        let d = data(s)
        if Calendar.gregoriano.isDateInToday(d) { return "Hoje" }
        if Calendar.gregoriano.isDateInYesterday(d) { return "Ontem" }
        let t = tituloF.string(from: d)
        return t.prefix(1).uppercased() + t.dropFirst()
    }
}

enum Dinheiro {
    private static let f: NumberFormatter = {
        let n = NumberFormatter()
        n.numberStyle = .currency
        n.locale = Locale(identifier: "pt_BR")
        n.currencyCode = "BRL"
        return n
    }()

    static func texto(_ v: Double) -> String { f.string(from: NSNumber(value: v)) ?? "" }
    static func texto(centavos: Int) -> String { texto(Double(centavos) / 100) }
    /// Cada número digitado entra pela direita: 1, 2, 3 → R$ 1,23.
    static func centavos(de texto: String) -> Int { Int(texto.filter(\.isASCII).filter(\.isNumber).suffix(9)) ?? 0 }
}

/// Id no formato do MongoDB, criado no aparelho: reenviar a mesma despesa não duplica.
func novoId() -> String {
    let t = String(format: "%08x", UInt32(Date.now.timeIntervalSince1970))
    return t + (0..<8).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
}
