import CoreLocation
import CoreMotion
import HealthKit
import SwiftUI
import WatchKit

struct Resumo {
    var titulo: String
    var distancia: Double
    var duracao: TimeInterval
    var fcMedia: Double?
    var salvo: Bool
    var voltas: [Volta] = []
    var subidaM: Double? = nil
    var paceMedio: Double? { distancia > 50 ? duracao / (distancia / 1000) : nil }
}

/// Um segmento da corrida: uma etapa do treino, ou uma volta (automática a cada 1 km ou manual) na corrida livre.
/// Vai para o app Saúde como segmento, igual às voltas do app Exercício.
struct Volta: Identifiable, Codable, Hashable {
    var id: Int
    var rotulo: String?
    var inicio: Date
    var fim: Date
    var distancia: Double
    var duracao: TimeInterval
    var pace: Double? { distancia > 20 ? duracao / (distancia / 1000) : nil }
}

/// Grava a corrida (HKWorkoutSession + HKLiveWorkoutBuilder + rota GPS) e conduz o treino passo a passo.
@Observable
final class Gravador: NSObject {
    static let shared = Gravador()

    /// aguardando = sensores e GPS ligados, esperando você dar o início (início preciso)
    enum Estado { case parado, aguardando, preparando, correndo, pausado, terminando, terminado }

    private(set) var estado: Estado = .parado
    private(set) var sessao: Sessao?
    private(set) var passos: [Passo] = []
    private(set) var indice = 0
    /// Todos os passos foram cumpridos (a gravação continua até você terminar).
    private(set) var planoCompleto = false
    private(set) var distancia = 0.0
    private(set) var fc: Double?
    /// Pace atual suavizado (seg/km)
    private(set) var paceAtual: Double?
    /// Precisão do GPS em metros (menor é melhor), para a tela de espera
    private(set) var precisaoGPS: Double?
    var gpsPronto: Bool { (precisaoGPS ?? .infinity) <= 10 }
    /// Durante a corrida: há sinal utilizável (a mesma precisão que entra no mapa).
    var temSinalGPS: Bool { (precisaoGPS ?? .infinity) <= 50 }
    private var avisouGPS = false
    private(set) var resumo: Resumo?
    /// Segmentos já fechados
    private(set) var voltas: [Volta] = []
    /// Troca de etapa recente, para a tela de transição
    private(set) var transicao: Transicao?
    var passoSeguinte: Passo? { passos.indices.contains(indice + 1) && !planoCompleto ? passos[indice + 1] : nil }
    /// Pace médio da corrida inteira (seg/km)
    func paceMedio(em data: Date = .now) -> Double? { distancia >= 50 ? decorrido(em: data) / (distancia / 1000) : nil }
    var erro: String?

    private var inicioPassoTempo: TimeInterval = 0
    private var inicioPassoDistancia = 0.0
    private var inicioVoltaTempo: TimeInterval = 0
    private var inicioVoltaDistancia = 0.0
    private var inicioVoltaData = Date()
    /// Volta automática da corrida livre (metros)
    private let voltaAutomatica = 1000.0
    private var foraDesde: Date?
    private var ultimoAlerta: Date?
    private var alertou = false
    private var amostras: [(t: TimeInterval, d: Double)] = []
    private var velocidadeSuave: Double?
    private var velocidadeSensor: (v: Double, em: Date)?
    private var somaFc = 0.0
    private var contaFc = 0.0
    private var relogio: Task<Void, Never>?

    private let saude = HKHealthStore()
    private var sessaoHK: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    private var rota: HKWorkoutRouteBuilder?
    /// pontos de GPS gravados na rota (0 no fim = corrida sem mapa)
    private var pontosRota = 0
    private var erroRota: String?
    private let gps = CLLocationManager()
    private let altimetro = CMAltimeter()
    private var altitudeRef: Double?
    /// Subida acumulada pelo barômetro (m), como o app Exercício
    private(set) var subida = 0.0
    // métricas de corrida ao vivo
    private(set) var potencia: Double?
    private(set) var cadencia: Double?
    private(set) var contatoSolo: Double?

    #if DEBUG
    private var tempoDemo: TimeInterval?
    #endif

    // MARK: leitura para a tela

    var emAndamento: Bool { estado == .correndo || estado == .pausado || estado == .preparando }
    var passoAtual: Passo? { passos.indices.contains(indice) ? passos[indice] : nil }
    var titulo: String { sessao?.titulo ?? "Corrida livre" }

    func decorrido(em data: Date = .now) -> TimeInterval {
        #if DEBUG
        if let tempoDemo { return tempoDemo }
        #endif
        return builder?.elapsedTime(at: data) ?? 0
    }

    func tempoNoPasso(em data: Date = .now) -> TimeInterval { max(decorrido(em: data) - inicioPassoTempo, 0) }
    var distanciaNoPasso: Double { max(distancia - inicioPassoDistancia, 0) }

    /// Pace médio do passo atual (seg/km), depois de uns metros.
    func paceDoPasso(em data: Date = .now) -> Double? {
        let d = distanciaNoPasso
        guard d >= 25 else { return nil }
        return tempoNoPasso(em: data) / (d / 1000)
    }

    /// O que falta no passo: metros (meta por distância) ou segundos (meta por tempo).
    func falta(em data: Date = .now) -> (metros: Double?, segundos: Double?) {
        guard let p = passoAtual, !planoCompleto else { return (nil, nil) }
        if let m = p.etapa.distanciaM { return (max(m - distanciaNoPasso, 0), nil) }
        if let t = p.etapa.tempoSeg { return (nil, max(t - tempoNoPasso(em: data), 0)) }
        return (nil, nil)
    }

    /// Fração cumprida do passo atual (0–1), para a barra de progresso.
    func progressoDoPasso(em data: Date = .now) -> Double {
        guard let p = passoAtual else { return 0 }
        if planoCompleto { return 1 }
        if let m = p.etapa.distanciaM, m > 0 { return min(distanciaNoPasso / m, 1) }
        if let t = p.etapa.tempoSeg, t > 0 { return min(tempoNoPasso(em: data) / t, 1) }
        return 0
    }

    func tempoNaVolta(em data: Date = .now) -> TimeInterval { max(decorrido(em: data) - inicioVoltaTempo, 0) }
    var distanciaNaVolta: Double { max(distancia - inicioVoltaDistancia, 0) }

    var situacao: Situacao {
        guard let f = passoAtual?.faixa, !planoCompleto else { return .semFaixa }
        guard let p = paceAtual else { return .semFaixa }
        let folga = 3.0
        if p > f.lento + folga { return .lento }
        if p < f.rapido - folga { return .rapido }
        return .noRitmo
    }

    // MARK: permissões

    private var tiposLeitura: Set<HKObjectType> {
        [HKQuantityType(.heartRate), HKQuantityType(.distanceWalkingRunning), HKQuantityType(.activeEnergyBurned),
         HKQuantityType(.runningSpeed), HKQuantityType(.runningPower), HKQuantityType(.runningStrideLength),
         HKQuantityType(.runningVerticalOscillation), HKQuantityType(.runningGroundContactTime),
         HKQuantityType(.stepCount), HKObjectType.workoutType()]
    }

    /// Mensagem quando falta a permissão de gravar treinos no Saúde (o relógio não pergunta de novo).
    static let avisoPermissao = "Sem permissão para gravar no Saúde. No relógio: Ajustes › Saúde › Apps › Treino, e ative tudo. Ou no iPhone: Ajustes › Saúde › Acesso a Dados e Dispositivos › Treino."

    /// true quando o Saúde recusou gravar treinos; já avisa na tela.
    private var semPermissaoSaude: Bool {
        guard saude.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized else {
            erro = Self.avisoPermissao
            WKInterfaceDevice.current().play(.failure)
            return true
        }
        return false
    }

    func pedirPermissoes() async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let gravar: Set<HKSampleType> = [HKObjectType.workoutType(), HKSeriesType.workoutRoute()]
        try? await saude.requestAuthorization(toShare: gravar, read: tiposLeitura)
        if gps.authorizationStatus == .notDetermined { gps.requestWhenInUseAuthorization() }
    }

    // MARK: início, pausa, fim

    /// Início preciso: liga sensores e GPS e espera você dar o início (na tela ou no botão de ação).
    func comecar(_ s: Sessao?) async {
        guard !emAndamento, estado != .aguardando else { return }
        await pedirPermissoes()
        if estado == .terminado { fecharResumo() }
        // sem permissão de gravar treinos o relógio recusa começar ("Not authorized")
        guard semPermissaoSaude == false else { return }
        // sem estas duas o treino é salvo, mas sem mapa (e o Strava não tem o que puxar)
        if saude.authorizationStatus(for: HKSeriesType.workoutRoute()) != .sharingAuthorized {
            erro = "Sem permissão para gravar o mapa no Saúde: Ajustes › Saúde › Apps › Treino › ative Rotas de Exercícios."
        } else if gps.authorizationStatus == .denied || gps.authorizationStatus == .restricted {
            erro = "Sem acesso à localização: o mapa não será gravado. Ajustes › Privacidade › Localização › Treino."
        }
        prepararPlano(s)

        let cfg = HKWorkoutConfiguration()
        cfg.activityType = .running
        cfg.locationType = .outdoor
        do {
            let sessaoHK = try HKWorkoutSession(healthStore: saude, configuration: cfg)
            let builder = sessaoHK.associatedWorkoutBuilder()
            builder.dataSource = HKLiveWorkoutDataSource(healthStore: saude, workoutConfiguration: cfg)
            sessaoHK.delegate = self
            builder.delegate = self
            self.sessaoHK = sessaoHK
            self.builder = builder
            rota = HKWorkoutRouteBuilder(healthStore: saude, device: nil)
            pontosRota = 0
            erroRota = nil
            precisaoGPS = nil
            avisouGPS = false
            sessaoHK.prepare() // aquece GPS e sensores, como o app Exercício
            iniciarGPS()
            estado = .aguardando
        } catch {
            erro = "Não deu para começar: \(error.localizedDescription)"
            limpar()
            estado = .parado
        }
    }

    /// Dá a largada: começa a contar tempo e distância.
    func iniciar() async {
        guard estado == .aguardando, let sessaoHK, let builder else { return }
        estado = .preparando
        let inicio = Date()
        inicioVoltaData = inicio
        sessaoHK.startActivity(with: inicio)
        do {
            try await builder.beginCollection(at: inicio)
            estado = .correndo
            salvarEstado()
            iniciarRelogio()
            iniciarAltimetro()
            WKInterfaceDevice.current().play(.start)
        } catch {
            erro = "Não deu para começar: \(error.localizedDescription)"
            sessaoHK.end()
            limpar()
            estado = .parado
        }
    }

    /// Desiste na tela de espera.
    func cancelarEspera() {
        guard estado == .aguardando else { return }
        sessaoHK?.end()
        limpar()
        estado = .parado
    }

    /// Botão de ação. O relógio exige que o treino comece de fato quando o botão é apertado
    /// (só preparar conta como falha), então: parado → começa já; na tela de espera → dá a largada;
    /// correndo → marca volta (corrida livre) ou passa a etapa sem meta.
    func botaoDeAcao(treinoDeHoje: Bool) async {
        switch estado {
        case .aguardando:
            await iniciar()
        case .parado, .terminado:
            // Como no Exercício da Apple: o 1º aperto abre o início preciso (espera o GPS), o 2º começa.
            await comecar(treinoDeHoje ? TreinosRelogio.shared.hoje.first : nil)
        case .correndo:
            if passos.isEmpty || planoCompleto {
                marcarVolta()
            } else {
                proximoPasso()
            }
        default:
            break
        }
    }

    fileprivate func receberPrecisao(_ m: Double) {
        precisaoGPS = m
        if estado == .aguardando, gpsPronto, !avisouGPS {
            avisouGPS = true
            WKInterfaceDevice.current().play(.success)
        }
    }

    func pausar() { sessaoHK?.pause() }
    func retomar() { sessaoHK?.resume() }

    /// Pula para o próximo passo (etapas livres, ou se você quiser adiantar).
    func proximoPasso() { avancar(manual: true) }

    /// Volta manual (corrida livre).
    func marcarVolta() {
        guard estado == .correndo || estado == .pausado else { return }
        fecharVolta()
        WKInterfaceDevice.current().play(.notification)
        salvarEstado()
    }

    /// Fecha o segmento em andamento e começa outro a partir de agora.
    private func fecharVolta(minimo: Bool = false) {
        let agora = Date()
        let d = distanciaNaVolta, t = tempoNaVolta(em: agora)
        // no fim da corrida, ignora um restinho sem significado
        if !minimo || d >= 50 || t >= 30 {
            let rotulo = passos.indices.contains(indice) && !planoCompleto ? passos[indice].rotulo : nil
            voltas.append(Volta(id: voltas.count + 1, rotulo: rotulo, inicio: inicioVoltaData, fim: agora,
                                distancia: d, duracao: t))
        }
        inicioVoltaData = agora
        inicioVoltaTempo = decorrido(em: agora)
        inicioVoltaDistancia = distancia
    }

    /// Volta automática a cada 1 km na corrida livre (e depois que o treino acaba).
    private func verificarVoltaAutomatica() {
        guard estado == .correndo, passos.isEmpty || planoCompleto, distanciaNaVolta >= voltaAutomatica else { return }
        fecharVolta()
        WKInterfaceDevice.current().play(.notification)
        salvarEstado()
    }

    func terminar(salvar: Bool) async {
        guard let sessaoHK, let builder else { limpar(); estado = .parado; return }
        estado = .terminando
        relogio?.cancel()
        gps.stopUpdatingLocation()
        let duracao = decorrido()
        fecharVolta(minimo: true)
        let segmentos = voltas
        let fim = Date()
        sessaoHK.end()
        var salvo = false
        do {
            try await builder.endCollection(at: fim)
            if salvar {
                var meta: [String: Any] = [HKMetadataKeyIndoorWorkout: false]
                if let s = sessao {
                    meta["TreinoSessaoId"] = s.id
                    meta["TreinoTitulo"] = s.titulo
                }
                if subida > 0 {
                    meta[HKMetadataKeyElevationAscended] = HKQuantity(unit: .meter(), doubleValue: subida)
                }
                try? await builder.addMetadata(meta)
                let eventos = segmentos.map { v in
                    HKWorkoutEvent(type: .segment, dateInterval: DateInterval(start: v.inicio, end: max(v.fim, v.inicio)),
                                   metadata: v.rotulo.map { ["TreinoEtapa": $0] })
                }
                if !eventos.isEmpty { try? await builder.addWorkoutEvents(eventos) }
                if let treino = try await builder.finishWorkout() {
                    salvo = true
                    if let rota {
                        #if DEBUG
                        print("TESTE-ROTA pontos=\(pontosRota) erro=\(erroRota ?? "-")")
                        #endif
                        if pontosRota == 0 {
                            erro = "Corrida salva sem mapa: o GPS não mandou nenhum ponto\(erroRota.map { " (\($0))" } ?? ""). Confira em Ajustes › Privacidade › Localização › Treino."
                        } else {
                            do {
                                _ = try await rota.finishRoute(with: treino, metadata: nil)
                                #if DEBUG
                                print("TESTE-ROTA mapa salvo")
                                #endif
                            } catch {
                                self.erro = "Corrida salva, mas o mapa não: \(error.localizedDescription)"
                            }
                        }
                    }
                }
            } else {
                builder.discardWorkout()
            }
        } catch {
            erro = "Problema ao salvar: \(error.localizedDescription)"
        }
        resumo = Resumo(titulo: titulo, distancia: distancia, duracao: duracao,
                        fcMedia: contaFc > 0 ? somaFc / contaFc : nil, salvo: salvo, voltas: segmentos,
                        subidaM: subida > 0 ? subida : nil)
        WKInterfaceDevice.current().play(.stop)
        limpar()
        estado = salvar ? .terminado : .parado
    }

    func fecharResumo() {
        resumo = nil
        estado = .parado
    }

    // MARK: recuperação (o app caiu no meio da corrida)

    func recuperar() {
        saude.recoverActiveWorkoutSession { sessaoHK, _ in
            guard let sessaoHK else { return }
            Task { @MainActor in self.retomarRecuperada(sessaoHK) }
        }
    }

    private func retomarRecuperada(_ sessaoHK: HKWorkoutSession) {
        let builder = sessaoHK.associatedWorkoutBuilder()
        sessaoHK.delegate = self
        builder.delegate = self
        self.sessaoHK = sessaoHK
        self.builder = builder
        rota = HKWorkoutRouteBuilder(healthStore: saude, device: nil)
        if let salvo = UserDefaults.standard.data(forKey: Self.chaveEstado),
           let e = try? JSONDecoder().decode(EstadoSalvo.self, from: salvo) {
            prepararPlano(e.sessao)
            indice = min(e.indice, max(passos.count - 1, 0))
            inicioPassoTempo = e.inicioPassoTempo
            inicioPassoDistancia = e.inicioPassoDistancia
            planoCompleto = e.planoCompleto
            voltas = e.voltas
            inicioVoltaTempo = e.inicioVoltaTempo
            inicioVoltaDistancia = e.inicioVoltaDistancia
            inicioVoltaData = e.inicioVoltaData
            subida = e.subida ?? 0
        } else {
            prepararPlano(nil)
        }
        if let d = builder.statistics(for: HKQuantityType(.distanceWalkingRunning))?.sumQuantity() {
            distancia = d.doubleValue(for: .meter())
        }
        estado = sessaoHK.state == .paused ? .pausado : .correndo
        iniciarAltimetro()
        iniciarGPS()
        iniciarRelogio()
    }

    // MARK: passos

    private func prepararPlano(_ s: Sessao?) {
        sessao = s
        passos = s?.passos ?? []
        indice = 0
        planoCompleto = false
        distancia = 0
        fc = nil
        paceAtual = nil
        velocidadeSuave = nil
        velocidadeSensor = nil
        amostras = []
        somaFc = 0
        contaFc = 0
        subida = 0
        altitudeRef = nil
        potencia = nil
        cadencia = nil
        contatoSolo = nil
        inicioPassoTempo = 0
        inicioPassoDistancia = 0
        transicao = nil
        voltas = []
        inicioVoltaTempo = 0
        inicioVoltaDistancia = 0
        inicioVoltaData = Date()
        resumo = nil
        erro = nil
        reiniciarAlertas()
    }

    private func verificarMeta() {
        guard estado == .correndo, let p = passoAtual, !planoCompleto else { return }
        if let m = p.etapa.distanciaM, distanciaNoPasso >= m { avancar(manual: false) }
        else if let t = p.etapa.tempoSeg, tempoNoPasso() >= t { avancar(manual: false) }
    }

    private func avancar(manual: Bool) {
        guard !passos.isEmpty, !planoCompleto else { return }
        let anterior = passos[indice].rotulo
        fecharVolta() // cada etapa vira um segmento
        transicao = Transicao(anterior: anterior, paceAnterior: voltas.last?.pace,
                              agora: passos.indices.contains(indice + 1) ? passos[indice + 1] : nil,
                              ate: Date().addingTimeInterval(6))
        if indice + 1 < passos.count {
            indice += 1
            inicioPassoTempo = decorrido()
            inicioPassoDistancia = distancia
            reiniciarAlertas()
            // trabalho começando: duas batidas; outros passos: uma
            WKInterfaceDevice.current().play(passos[indice].etapa.papel == .trabalho ? .start : .notification)
        } else {
            planoCompleto = true
            WKInterfaceDevice.current().play(.success)
        }
        salvarEstado()
    }

    private func reiniciarAlertas() {
        foraDesde = nil
        ultimoAlerta = nil
        alertou = false
    }

    /// Vibra quando você fica fora da faixa por alguns segundos (de novo a cada 30 s), e um toque leve ao voltar.
    private func verificarFaixa() {
        guard estado == .correndo, tempoNoPasso() > 20 else { return }
        let s = situacao
        let agora = Date()
        switch s {
        case .lento, .rapido:
            if foraDesde == nil { foraDesde = agora }
            if let f = foraDesde, agora.timeIntervalSince(f) >= 8,
               ultimoAlerta.map({ agora.timeIntervalSince($0) >= 30 }) ?? true {
                WKInterfaceDevice.current().play(s == .lento ? .directionUp : .directionDown)
                ultimoAlerta = agora
                alertou = true
            }
        case .noRitmo:
            if alertou { WKInterfaceDevice.current().play(.click) }
            foraDesde = nil
            alertou = false
        case .semFaixa:
            foraDesde = nil
        }
    }

    private func iniciarRelogio() {
        relogio?.cancel()
        relogio = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self else { return }
                self.atualizarPace()
                self.verificarMeta()
                self.verificarVoltaAutomatica()
                self.verificarFaixa()
            }
        }
    }

    // MARK: pace

    /// Pace atual: velocidade do sensor do relógio quando recente; senão, distância dos últimos ~20 s.
    /// Suavizado para o marcador não ficar pulando.
    private func atualizarPace() {
        guard estado == .correndo else { return }
        var v: Double?
        if let s = velocidadeSensor, Date().timeIntervalSince(s.em) < 6 {
            v = s.v
        } else if let a = amostras.first, let b = amostras.last, b.t - a.t >= 8, b.d - a.d > 10 {
            v = (b.d - a.d) / (b.t - a.t)
        }
        guard let v, v > 0.6 else {
            if amostras.count > 1, let a = amostras.first, let b = amostras.last, b.t - a.t > 12, b.d - a.d < 5 {
                paceAtual = nil // parado
                velocidadeSuave = nil
            }
            return
        }
        let suave = velocidadeSuave.map { $0 * 0.75 + v * 0.25 } ?? v
        velocidadeSuave = suave
        paceAtual = 1000 / suave
    }

    private func registrarDistancia(_ d: Double) {
        distancia = d
        let t = decorrido()
        amostras.append((t, d))
        amostras.removeAll { t - $0.t > 20 }
        verificarMeta()
    }

    // MARK: GPS (para o mapa da corrida)

    private func iniciarGPS() {
        gps.delegate = self
        gps.activityType = .fitness
        gps.desiredAccuracy = kCLLocationAccuracyBest
        gps.distanceFilter = kCLDistanceFilterNone
        // com a tela apagada (pulso abaixado) o GPS continua mandando pontos para o mapa
        gps.allowsBackgroundLocationUpdates = true
        gps.startUpdatingLocation()
    }

    // MARK: guardar o estado (para recuperar se o app cair)

    private static let chaveEstado = "corridaEmAndamento"

    private struct EstadoSalvo: Codable {
        var sessao: Sessao?
        var indice: Int
        var inicioPassoTempo: TimeInterval
        var inicioPassoDistancia: Double
        var planoCompleto: Bool
        var voltas: [Volta]
        var inicioVoltaTempo: TimeInterval
        var inicioVoltaDistancia: Double
        var inicioVoltaData: Date
        var subida: Double?
    }

    private func salvarEstado() {
        let e = EstadoSalvo(sessao: sessao, indice: indice, inicioPassoTempo: inicioPassoTempo,
                            inicioPassoDistancia: inicioPassoDistancia, planoCompleto: planoCompleto,
                            voltas: voltas, inicioVoltaTempo: inicioVoltaTempo,
                            inicioVoltaDistancia: inicioVoltaDistancia, inicioVoltaData: inicioVoltaData,
                            subida: subida)
        UserDefaults.standard.set(try? JSONEncoder().encode(e), forKey: Self.chaveEstado)
    }

    // MARK: barômetro (subida acumulada)

    /// Soma só as subidas da altitude relativa, ignorando oscilações menores que 1 m.
    private func iniciarAltimetro() {
        guard CMAltimeter.isRelativeAltitudeAvailable() else { return }
        altitudeRef = nil
        altimetro.startRelativeAltitudeUpdates(to: .main) { [weak self] dado, _ in
            guard let dado else { return }
            let alt = dado.relativeAltitude.doubleValue
            MainActor.assumeIsolated { self?.registrarAltitude(alt) }
        }
    }

    private func registrarAltitude(_ alt: Double) {
        guard let ref = altitudeRef else { altitudeRef = alt; return }
        // pausado: acompanha a altitude sem contar subida
        guard estado == .correndo else { altitudeRef = alt; return }
        if alt - ref >= 1 {
            subida += alt - ref
            altitudeRef = alt
        } else if alt < ref {
            altitudeRef = alt
        }
    }

    private func limpar() {
        relogio?.cancel()
        relogio = nil
        altimetro.stopRelativeAltitudeUpdates()
        gps.stopUpdatingLocation()
        sessaoHK = nil
        builder = nil
        rota = nil
        UserDefaults.standard.removeObject(forKey: Self.chaveEstado)
    }

    // MARK: dados que chegam do relógio

    fileprivate func receberMetricas(potencia p: Double?, cadencia c: Double?, contato g: Double?) {
        if let p { potencia = p }
        if let c { cadencia = c }
        if let g { contatoSolo = g }
    }

    fileprivate func receber(distancia d: Double?, fc novaFc: Double?, velocidade: Double?) {
        if let novaFc {
            fc = novaFc
            somaFc += novaFc
            contaFc += 1
        }
        if let velocidade { velocidadeSensor = (velocidade, Date()) }
        if let d { registrarDistancia(d) }
    }

    fileprivate func mudou(para novo: HKWorkoutSessionState, em data: Date) {
        switch novo {
        case .running:
            if estado == .pausado {
                estado = .correndo
                amostras = []
                WKInterfaceDevice.current().play(.start)
            }
        case .paused:
            estado = .pausado
            paceAtual = nil
            velocidadeSuave = nil
            WKInterfaceDevice.current().play(.stop)
        default:
            break
        }
    }

    #if DEBUG
    /// Tela de corrida com dados de mentira, para ver o visual no simulador (`-demo`).
    func demo(livre: Bool = false) {
        let tiros = Sessao(id: "demo", data: "2026-12-02", titulo: "6 × 800 m", tipo: .tiros, aquecimento:
                            Etapa(papel: .aquecimento, distanciaM: 2000, zona: .z2),
                           blocos: [Bloco(repeticoes: 6, etapas: [
                               Etapa(papel: .trabalho, distanciaM: 800, zona: .z5),
                               Etapa(papel: .recuperacao, tempoSeg: 120, zona: .z1)])],
                           desaquecimento: Etapa(papel: .desaquecimento, distanciaM: 1500, zona: .z2))
        prepararPlano(livre ? nil : tiros)
        indice = livre ? 0 : 3
        tempoDemo = 1418
        inicioPassoTempo = 1328
        distancia = 4220
        inicioPassoDistancia = 3900
        paceAtual = 262
        fc = 168
        estado = .correndo
    }
    #endif
}

// MARK: - delegados (chegam fora da thread principal)

extension Gravador: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState, date: Date) {
        Task { @MainActor in self.mudou(para: toState, em: date) }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        let msg = error.localizedDescription
        Task { @MainActor in self.erro = msg }
    }
}

extension Gravador: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        var d: Double?, f: Double?, v: Double?
        var pot: Double?, cad: Double?, gct: Double?
        for tipo in collectedTypes {
            guard let q = tipo as? HKQuantityType, let st = workoutBuilder.statistics(for: q) else { continue }
            switch q {
            case HKQuantityType(.distanceWalkingRunning):
                d = st.sumQuantity()?.doubleValue(for: .meter())
            case HKQuantityType(.heartRate):
                f = st.mostRecentQuantity()?.doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
            case HKQuantityType(.runningSpeed):
                v = st.mostRecentQuantity()?.doubleValue(for: HKUnit.meter().unitDivided(by: .second()))
            case HKQuantityType(.runningPower):
                pot = st.mostRecentQuantity()?.doubleValue(for: .watt())
            case HKQuantityType(.runningGroundContactTime):
                gct = st.mostRecentQuantity()?.doubleValue(for: .secondUnit(with: .milli))
            case HKQuantityType(.stepCount):
                // passos da última amostra ÷ duração dela = passos por minuto
                if let q = st.mostRecentQuantity()?.doubleValue(for: .count()),
                   let intervalo = st.mostRecentQuantityDateInterval(), intervalo.duration >= 2 {
                    cad = q / (intervalo.duration / 60)
                }
            default:
                break
            }
        }
        if pot != nil || cad != nil || gct != nil {
            let (p, c, g) = (pot, cad, gct)
            Task { @MainActor in self.receberMetricas(potencia: p, cadencia: c, contato: g) }
        }
        guard d != nil || f != nil || v != nil else { return }
        let (dist, freq, vel) = (d, f, v)
        Task { @MainActor in self.receber(distancia: dist, fc: freq, velocidade: vel) }
    }
}

extension Gravador: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let precisao = locations.map(\.horizontalAccuracy).filter { $0 >= 0 }.min()
        let boas = locations.filter { $0.horizontalAccuracy >= 0 && $0.horizontalAccuracy <= 50 }
        if let precisao { Task { @MainActor in self.receberPrecisao(precisao) } }
        guard !boas.isEmpty else { return }
        Task { @MainActor in
            guard self.estado == .correndo else { return }
            guard let rota = self.rota else { return }
            rota.insertRouteData(boas) { ok, erro in
                Task { @MainActor in
                    if ok { self.pontosRota += boas.count } else if let erro { self.erroRota = erro.localizedDescription }
                }
            }
        }
    }
}
