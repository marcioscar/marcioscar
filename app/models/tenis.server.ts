import { db } from '../../db.server'
import { chaveDia } from '~/lib/carga-treino'
import { atribuirTenis, lerKm, maisProxima, unirCorridas, type CorridaComTenis } from '~/lib/tenis'

export type TenisComKm = {
	id: string
	nome: string
	kmInicial: number
	/** soma das corridas feitas com ele, sem o km inicial */
	kmCorridas: number
	kmTotal: number
	corridas: number
	padrao: boolean
	aposentado: boolean
}

export type PainelTenis = {
	tenis: TenisComKm[]
	padraoId: string | null
	/** desde quando o padrão atual vale (ISO) */
	padraoDesde: string | null
	/** corridas com tênis, ou marcadas à mão como "sem tênis" */
	corridas: { chaves: string[]; inicio: string; tenisId: string | null; manual: boolean }[]
}

/** Erro de preenchimento, com mensagem para mostrar na tela. */
export class ErroTenis extends Error {}

async function carregar() {
	const [tenis, padroes, escolhas, relogio, strava] = await Promise.all([
		db.tenis.findMany({ orderBy: { createdAt: 'desc' } }),
		db.tenisPadrao.findMany({ orderBy: { desde: 'desc' } }),
		db.corridaTenis.findMany(),
		db.treinoSaude.findMany({ where: { tipo: 'corrida' }, select: { healthId: true, inicio: true, distanciaM: true } }),
		db.corrida.findMany({ select: { stravaId: true, dataInicio: true, distanciaMetros: true } }),
	])
	const corridas = atribuirTenis(
		unirCorridas(relogio, strava),
		padroes,
		new Map(escolhas.map(e => [e.chave, e.tenisId])),
	)
	return { tenis, padroes, corridas }
}

type Dados = Awaited<ReturnType<typeof carregar>>

function montarPainel({ tenis, padroes, corridas }: Dados): PainelTenis {
	const agora = new Date()
	const padrao = padroes.find(p => p.desde <= agora) ?? null
	const soma = new Map<string, { m: number; n: number }>()
	for (const c of corridas) {
		if (!c.tenisId) continue
		const s = soma.get(c.tenisId) ?? { m: 0, n: 0 }
		s.m += c.distanciaM
		s.n += 1
		soma.set(c.tenisId, s)
	}
	const lista = tenis.map(t => {
		const s = soma.get(t.id) ?? { m: 0, n: 0 }
		return {
			id: t.id,
			nome: t.nome,
			kmInicial: t.kmInicial,
			kmCorridas: s.m / 1000,
			kmTotal: t.kmInicial + s.m / 1000,
			corridas: s.n,
			padrao: padrao?.tenisId === t.id,
			aposentado: t.aposentadoEm !== null,
		}
	})
	// padrão primeiro, aposentados no fim
	lista.sort((a, b) => Number(b.padrao) - Number(a.padrao) || Number(a.aposentado) - Number(b.aposentado))
	return {
		tenis: lista,
		padraoId: padrao?.tenisId ?? null,
		padraoDesde: padrao?.tenisId ? padrao.desde.toISOString() : null,
		corridas: corridas
			.filter(c => c.tenisId || c.manual)
			.map(c => ({ chaves: c.chaves, inicio: c.inicio.toISOString(), tenisId: c.tenisId, manual: c.manual })),
	}
}

export async function obterPainelTenis(): Promise<PainelTenis> {
	return montarPainel(await carregar())
}

export type TenisDaCorrida = {
	chave: string
	tenisId: string | null
	manual: boolean
	opcoes: { id: string; nome: string; kmTotal: number; aposentado: boolean }[]
}

/** O tênis de uma corrida e os que dá para escolher (os aposentados só se já for o dela). */
export async function obterTenisDaCorrida(chave: string): Promise<TenisDaCorrida> {
	const painel = await obterPainelTenis()
	const c = painel.corridas.find(x => x.chaves.includes(chave))
	const tenisId = c?.tenisId ?? null
	return {
		chave,
		tenisId,
		manual: c?.manual ?? false,
		opcoes: painel.tenis
			.filter(t => !t.aposentado || t.id === tenisId)
			.map(({ id, nome, kmTotal, aposentado }) => ({ id, nome, kmTotal, aposentado })),
	}
}

// ── Mudanças ────────────────────────────────────────────────────────────────

function lerNome(v: unknown): string {
	const nome = typeof v === 'string' ? v.trim().slice(0, 60) : ''
	if (!nome) throw new ErroTenis('Dê um nome ao tênis.')
	return nome
}

function lerKmInicial(v: unknown): number {
	const km = lerKm(v)
	if (km === null) throw new ErroTenis('Km inicial inválido.')
	return km
}

async function exigirTenis(id: unknown) {
	const t = typeof id === 'string' && /^[0-9a-f]{24}$/i.test(id) ? await db.tenis.findUnique({ where: { id } }) : null
	if (!t) throw new ErroTenis('Tênis não encontrado.')
	return t
}

/** Meia-noite de São Paulo do dia yyyy-MM-dd (hoje, se vazio). */
function lerDesde(v: unknown): Date {
	const hoje = chaveDia(new Date())
	const dia = typeof v === 'string' && v ? v : hoje
	const d = new Date(`${dia}T03:00:00.000Z`)
	if (!/^\d{4}-\d{2}-\d{2}$/.test(dia) || Number.isNaN(d.getTime())) throw new ErroTenis('Data inválida.')
	if (dia > hoje) throw new ErroTenis('A data não pode ser no futuro.')
	return d
}

async function escolher(corridas: CorridaComTenis[], e: Record<string, unknown>) {
	const chave = typeof e.chave === 'string' ? e.chave : ''
	if (!/^([0-9A-Fa-f-]{36}|strava-\d+)$/.test(chave)) throw new ErroTenis('Corrida não identificada.')
	const tenisId = e.tenisId ? (await exigirTenis(e.tenisId)).id : null

	// a corrida pode estar no site só com a chave do Strava: o app manda também o horário
	const inicio = typeof e.inicio === 'string' ? new Date(e.inicio) : null
	const corrida =
		corridas.find(c => c.chaves.includes(chave)) ??
		(inicio && !Number.isNaN(inicio.getTime()) ? maisProxima(corridas, inicio) : null)
	const principal = corrida?.chaves[0] ?? chave

	await db.corridaTenis.upsert({
		where: { chave: principal },
		create: { chave: principal, tenisId },
		update: { tenisId },
	})
	const outras = [...(corrida?.chaves ?? []), chave].filter(k => k !== principal)
	if (outras.length > 0) await db.corridaTenis.deleteMany({ where: { chave: { in: outras } } })
}

/**
 * Uma mudança vinda do site (formulário) ou do app (JSON). `acao`:
 *   criar     { nome, kmInicial?, padrao?, desde? (yyyy-MM-dd, só com padrao) }
 *   editar    { id, nome, kmInicial? }
 *   padrao    { id }  vale das próximas corridas em diante
 *   aposentar | reativar | excluir { id }
 *   escolher  { chave, tenisId (vazio = sem tênis), inicio? }
 */
export async function executarAcaoTenis(e: Record<string, unknown>): Promise<PainelTenis> {
	const agora = new Date()
	switch (e.acao) {
		case 'criar': {
			const nome = lerNome(e.nome)
			const kmInicial = lerKmInicial(e.kmInicial)
			const padrao = e.padrao === true || e.padrao === 'on'
			const desde = padrao ? lerDesde(e.desde) : null
			const novo = await db.tenis.create({ data: { nome, kmInicial } })
			if (desde) {
				// da data escolhida em diante, o padrão passa a ser este
				await db.tenisPadrao.deleteMany({ where: { desde: { gte: desde } } })
				await db.tenisPadrao.create({ data: { tenisId: novo.id, desde } })
			}
			break
		}
		case 'editar': {
			const t = await exigirTenis(e.id)
			await db.tenis.update({ where: { id: t.id }, data: { nome: lerNome(e.nome), kmInicial: lerKmInicial(e.kmInicial) } })
			break
		}
		case 'padrao': {
			const t = await exigirTenis(e.id)
			if (t.aposentadoEm) throw new ErroTenis('Reative o tênis antes de torná-lo o padrão.')
			if ((await obterPainelTenis()).padraoId !== t.id) {
				await db.tenisPadrao.create({ data: { tenisId: t.id, desde: agora } })
			}
			break
		}
		case 'aposentar': {
			const t = await exigirTenis(e.id)
			const eraPadrao = (await obterPainelTenis()).padraoId === t.id
			await db.tenis.update({ where: { id: t.id }, data: { aposentadoEm: agora } })
			if (eraPadrao) await db.tenisPadrao.create({ data: { tenisId: null, desde: agora } })
			break
		}
		case 'reativar': {
			const t = await exigirTenis(e.id)
			await db.tenis.update({ where: { id: t.id }, data: { aposentadoEm: null } })
			break
		}
		case 'excluir': {
			const t = await exigirTenis(e.id)
			const usado = (await carregar()).corridas.some(c => c.tenisId === t.id)
			if (usado || (await db.corridaTenis.count({ where: { tenisId: t.id } })) > 0) {
				throw new ErroTenis('Este tênis já tem corridas: aposente em vez de excluir.')
			}
			await db.tenisPadrao.deleteMany({ where: { tenisId: t.id } })
			await db.tenis.delete({ where: { id: t.id } })
			break
		}
		case 'escolher':
			await escolher((await carregar()).corridas, e)
			break
		default:
			throw new ErroTenis('Ação inválida.')
	}
	return obterPainelTenis()
}
