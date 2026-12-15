import { RELOGIO_DESDE_DATA } from '~/lib/fonte-dados'
import { LOCAIS_MARATONAS } from '~/lib/maratonas-locais'
import { listarMaratonas } from '~/models/corridas.server'
import { listarCorridasRelogio, type CorridaRelogio } from '~/models/treino-saude.server'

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

/** Menor tempo para cobrir `alvoM` seguidos dentro da corrida (interpola dentro do km). */
export function melhorTrecho(splits: { distance: number; elapsed_time: number }[], alvoM: number): number | null {
	const s = splits.filter(x => x.distance > 0 && x.elapsed_time > 0)
	if (s.some(x => x.distance > 200 && x.elapsed_time / (x.distance / 1000) < PACE_IMPOSSIVEL_SEG)) return null
	const m = [0]
	const t = [0]
	for (const x of s) {
		m.push(m[m.length - 1] + x.distance)
		t.push(t[t.length - 1] + x.elapsed_time)
	}
	const total = m[m.length - 1]
	if (total < alvoM) return null
	const tempoEm = (d: number) => {
		const i = Math.max(1, m.findIndex(v => v >= d))
		return t[i - 1] + ((t[i] - t[i - 1]) * (d - m[i - 1])) / (m[i] - m[i - 1])
	}
	// o melhor trecho sempre começa ou termina numa marca de km
	let melhor = Infinity
	for (let i = 0; i < m.length; i++) {
		if (m[i] + alvoM <= total) melhor = Math.min(melhor, tempoEm(m[i] + alvoM) - t[i])
		if (m[i] >= alvoM) melhor = Math.min(melhor, t[i] - tempoEm(m[i] - alvoM))
	}
	return Number.isFinite(melhor) ? Math.round(melhor) : null
}

const diaLocal = (iso: string) => new Date(new Date(iso).getTime() - 3 * 3600 * 1000).toISOString().slice(0, 10)

function tempoDoRelogio(c: CorridaRelogio, alvoM: number): number | null {
	// prova com distância oficial escolhida no app: vale o tempo da prova, mesmo que o GPS tenha medido um pouco diferente
	if (c.prova && c.distanciaOficialM && Math.abs(c.distanciaOficialM - alvoM) < 50) return c.tempoMovimentoSeg
	return melhorTrecho(c.splits, alvoM)
}

export async function montarRecordes(): Promise<Recorde[]> {
	const [relogio, maratonas] = await Promise.all([listarCorridasRelogio(RELOGIO_DESDE_DATA), listarMaratonas()])

	const candidatas = (chave: Recorde['chave']): Marca[] => {
		if (chave === 'maratona') {
			// tempo total da prova, o mesmo da aba Maratonas
			return [
				...maratonas.map(m => ({
					tempoSeg: m.tempoTotalSeg,
					data: m.dataInicioIso.slice(0, 10),
					nome: LOCAIS_MARATONAS[m.stravaId]?.cidade ?? m.nome,
				})),
				...relogio
					.filter(r => r.distanciaMetros > MARATONA_MIN_M)
					.map(r => ({ tempoSeg: r.tempoMovimentoSeg, data: diaLocal(r.dataInicio), nome: r.nome })),
			]
		}
		const doRelogio = relogio.flatMap(r => {
			const tempoSeg = tempoDoRelogio(r, DISTANCIAS[chave])
			return tempoSeg ? [{ tempoSeg, data: diaLocal(r.dataInicio), nome: r.nome }] : []
		})
		return [HISTORICO[chave], ...doRelogio]
	}

	return (Object.keys(DISTANCIAS) as Recorde['chave'][]).flatMap(chave => {
		const [melhor] = candidatas(chave).sort((a, b) => a.tempoSeg - b.tempoSeg)
		if (!melhor) return []
		const distanciaM = DISTANCIAS[chave]
		return [{ chave, distanciaM, ...melhor, paceSeg: melhor.tempoSeg / (distanciaM / 1000) }]
	})
}
