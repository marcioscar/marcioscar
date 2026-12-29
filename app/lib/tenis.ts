import { FOLGA_MESMA_ATIVIDADE_MS } from '~/lib/fonte-dados'

// Contas do controle de km dos tênis (sem banco, para dar para testar).

export type CorridaParaTenis = {
	/** identificações da mesma corrida: healthId do relógio e/ou "strava-<id>" */
	chaves: string[]
	inicio: Date
	distanciaM: number
}

export type CorridaComTenis = CorridaParaTenis & {
	tenisId: string | null
	/** escolhido à mão nesta corrida (senão, veio do padrão) */
	manual: boolean
}

/** Junta relógio e Strava sem contar duas vezes a mesma corrida (começo a até 15 min). */
export function unirCorridas(
	relogio: { healthId: string; inicio: Date; distanciaM: number | null }[],
	strava: { stravaId: number; dataInicio: Date; distanciaMetros: number }[],
): CorridaParaTenis[] {
	const doRelogio = relogio
		.map(r => ({ chaves: [r.healthId], inicio: r.inicio, distanciaM: r.distanciaM ?? 0 }))
		.sort((a, b) => a.inicio.getTime() - b.inicio.getTime())
	const soStrava: CorridaParaTenis[] = []
	for (const s of strava) {
		const chave = `strava-${s.stravaId}`
		const par = maisProxima(doRelogio, s.dataInicio)
		if (par) {
			par.chaves.push(chave)
			if (par.distanciaM <= 0) par.distanciaM = s.distanciaMetros
		} else {
			soStrava.push({ chaves: [chave], inicio: s.dataInicio, distanciaM: s.distanciaMetros })
		}
	}
	return [...doRelogio, ...soStrava].sort((a, b) => a.inicio.getTime() - b.inicio.getTime())
}

/** A corrida que começou mais perto de `inicio`, com no máximo 15 min de diferença. */
export function maisProxima<T extends { inicio: Date }>(corridas: T[], inicio: Date): T | null {
	let melhor: T | null = null
	let menor = FOLGA_MESMA_ATIVIDADE_MS
	for (const c of corridas) {
		const dif = Math.abs(c.inicio.getTime() - inicio.getTime())
		if (dif <= menor) {
			melhor = c
			menor = dif
		}
	}
	return melhor
}

export function atribuirTenis(
	corridas: CorridaParaTenis[],
	padroes: { tenisId: string | null; desde: Date }[],
	escolhas: Map<string, string | null>,
): CorridaComTenis[] {
	const recentes = [...padroes].sort((a, b) => b.desde.getTime() - a.desde.getTime())
	return corridas.map(c => {
		const chave = c.chaves.find(k => escolhas.has(k))
		if (chave !== undefined) return { ...c, tenisId: escolhas.get(chave) ?? null, manual: true }
		return { ...c, tenisId: recentes.find(p => p.desde <= c.inicio)?.tenisId ?? null, manual: false }
	})
}

/** "120", "120,5" ou 120.5 → número; null se não for um km válido. */
export function lerKm(v: unknown): number | null {
	const texto = String(v ?? '').trim().replace(',', '.')
	if (!texto) return 0
	const n = Number(texto)
	return Number.isFinite(n) && n >= 0 && n <= 10000 ? n : null
}

export const formatarKm = (km: number) =>
	km.toLocaleString('pt-BR', { minimumFractionDigits: 1, maximumFractionDigits: 1 })
