import type { Route } from './+types/api.recordes'
import { exigirTokenTreino } from '~/lib/token-treino.server'
import { montarRecordes } from '~/models/recordes.server'

// GET /api/recordes — recordes pessoais (5k, 10k, 15k, meia e maratona), de sempre e dos últimos 12 meses, para o app do iPhone (ios/).
// Autenticação: header `Authorization: Bearer <TREINO_API_TOKEN>`.
export async function loader({ request }: Route.LoaderArgs) {
	const negado = exigirTokenTreino(request)
	if (negado) return negado
	return Response.json(await montarRecordes(), { headers: { 'Cache-Control': 'no-store' } })
}
