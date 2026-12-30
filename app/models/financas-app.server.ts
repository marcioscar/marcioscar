import { Prisma } from '@prisma/client'
import { db } from '../../db.server'
import { CONTAS_DESPESA, PESSOAS_DESPESA, isPessoaDespesa } from '~/components/despesas/despesa-options'
import { listarCategoriasDespesa } from '~/models/categorias-despesa.server'
import { atualizarDespesa, criarDespesa, excluirDespesa, listarDespesas } from '~/models/despesas.server'
import { obterResumoSaldoBrassaco } from '~/models/pagamentos-brassaco.server'

// Dados e lançamentos do app Finanças (ios/Financas).

export class ErroFinancas extends Error {}

const ID = /^[0-9a-f]{24}$/
const DIAS_SUGESTOES = 180
const MAX_SUGESTOES = 200

const dia = (d: Date) => d.toISOString().slice(0, 10)

function intervaloMes(ano: number, mes: number) {
	return { inicio: new Date(Date.UTC(ano, mes - 1, 1)), fim: new Date(Date.UTC(ano, mes, 1) - 1) }
}

/** Nomes já usados, do mais recente ao mais antigo, com a categoria da última vez. */
async function listarSugestoes() {
	const recentes = await db.despesas.findMany({
		where: { data: { gte: new Date(Date.now() - DIAS_SUGESTOES * 86_400_000) } },
		select: { nome: true, categoria: true },
		orderBy: { data: 'desc' },
	})
	const vistos = new Map<string, { nome: string; categoria: string }>()
	for (const { nome, categoria } of recentes) {
		const chave = nome.trim().toLowerCase()
		if (chave && !vistos.has(chave)) vistos.set(chave, { nome: nome.trim(), categoria })
		if (vistos.size >= MAX_SUGESTOES) break
	}
	return [...vistos.values()]
}

export async function obterMesFinancas(ano: number, mes: number) {
	const anterior = intervaloMes(ano, mes - 1)
	const [despesas, somaAnterior, brassaco, categorias, sugestoes] = await Promise.all([
		listarDespesas(intervaloMes(ano, mes)),
		db.despesas.aggregate({ where: { data: { gte: anterior.inicio, lte: anterior.fim } }, _sum: { valor: true } }),
		obterResumoSaldoBrassaco(),
		listarCategoriasDespesa(),
		listarSugestoes(),
	])
	return {
		ano,
		mes,
		despesas: despesas.map((d) => ({
			id: d.id,
			nome: d.nome,
			categoria: d.categoria,
			valor: d.valor,
			data: dia(d.data),
			brassaco: d.brassaco,
			comprovante: d.comprovante,
			conta: d.conta,
			pessoa: d.pessoa,
			obs: d.obs,
		})),
		totalMesAnterior: somaAnterior._sum.valor ?? 0,
		saldoBrassaco: brassaco.saldoBrassaco,
		categorias,
		contas: CONTAS_DESPESA,
		pessoas: PESSOAS_DESPESA,
		sugestoes,
	}
}

function lerDespesa(c: Record<string, unknown>) {
	const texto = (campo: string) => (typeof c[campo] === 'string' ? c[campo].trim() : '')
	const id = texto('id')
	if (!ID.test(id)) throw new ErroFinancas('Despesa inválida.')
	const nome = texto('nome')
	const categoria = texto('categoria')
	const conta = texto('conta')
	if (!nome) throw new ErroFinancas('Informe o nome da despesa.')
	if (!categoria) throw new ErroFinancas('Escolha a categoria.')
	if (!conta) throw new ErroFinancas('Escolha a conta.')
	const valor = c.valor
	if (typeof valor !== 'number' || !Number.isFinite(valor) || valor <= 0) {
		throw new ErroFinancas('Informe um valor maior que zero.')
	}
	const data = new Date(`${texto('data')}T00:00:00.000Z`)
	if (Number.isNaN(data.getTime()) || dia(data) !== texto('data')) throw new ErroFinancas('Data inválida.')
	const pessoa = texto('pessoa')
	if (pessoa && !isPessoaDespesa(pessoa)) throw new ErroFinancas('Pessoa inválida.')
	const comprovante = texto('comprovante')
	if (comprovante && !/^https?:\/\//.test(comprovante)) throw new ErroFinancas('Comprovante inválido.')
	return {
		id,
		nome,
		categoria,
		conta,
		valor: Math.round(valor * 100) / 100,
		data,
		pessoa,
		comprovante,
		brassaco: c.brassaco === true,
		obs: texto('obs'),
	}
}

/** { acao: 'criar' | 'editar', ...despesa } ou { acao: 'excluir', id }. */
export async function executarAcaoFinancas(c: Record<string, unknown>): Promise<void> {
	if (c.acao === 'criar') {
		try {
			await criarDespesa(lerDespesa(c))
		} catch (e) {
			// mesmo id: o app repetiu um envio que já tinha chegado
			if (!(e instanceof Prisma.PrismaClientKnownRequestError && e.code === 'P2002')) throw e
		}
		return
	}
	if (c.acao !== 'editar' && c.acao !== 'excluir') throw new ErroFinancas('Ação desconhecida.')
	const id = typeof c.id === 'string' && ID.test(c.id) ? c.id : null
	const atual = id ? await db.despesas.findUnique({ where: { id }, select: { fatura: true } }) : null
	if (!id || !atual) throw new ErroFinancas('Essa despesa não existe mais.')
	if (c.acao === 'excluir') return excluirDespesa(id)
	// a fatura não aparece no app: fica como está
	await atualizarDespesa({ ...lerDespesa(c), fatura: atual.fatura ?? undefined })
}
