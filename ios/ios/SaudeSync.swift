import CoreLocation
import Foundation
import HealthKit

/// Lê os treinos do app Saúde (gravados pelo Apple Watch) e envia para o site.
@Observable
@MainActor
final class SaudeSync {
    enum Fase: Equatable {
        case parado
        case lendo
        case enviando(Int, Int)
        case concluido(String)
        case erro(String)
    }

    enum Escopo: Equatable {
        /// só o que for mais novo que o último treino que o site já tem
        case novos
        /// um ano inteiro (1º de janeiro a 31 de dezembro)
        case ano(Int)
        /// todos os anos que o app Saúde tiver, do mais recente para o mais antigo
        case tudo
    }

    var fase: Fase = .parado
    /// Texto de andamento (ex.: "2024 · 35 de 120 · ano 3 de 7")
    var progresso: String?
    /// Anos que têm treino no app Saúde (preenchido por `carregarAnos`)
    var anosDisponiveis: [Int] = []
    var rodando: Bool {
        switch fase {
        case .lendo, .enviando: true
        default: false
        }
    }

    private var tarefa: Task<Void, Never>?
    @ObservationIgnored private var ultimaAutomatica: Date?
    /// treinos da última listagem (para buscar a rota da miniatura sem nova consulta)
    @ObservationIgnored var workoutsPorId: [String: HKWorkout] = [:]
    @ObservationIgnored var miniaturas: [String: [CLLocationCoordinate2D]] = [:]

    private let store = HKHealthStore()
    var healthStore: HKHealthStore { store }
    private let tamanhoLote = 8

    // MARK: tipos lidos

    var tiposLeituraResultados: Set<HKObjectType> { tiposLeitura }

    private var tiposLeitura: Set<HKObjectType> {
        var t: Set<HKObjectType> = [HKObjectType.workoutType(), HKSeriesType.workoutRoute()]
        let ids: [HKQuantityTypeIdentifier] = [
            .heartRate, .distanceWalkingRunning, .activeEnergyBurned, .stepCount,
            .runningPower, .runningStrideLength, .runningVerticalOscillation, .runningGroundContactTime,
        ]
        for id in ids { t.insert(HKQuantityType(id)) }
        return t
    }

    // MARK: fluxo principal

    private var calendario: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        return c
    }

    private func primeiroDia(do ano: Int) -> Date {
        calendario.date(from: DateComponents(year: ano, month: 1, day: 1))!
    }

    func iniciar(_ escopo: Escopo) {
        guard !rodando else { return }
        tarefa = Task { await executar(escopo) }
    }

    /// "Atualizar o site sozinho" (ligado por padrão; dá para desligar em Ajustes).
    static var sincronizacaoAutomaticaLigada: Bool {
        UserDefaults.standard.object(forKey: "autoSincronizarSite") as? Bool ?? true
    }

    /// Ao abrir ou voltar ao app: envia ao site os treinos novos do Saúde.
    /// No máximo uma vez a cada 10 minutos, e só com o site configurado e sem outra sincronização em andamento.
    func sincronizarAoAbrir() {
        guard Self.sincronizacaoAutomaticaLigada, Servidor.configurado, !rodando else { return }
        if let ultima = ultimaAutomatica, Date().timeIntervalSince(ultima) < 600 { return }
        ultimaAutomatica = Date()
        iniciar(.novos)
    }

    func cancelar() {
        tarefa?.cancel()
    }

    /// Descobre os anos com treino no Saúde (do primeiro treino gravado até hoje).
    func carregarAnos() async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        do {
            try await store.requestAuthorization(toShare: [], read: tiposLeitura)
            let descritor = HKSampleQueryDescriptor(
                predicates: [.workout()],
                sortDescriptors: [SortDescriptor(\.startDate, order: .forward)],
                limit: 1
            )
            let atual = calendario.component(.year, from: Date())
            let primeiro = (try await descritor.result(for: store)).first.map { calendario.component(.year, from: $0.startDate) } ?? atual
            anosDisponiveis = Array(stride(from: atual, through: min(primeiro, atual), by: -1))
        } catch {
            anosDisponiveis = [calendario.component(.year, from: Date())]
        }
    }

    private func executar(_ escopo: Escopo) async {
        guard HKHealthStore.isHealthDataAvailable() else {
            fase = .erro("O app Saúde não está disponível neste aparelho.")
            return
        }
        fase = .lendo
        progresso = nil
        do {
            try await store.requestAuthorization(toShare: [], read: tiposLeitura)

            if anosDisponiveis.isEmpty { await carregarAnos() }
            let atual = calendario.component(.year, from: Date())

            // cada janela é um intervalo de datas a ler e enviar
            var janelas: [(rotulo: String, de: Date, ate: Date?)] = []
            switch escopo {
            case .novos:
                janelas = [("novos", try await dataInicialIncremental(), nil)]
            case .ano(let ano):
                janelas = [("\(ano)", primeiroDia(do: ano), primeiroDia(do: ano + 1))]
            case .tudo:
                for ano in (anosDisponiveis.isEmpty ? [atual] : anosDisponiveis) {
                    janelas.append(("\(ano)", primeiroDia(do: ano), primeiroDia(do: ano + 1)))
                }
            }

            var lidos = 0, criados = 0, atualizados = 0
            for (indice, janela) in janelas.enumerated() {
                let workouts = try await listarWorkouts(de: janela.de, ate: janela.ate)
                var feitos = 0
                for lote in workouts.chunked(tamanhoLote) {
                    if Task.isCancelled {
                        fase = .concluido("Interrompido. \(lidos) treinos enviados (\(criados) novos, \(atualizados) atualizados). Pode retomar quando quiser: o reenvio não duplica.")
                        progresso = nil
                        return
                    }
                    fase = .enviando(feitos, workouts.count)
                    progresso = "\(janela.rotulo) · \(feitos) de \(workouts.count)" + (janelas.count > 1 ? " · período \(indice + 1) de \(janelas.count)" : "")
                    var payloads: [TreinoSaudePayload] = []
                    for w in lote { payloads.append(await montar(w)) }
                    let r = try await Servidor.enviarTreinosSaude(payloads)
                    criados += r.criados
                    atualizados += r.atualizados
                    feitos += lote.count
                    lidos += lote.count
                }
            }
            progresso = nil
            fase = .concluido(lidos == 0 ? "Nenhum treino novo no Saúde." : "\(lidos) treinos lidos: \(criados) novos, \(atualizados) atualizados.")
        } catch {
            progresso = nil
            fase = .erro(error.localizedDescription)
        }
    }

    private func dataInicialIncremental() async throws -> Date {
        let primeiroDoAno = primeiroDia(do: calendario.component(.year, from: Date()))
        // do mais recente que o site tem, menos 2 dias de folga
        if let recente = try await Servidor.maisRecenteSaude() {
            return max(recente.addingTimeInterval(-2 * 86400), primeiroDoAno)
        }
        return primeiroDoAno
    }

    // MARK: leitura

    private func listarWorkouts(de: Date, ate: Date?) async throws -> [HKWorkout] {
        let predicado = HKQuery.predicateForSamples(withStart: de, end: ate)
        let descritor = HKSampleQueryDescriptor(
            predicates: [.workout(predicado)],
            sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)]
        )
        return try await descritor.result(for: store)
    }

    func montarPublico(_ w: HKWorkout) async -> TreinoSaudePayload { await montar(w) }

    private func montar(_ w: HKWorkout) async -> TreinoSaudePayload {
        let (tipo, nomeHK) = classificar(w.workoutActivityType)

        func media(_ id: HKQuantityTypeIdentifier, _ unidade: HKUnit) -> Double? {
            w.statistics(for: HKQuantityType(id))?.averageQuantity()?.doubleValue(for: unidade)
        }
        func soma(_ id: HKQuantityTypeIdentifier, _ unidade: HKUnit) -> Double? {
            w.statistics(for: HKQuantityType(id))?.sumQuantity()?.doubleValue(for: unidade)
        }

        let bpm = HKUnit.count().unitDivided(by: .minute())
        let passos = soma(.stepCount, .count())
        let elevacao = (w.metadata?[HKMetadataKeyElevationAscended] as? HKQuantity)?.doubleValue(for: .meter())

        let amostrasFCRota = tipo == .musculacao ? [] : await amostrasDeFC(w)
        let rotaCompleta = tipo == .musculacao ? nil : await rotaDoTreino(w, fc: amostrasFCRota)

        // detalhes: splits por km, voltas e eventos (só para corrida e caminhada)
        var splits: [SplitPayload]?
        var voltas: [VoltaPayload]?
        var eventos: [EventoPayload]?
        if tipo == .corrida || tipo == .caminhada {
            let ev = DetalhesTreino.eventos(w)
            let pausas = DetalhesTreino.pausas(ev)
            let amostrasDist = await amostrasDeDistancia(w)
            let amostrasFC = amostrasFCRota
            eventos = ev
            if !amostrasDist.isEmpty {
                let contato = await amostrasDeContato(w)
                splits = DetalhesTreino.splits(amostras: amostrasDist, fc: amostrasFC, contato: contato, pausas: pausas)
                // etapas gravadas pelo relógio (treino estruturado) têm prioridade; senão, segmentos/voltas dos eventos
                var vs = DetalhesTreino.voltasDeAtividades(w, amostras: amostrasDist, fc: amostrasFC)
                if vs.isEmpty {
                    vs = DetalhesTreino.voltas(eventos: ev, inicio: w.startDate, fim: w.endDate, amostras: amostrasDist, fc: amostrasFC, contato: contato, pausas: pausas)
                }
                voltas = vs.isEmpty ? nil : vs
            }
        }

        return TreinoSaudePayload(
            healthId: w.uuid.uuidString,
            tipo: tipo.rawValue,
            tipoHealthKit: nomeHK,
            inicio: w.startDate,
            fim: w.endDate,
            duracaoSeg: w.duration,
            distanciaM: soma(.distanceWalkingRunning, .meter()),
            caloriasKcal: soma(.activeEnergyBurned, .kilocalorie()),
            fcMedia: media(.heartRate, bpm),
            fcMaxima: w.statistics(for: HKQuantityType(.heartRate))?.maximumQuantity()?.doubleValue(for: bpm),
            cadenciaMedia: passos.flatMap { w.duration > 0 ? $0 / (w.duration / 60) : nil },
            potenciaMediaW: media(.runningPower, .watt()),
            passadaM: media(.runningStrideLength, .meter()),
            oscilacaoVerticalCm: media(.runningVerticalOscillation, .meterUnit(with: .centi)),
            contatoSoloMs: media(.runningGroundContactTime, .secondUnit(with: .milli)),
            elevacaoGanhoM: elevacao,
            polyline: rotaCompleta?.polyline,
            rota: rotaCompleta?.vetores,
            splits: splits,
            voltas: voltas,
            eventos: eventos
        )
    }

    /// Amostras do próprio treino; se a associação não trouxer nada, cai para a janela de tempo da mesma fonte.
    private func amostras(_ id: HKQuantityTypeIdentifier, _ w: HKWorkout) async -> [HKQuantitySample] {
        let tipo = HKQuantityType(id)
        let associado = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: tipo, predicate: HKQuery.predicateForObjects(from: w))],
            sortDescriptors: [SortDescriptor(\.startDate, order: .forward)]
        )
        if let r = try? await associado.result(for: store), !r.isEmpty { return r }

        let janela = HKQuery.predicateForSamples(withStart: w.startDate, end: w.endDate)
        let fonte = HKQuery.predicateForObjects(from: [w.sourceRevision.source])
        let combinado = NSCompoundPredicate(andPredicateWithSubpredicates: [janela, fonte])
        let alternativa = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: tipo, predicate: combinado)],
            sortDescriptors: [SortDescriptor(\.startDate, order: .forward)]
        )
        return (try? await alternativa.result(for: store)) ?? []
    }

    private func amostrasDeDistancia(_ w: HKWorkout) async -> [AmostraDistancia] {
        await amostras(.distanceWalkingRunning, w).map {
            AmostraDistancia(inicio: $0.startDate, fim: $0.endDate, metros: $0.quantity.doubleValue(for: .meter()))
        }
    }

    private func amostrasDeFC(_ w: HKWorkout) async -> [AmostraFC] {
        let bpm = HKUnit.count().unitDivided(by: .minute())
        return await amostras(.heartRate, w).map {
            AmostraFC(data: $0.startDate, bpm: $0.quantity.doubleValue(for: bpm))
        }
    }

    /// Tempo de contato com o solo (ms), reaproveitando a estrutura de amostra com horário.
    private func amostrasDeContato(_ w: HKWorkout) async -> [AmostraFC] {
        await amostras(.runningGroundContactTime, w).map {
            AmostraFC(data: $0.startDate, bpm: $0.quantity.doubleValue(for: .secondUnit(with: .milli)))
        }
    }

    private static let maxPontosRota = 1500

    /// Rota do treino com até `maxPontosRota` pontos, junto com altitude, velocidade e FC de cada ponto.
    private func rotaDoTreino(_ w: HKWorkout, fc: [AmostraFC]) async -> (polyline: String, vetores: RotaPayload)? {
        do {
            let descritor = HKAnchoredObjectQueryDescriptor(
                predicates: [.workoutRoute(HKQuery.predicateForObjects(from: w))],
                anchor: nil
            )
            let resultado = try await descritor.result(for: store)
            var locais: [CLLocation] = []
            for rota in resultado.addedSamples {
                for try await loc in HKWorkoutRouteQueryDescriptor(rota).results(for: store) {
                    locais.append(loc)
                }
            }
            guard locais.count >= 2 else { return nil }
            locais.sort { $0.timestamp < $1.timestamp }

            // pontos igualmente espaçados (sempre com o primeiro e o último)
            let n = locais.count
            let alvo = min(n, Self.maxPontosRota)
            let indices = (0..<alvo).map { alvo > 1 ? Int((Double($0) * Double(n - 1) / Double(alvo - 1)).rounded()) : 0 }
            let escolhidos = indices.map { locais[$0] }

            // FC mais próxima no tempo de cada ponto (as amostras estão em ordem)
            let fcOrdenado = fc.sorted { $0.data < $1.data }
            var j = 0
            let fcPorPonto: [Double]? = fcOrdenado.isEmpty ? nil : escolhidos.map { loc in
                while j + 1 < fcOrdenado.count,
                      abs(fcOrdenado[j + 1].data.timeIntervalSince(loc.timestamp)) <= abs(fcOrdenado[j].data.timeIntervalSince(loc.timestamp)) {
                    j += 1
                }
                return fcOrdenado[j].bpm.rounded()
            }

            let coords = escolhidos.map { $0.coordinate }
            let vetores = RotaPayload(
                alt: escolhidos.map { ($0.altitude * 10).rounded() / 10 },
                vel: escolhidos.map { max($0.speed, 0) }.map { ($0 * 100).rounded() / 100 },
                fc: fcPorPonto
            )
            return (Polyline.codificar(coords), vetores)
        } catch {
            return nil
        }
    }

    private func classificar(_ t: HKWorkoutActivityType) -> (TipoSaude, String) {
        switch t {
        case .running: (.corrida, "running")
        case .walking: (.caminhada, "walking")
        case .hiking: (.caminhada, "hiking")
        case .traditionalStrengthTraining: (.musculacao, "traditionalStrengthTraining")
        case .functionalStrengthTraining: (.musculacao, "functionalStrengthTraining")
        case .coreTraining: (.musculacao, "coreTraining")
        default: (.outro, "other(\(t.rawValue))")
        }
    }
}

struct RotaPayload: Codable {
    var alt: [Double]?
    var vel: [Double]?
    var fc: [Double]?
}

enum TipoSaude: String, Codable {
    case corrida, caminhada, musculacao, outro
}

struct TreinoSaudePayload: Codable {
    var healthId: String
    var tipo: String
    var tipoHealthKit: String
    var inicio: Date
    var fim: Date
    var duracaoSeg: Double
    var distanciaM: Double?
    var caloriasKcal: Double?
    var fcMedia: Double?
    var fcMaxima: Double?
    var cadenciaMedia: Double?
    var potenciaMediaW: Double?
    var passadaM: Double?
    var oscilacaoVerticalCm: Double?
    var contatoSoloMs: Double?
    var elevacaoGanhoM: Double?
    var polyline: String?
    /// vetores alinhados aos pontos da polyline
    var rota: RotaPayload?
    var splits: [SplitPayload]?
    var voltas: [VoltaPayload]?
    var eventos: [EventoPayload]?
}

enum Polyline {
    /// Reduz a rota a no máximo `maximo` pontos, escolhendo pontos igualmente espaçados.
    static func reduzir(_ p: [CLLocationCoordinate2D], maximo: Int) -> [CLLocationCoordinate2D] {
        guard p.count > maximo, maximo > 1 else { return p }
        return (0..<maximo).map { p[Int(Double($0) * Double(p.count - 1) / Double(maximo - 1))] }
    }

    /// Google Encoded Polyline, precisão 5.
    static func codificar(_ pontos: [CLLocationCoordinate2D]) -> String {
        var lat = 0, lng = 0
        var out = ""
        func valor(_ v: Int) -> String {
            var n = v < 0 ? ~(v << 1) : (v << 1)
            var s = ""
            while n >= 0x20 {
                s.append(Character(UnicodeScalar((0x20 | (n & 0x1f)) + 63)!))
                n >>= 5
            }
            s.append(Character(UnicodeScalar(n + 63)!))
            return s
        }
        for p in pontos {
            let la = Int((p.latitude * 1e5).rounded())
            let ln = Int((p.longitude * 1e5).rounded())
            out += valor(la - lat) + valor(ln - lng)
            lat = la
            lng = ln
        }
        return out
    }
}

extension Array {
    func chunked(_ n: Int) -> [[Element]] {
        stride(from: 0, to: count, by: n).map { Array(self[$0..<Swift.min($0 + n, count)]) }
    }
}

// MARK: - Leitura para a aba Resultados (direto do app Saúde, sem passar pelo site)

extension SaudeSync {
    private func nomeDaCorrida(_ inicio: Date) -> String {
        let hora = Calendar.current.component(.hour, from: inicio)
        return hora < 12 ? "Corrida matinal" : hora < 18 ? "Corrida da tarde" : "Corrida noturna"
    }

    private struct TipoTreino {
        let chave: String
        let nome: String
        let icone: String
    }

    private func tipoDoTreino(_ t: HKWorkoutActivityType) -> TipoTreino {
        switch t {
        case .running: TipoTreino(chave: "corrida", nome: "Corrida", icone: "figure.run")
        case .walking: TipoTreino(chave: "caminhada", nome: "Caminhada", icone: "figure.walk")
        case .hiking: TipoTreino(chave: "caminhada", nome: "Trilha", icone: "figure.hiking")
        case .traditionalStrengthTraining: TipoTreino(chave: "forca", nome: "Treino de força", icone: "figure.strengthtraining.traditional")
        case .functionalStrengthTraining: TipoTreino(chave: "forca", nome: "Força funcional", icone: "figure.strengthtraining.functional")
        case .coreTraining: TipoTreino(chave: "forca", nome: "Core", icone: "figure.core.training")
        case .pilates: TipoTreino(chave: "outro", nome: "Pilates", icone: "figure.pilates")
        case .yoga: TipoTreino(chave: "outro", nome: "Ioga", icone: "figure.yoga")
        case .cycling: TipoTreino(chave: "outro", nome: "Ciclismo", icone: "figure.outdoor.cycle")
        case .swimming: TipoTreino(chave: "outro", nome: "Natação", icone: "figure.pool.swim")
        case .highIntensityIntervalTraining: TipoTreino(chave: "outro", nome: "HIIT", icone: "figure.highintensity.intervaltraining")
        default: TipoTreino(chave: "outro", nome: "Treino", icone: "figure.mixed.cardio")
        }
    }

    /// Todos os treinos do Saúde num intervalo de datas (mais recentes primeiro).
    func listarTreinos(de: Date, ate: Date, limite: Int = 800) async throws -> [ResumoCorrida] {
        guard HKHealthStore.isHealthDataAvailable() else { return [] }
        try await healthStore.requestAuthorization(toShare: [], read: tiposLeituraResultados)

        let predicado = HKQuery.predicateForSamples(withStart: de, end: ate)
        let descritor = HKSampleQueryDescriptor(
            predicates: [.workout(predicado)],
            sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)],
            limit: limite
        )
        let treinos = try await descritor.result(for: healthStore)
        let bpm = HKUnit.count().unitDivided(by: .minute())
        workoutsPorId = Dictionary(treinos.map { ($0.uuid.uuidString, $0) }, uniquingKeysWith: { a, _ in a })

        return treinos.map { w in
            let tipo = tipoDoTreino(w.workoutActivityType)
            let comDistancia = tipo.chave == "corrida" || tipo.chave == "caminhada"
            let metros = comDistancia ? (w.statistics(for: HKQuantityType(.distanceWalkingRunning))?.sumQuantity()?.doubleValue(for: .meter()) ?? 0) : 0
            let fc = w.statistics(for: HKQuantityType(.heartRate))?.averageQuantity()?.doubleValue(for: bpm)
            let subida = (w.metadata?[HKMetadataKeyElevationAscended] as? HKQuantity)?.doubleValue(for: .meter())
            let kcal = w.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie())
            return ResumoCorrida(
                id: w.uuid.uuidString,
                nome: tipo.nome,
                dataInicio: ISO8601DateFormatter.comFracao.string(from: w.startDate),
                distanciaM: metros,
                tempoSeg: w.duration,
                paceSegKm: metros >= 150 ? w.duration / (metros / 1000) : nil,
                fcMedia: fc,
                tipoSessao: nil,
                tipo: tipo.chave,
                icone: tipo.icone,
                elevacaoM: subida,
                caloriasKcal: kcal
            )
        }
    }

    /// Corridas (de 1 km para cima) dos 12 meses antes de `data`, para o radar do resultado.
    func corridasAnteriores(a data: Date) async -> [MedidasCorrida] {
        guard let de = Calendar.current.date(byAdding: .year, value: -1, to: data) else { return [] }
        let periodo = HKQuery.predicateForSamples(withStart: de, end: data, options: [.strictStartDate, .strictEndDate])
        let corrida = HKQuery.predicateForWorkouts(with: .running)
        let descritor = HKSampleQueryDescriptor(
            predicates: [.workout(NSCompoundPredicate(andPredicateWithSubpredicates: [periodo, corrida]))],
            sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)]
        )
        let bpm = HKUnit.count().unitDivided(by: .minute())
        return ((try? await descritor.result(for: healthStore)) ?? []).compactMap { w in
            let metros = w.statistics(for: HKQuantityType(.distanceWalkingRunning))?.sumQuantity()?.doubleValue(for: .meter()) ?? 0
            guard metros >= 1000, w.duration > 0 else { return nil }
            let passos = w.statistics(for: HKQuantityType(.stepCount))?.sumQuantity()?.doubleValue(for: .count())
            return MedidasCorrida(
                distanciaM: metros,
                tempoSeg: w.duration,
                fcMedia: w.statistics(for: HKQuantityType(.heartRate))?.averageQuantity()?.doubleValue(for: bpm),
                potenciaW: w.statistics(for: HKQuantityType(.runningPower))?.averageQuantity()?.doubleValue(for: .watt()),
                cadencia: passos.map { $0 / (w.duration / 60) }
            )
        }
    }

    /// Traçado reduzido (até ~70 pontos) para a miniatura da lista; guarda em cache.
    func miniatura(id: String) async -> [CLLocationCoordinate2D] {
        if let pronto = miniaturas[id] { return pronto }
        guard let w = workoutsPorId[id] else { return [] }
        var pontos: [CLLocationCoordinate2D] = []
        do {
            let descritor = HKAnchoredObjectQueryDescriptor(
                predicates: [.workoutRoute(HKQuery.predicateForObjects(from: w))],
                anchor: nil
            )
            let resultado = try await descritor.result(for: healthStore)
            for rota in resultado.addedSamples {
                for try await loc in HKWorkoutRouteQueryDescriptor(rota).results(for: healthStore) { pontos.append(loc.coordinate) }
            }
        } catch {
            pontos = []
        }
        let passo = max(1, pontos.count / 70)
        let reduzido = stride(from: 0, to: pontos.count, by: passo).map { pontos[$0] }
        miniaturas[id] = reduzido
        return reduzido
    }

    /// Todos os detalhes de uma corrida (rota, splits, etapas, métricas), os mesmos que vão para o site.
    func payloadDaCorrida(id: String) async throws -> TreinoSaudePayload? {
        guard let uuid = UUID(uuidString: id) else { return nil }
        let descritor = HKSampleQueryDescriptor(
            predicates: [.workout(HKQuery.predicateForObject(with: uuid))],
            sortDescriptors: [],
            limit: 1
        )
        guard let w = try await descritor.result(for: healthStore).first else { return nil }
        return await montarPublico(w)
    }

    /// Maior FC registrada nos últimos 12 meses (referência para as zonas de FC).
    func fcMaximaReferencia() async -> Double {
        let bpm = HKUnit.count().unitDivided(by: .minute())
        let umAno = HKQuery.predicateForSamples(withStart: Date().addingTimeInterval(-365 * 86400), end: nil)
        let descritor = HKStatisticsQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(.heartRate), predicate: umAno),
            options: .discreteMax
        )
        let max = try? await descritor.result(for: healthStore)?.maximumQuantity()?.doubleValue(for: bpm)
        return max ?? 190
    }
}
