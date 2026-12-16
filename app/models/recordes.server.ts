import { RELOGIO_DESDE_DATA } from '~/lib/fonte-dados'
import { LOCAIS_MARATONAS } from '~/lib/maratonas-locais'
import { listarMaratonas } from '~/models/corridas.server'
import { mapaDeMarcas } from '~/models/treino-marca.server'
import { nomeDaCorrida, type EventoSaude, type SplitSaude } from '~/models/treino-saude.server'
import { db } from '../../db.server'

// Recordes pessoais por distância, servidos ao app do iPhone por GET /api/recordes.

export type Recorde = {
	chave: '5k' | '10k' | '15k' | 'meia' | 'maratona'
	distanciaM: number
	tempoSeg: number
	paceSeg: number
	/** dia da corrida (YYYY-MM-DD) */
	data: string
	nome: string
}

type Marca = { tempoSeg: number; data: string; nome: string }

/**
 * Melhores trechos até a entrada do Apple Watch (23/11/2026), tirados dos "best efforts" do Strava.
 * Ficam fixos aqui porque o banco só tem parciais de ~80 das corridas antigas.
 * De fora, por erro de GPS: Chicago 2017 (mediu 45,3 km; daria 16:00 nos 5 km) e 11/04/2024 (20:18 nos 5 km,
 * com pico de 37 m/s).
 */
const HISTORICO: Record<'5k' | '10k' | '15k' | 'meia', Marca> = {
	'5k': { tempoSeg: 1367, data: '2021-06-12', nome: 'Corrida matinal' },
	'10k': { tempoSeg: 2828, data: '2018-02-25', nome: 'Corrida matinal' },
	'15k': { tempoSeg: 4286, data: '2018-02-25', nome: 'Corrida matinal' },
	meia: { tempoSeg: 6224, data: '2018-07-29', nome: 'Corrida matinal' },
}

const DISTANCIAS = { '5k': 5000, '10k': 10000, '15k': 15000, meia: 21097.5, maratona: 42195 } as const
const MARATONA_MIN_M = 40000
/** km mais rápido que isso é salto do GPS, não corrida */
const PACE_IMPOSSIVEL_SEG = 180

/** Pausa no relógio: `em` = segundos corridos até ela, `seg` = quanto tempo ficou parado. */
type Pausa = { em: number; seg: number }

/** Pausas (pause → resume) posicionadas no tempo corrido, que é o tempo dos splits. */
export function pausasDaCorrida(eventos: EventoSaude[], inicio: Date): Pausa[] {
	const pausas: Pausa[] = []
	let abertura: number | null = null
	let parado = 0
	for (const e of [...eventos].sort((a, b) => Date.parse(a.inicio) - Date.parse(b.inicio))) {
		const t = (Date.parse(e.inicio) - inicio.getTime()) / 1000
		if (e.tipo === 'pause' || e.tipo === 'motionPaused') abertura ??= t
		else if (e.tipo === 'resume' || e.tipo === 'motionResumed') {
			if (abertura !== null && t > abertura) {
				pausas.push({ em: abertura - parado, seg: t - abertura })
				parado += t - abertura
			}
			abertura = null
		}
	}
	return pausas
}

/**
 * Menor tempo para cobrir `alvoM` seguidos dentro da corrida (interpola dentro do km).
 * Os splits do relógio descontam as pausas; aqui elas voltam a contar, senão tiros com descanso parado viram recorde.
 */
export function melhorTrecho(splits: SplitSaude[], alvoM: number, pausas: Pausa[] = []): number | null {
	const s = splits.filter(x => x.distanciaM > 0 && x.tempoSeg > 0)
	if (s.some(x => x.distanciaM > 200 && x.tempoSeg / (x.distanciaM / 1000) < PACE_IMPOSSIVEL_SEG)) return null
	const m = [0]
	const t = [0]
	for (const x of s) {
		m.push(m[m.length - 1] + x.distanciaM)
		t.push(t[t.length - 1] + x.tempoSeg)
	}
	const total = m[m.length - 1]
	if (total < alvoM) return null
	const tempoEm = (d: number) => {
		const i = Math.max(1, m.findIndex(v => v >= d))
		return t[i - 1] + ((t[i] - t[i - 1]) * (d - m[i - 1])) / (m[i] - m[i - 1])
	}
	// pausa bem na borda (1 s de folga) fica fora do trecho
	const duracao = (de: number, ate: number) =>
		ate - de + pausas.filter(p => p.em > de + 1 && p.em < ate - 1).reduce((soma, p) => soma + p.seg, 0)
	// o melhor trecho sempre começa ou termina numa marca de km
	let melhor = Infinity
	for (let i = 0; i < m.length; i++) {
		if (m[i] + alvoM <= total) melhor = Math.min(melhor, duracao(t[i], tempoEm(m[i] + alvoM)))
		if (m[i] >= alvoM) melhor = Math.min(melhor, duracao(tempoEm(m[i] - alvoM), t[i]))
	}
	return Number.isFinite(melhor) ? Math.round(melhor) : null
}

const diaLocal = (d: Date) => new Date(d.getTime() - 3 * 3600 * 1000).toISOString().slice(0, 10)

/** Mesmo dia, um ano antes (YYYY-MM-DD). */
function umAnoAntes(hoje: Date): string {
	const d = new Date(`${diaLocal(hoje)}T12:00:00.000Z`)
	d.setUTCFullYear(d.getUTCFullYear() - 1)
	return d.toISOString().slice(0, 10)
}

type CorridaParaRecorde = Awaited<ReturnType<typeof corridasDoRelogio>>[number]

async function corridasDoRelogio(de: Date) {
	const [linhas, marcas] = await Promise.all([
		db.treinoSaude.findMany({
			where: { tipo: 'corrida', inicio: { gte: de } },
			select: { healthId: true, inicio: true, fim: true, distanciaM: true, splits: true, eventos: true },
		}),
		mapaDeMarcas(),
	])
	return linhas.map(t => ({
		data: diaLocal(t.inicio),
		nome: marcas.get(t.healthId)?.nome || nomeDaCorrida(t.inicio),
		/** do começo ao fim, com as pausas: é o tempo que vale numa prova */
		tempoSeg: Math.round((t.fim.getTime() - t.inicio.getTime()) / 1000),
		distanciaM: t.distanciaM ?? 0,
		oficialM: marcas.get(t.healthId)?.prova ? (marcas.get(t.healthId)?.distanciaOficialM ?? null) : null,
		splits: (t.splits as SplitSaude[] | null) ?? [],
		pausas: pausasDaCorrida((t.eventos as EventoSaude[] | null) ?? [], t.inicio),
	}))
}

function tempoDoRelogio(c: CorridaParaRecorde, alvoM: number): number | null {
	// prova com distância oficial escolhida no app: vale o tempo da prova, mesmo que o GPS tenha medido um pouco diferente
	if (c.oficialM && Math.abs(c.oficialM - alvoM) < 50) return c.tempoSeg
	return melhorTrecho(c.splits, alvoM, c.pausas)
}

/** Recordes de sempre e os melhores dos últimos 12 meses (sem a distância que não foi corrida no período). */
export async function montarRecordes(hoje = new Date()): Promise<{ recordes: Recorde[]; recordesAno: Recorde[] }> {
	const desdeAno = umAnoAntes(hoje)
	const inicioAno = new Date(`${desdeAno}T03:00:00.000Z`)
	const [relogio, maratonas] = await Promise.all([
		corridasDoRelogio(inicioAno < RELOGIO_DESDE_DATA ? inicioAno : RELOGIO_DESDE_DATA),
		listarMaratonas(),
	])

	const candidatas = (chave: Recorde['chave']): Marca[] => {
		if (chave === 'maratona') {
			// tempo total da prova, o mesmo da aba Maratonas
			return [
				...maratonas.map(m => ({
					tempoSeg: m.tempoTotalSeg,
					data: m.dataInicioIso.slice(0, 10),
					nome: LOCAIS_MARATONAS[m.stravaId]?.cidade ?? m.nome,
				})),
				...relogio.filter(r => r.distanciaM > MARATONA_MIN_M).map(({ tempoSeg, data, nome }) => ({ tempoSeg, data, nome })),
			]
		}
		const doRelogio = relogio.flatMap(r => {
			const tempoSeg = tempoDoRelogio(r, DISTANCIAS[chave])
			return tempoSeg ? [{ tempoSeg, data: r.data, nome: r.nome }] : []
		})
		return [HISTORICO[chave], ...doRelogio]
	}

	const melhores = (desde: string): Recorde[] =>
		(Object.keys(DISTANCIAS) as Recorde['chave'][]).flatMap(chave => {
			const [melhor] = candidatas(chave)
				.filter(c => c.data >= desde)
				.sort((a, b) => a.tempoSeg - b.tempoSeg)
			if (!melhor) return []
			const distanciaM = DISTANCIAS[chave]
			return [{ chave, distanciaM, ...melhor, paceSeg: melhor.tempoSeg / (distanciaM / 1000) }]
		})

	return { recordes: melhores(''), recordesAno: melhores(desdeAno) }
}
