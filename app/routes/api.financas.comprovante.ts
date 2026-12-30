import type { Route } from './+types/api.financas.comprovante'
import { exigirSessao } from '~/lib/auth.server'
import { uploadReciboAndGetUrl } from '~/models/pocketbase.server'

// Foto do comprovante, enviada pelo app Finanças antes da despesa.
//   POST corpo = JPEG → { url }

const SEM_CACHE = { 'Cache-Control': 'no-store' }
const MAX_BYTES = 8 * 1024 * 1024
const erro = (mensagem: string, status: number) => Response.json({ error: mensagem }, { status, headers: SEM_CACHE })

export const loader = () => erro('Método não permitido.', 405)

export async function action({ request }: Route.ActionArgs) {
	const negado = await exigirSessao(request)
	if (negado) return negado
	if (request.method !== 'POST') return erro('Método não permitido.', 405)
	if (Number(request.headers.get('content-length') ?? 0) > MAX_BYTES) return erro('Foto grande demais.', 413)
	const bytes = Buffer.from(await request.arrayBuffer())
	if (bytes.length > MAX_BYTES) return erro('Foto grande demais.', 413)
	if (bytes[0] !== 0xff || bytes[1] !== 0xd8 || bytes[2] !== 0xff) return erro('Envie uma foto em JPEG.', 400)
	try {
		return Response.json({ url: await uploadReciboAndGetUrl(bytes, `comprovante-${Date.now()}.jpg`) }, { headers: SEM_CACHE })
	} catch (e) {
		console.error('Falha ao guardar comprovante', e)
		return erro('Não foi possível guardar o comprovante.', 502)
	}
}
