import type { Route } from './+types/api.medalha'
import { abrirFoto, ehMedalha } from '~/models/treino-foto.server'

// GET /api/medalha?id=<id>[&mini=1] — a foto da medalha de uma maratona, para a página Maratonas.
// Vale o login do site, sem o token do app: por isso só abre medalhas. As outras fotos continuam só em /api/fotos-treino.

const naoAchou = () => new Response('Medalha não encontrada.', { status: 404, headers: { 'Cache-Control': 'no-store' } })

export async function loader({ request }: Route.LoaderArgs) {
	const q = new URL(request.url).searchParams
	const id = q.get('id') ?? ''
	if (!/^[0-9a-f]{24}$/.test(id) || !(await ehMedalha(id))) return naoAchou()
	try {
		const r = await abrirFoto(id, q.get('mini') === '1')
		if (!r) return naoAchou()
		return new Response(r.body, {
			// trocar a medalha muda o id: dá para guardar no navegador
			headers: { 'Content-Type': 'image/jpeg', 'X-Content-Type-Options': 'nosniff', 'Cache-Control': 'private, max-age=86400' },
		})
	} catch (err) {
		console.error('Falha ao abrir medalha', err)
		return new Response('Não foi possível abrir a medalha.', { status: 502, headers: { 'Cache-Control': 'no-store' } })
	}
}
