import type { Route } from './+types/api.tenis'
import { exigirTokenTreino } from '~/lib/token-treino.server'
import { ErroTenis, executarAcaoTenis, obterPainelTenis } from '~/models/tenis.server'

// Tênis e km de cada um, para o app do iPhone.
// Autenticação: `Authorization: Bearer <TREINO_API_TOKEN>`.
//   GET  → { tenis, padraoId, padraoDesde, corridas }
//   POST → { acao, ... } (ver executarAcaoTenis) e devolve o mesmo painel, já atualizado.

const SEM_CACHE = { 'Cache-Control': 'no-store' }

export async function loader({ request }: Route.LoaderArgs) {
	const negado = exigirTokenTreino(request)
	if (negado) return negado
	return Response.json(await obterPainelTenis(), { headers: SEM_CACHE })
}

export async function action({ request }: Route.ActionArgs) {
	const negado = exigirTokenTreino(request)
	if (negado) return negado
	if (request.method !== 'POST') {
		return Response.json({ error: 'Método não permitido.' }, { status: 405, headers: SEM_CACHE })
	}
	const corpo: unknown = await request.json().catch(() => null)
	if (!corpo || typeof corpo !== 'object') {
		return Response.json({ error: 'JSON inválido.' }, { status: 400, headers: SEM_CACHE })
	}
	try {
		return Response.json(await executarAcaoTenis(corpo as Record<string, unknown>), { headers: SEM_CACHE })
	} catch (e) {
		if (e instanceof ErroTenis) return Response.json({ error: e.message }, { status: 400, headers: SEM_CACHE })
		throw e
	}
}
