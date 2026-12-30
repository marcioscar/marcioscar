import type { Route } from './+types/api.financas'
import { exigirSessao } from '~/lib/auth.server'
import { ErroFinancas, executarAcaoFinancas, obterMesFinancas } from '~/models/financas-app.server'

// Despesas para o app Finanças. Exige a sessão de uma conta do site (não vale o TREINO_API_TOKEN).
//   GET  ?ano=2026&mes=12 → ver obterMesFinancas
//   POST { acao, ... }    → { ok: true } (ver executarAcaoFinancas)

const SEM_CACHE = { 'Cache-Control': 'no-store' }
const erro = (mensagem: string, status: number) => Response.json({ error: mensagem }, { status, headers: SEM_CACHE })

export async function loader({ request }: Route.LoaderArgs) {
	const negado = await exigirSessao(request)
	if (negado) return negado
	const q = new URL(request.url).searchParams
	const ano = Number(q.get('ano'))
	const mes = Number(q.get('mes'))
	if (!Number.isInteger(ano) || ano < 2000 || ano > 2100 || !Number.isInteger(mes) || mes < 1 || mes > 12) {
		return erro('Mês inválido.', 400)
	}
	return Response.json(await obterMesFinancas(ano, mes), { headers: SEM_CACHE })
}

export async function action({ request }: Route.ActionArgs) {
	const negado = await exigirSessao(request)
	if (negado) return negado
	if (request.method !== 'POST') return erro('Método não permitido.', 405)
	const corpo: unknown = await request.json().catch(() => null)
	if (!corpo || typeof corpo !== 'object') return erro('JSON inválido.', 400)
	try {
		await executarAcaoFinancas(corpo as Record<string, unknown>)
		return Response.json({ ok: true }, { headers: SEM_CACHE })
	} catch (e) {
		if (e instanceof ErroFinancas) return erro(e.message, 400)
		console.error('Falha ao gravar despesa pelo app', e)
		return erro('Não foi possível gravar a despesa.', 500)
	}
}
