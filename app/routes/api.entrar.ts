import type { Route } from './+types/api.entrar'
import { entrarPeloApp, loginConfigurado } from '~/lib/auth.server'

// Entrada do app Finanças (rota aberta, como /login).
//   POST { email, senha } → { token }

const SEM_CACHE = { 'Cache-Control': 'no-store' }
const erro = (mensagem: string, status: number) => Response.json({ error: mensagem }, { status, headers: SEM_CACHE })

export const loader = () => erro('Método não permitido.', 405)

export async function action({ request }: Route.ActionArgs) {
	if (request.method !== 'POST') return erro('Método não permitido.', 405)
	if (!loginConfigurado()) return erro('O login ainda não foi configurado no servidor.', 503)
	const corpo = (await request.json().catch(() => null)) as { email?: unknown; senha?: unknown } | null
	if (typeof corpo?.email !== 'string' || typeof corpo.senha !== 'string' || !corpo.email || !corpo.senha) {
		return erro('Informe e-mail e senha.', 400)
	}
	const r = await entrarPeloApp(corpo.email, corpo.senha)
	return 'erro' in r ? erro(r.erro, 401) : Response.json(r, { headers: SEM_CACHE })
}
