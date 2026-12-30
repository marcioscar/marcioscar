import { redirect } from 'react-router'
import type { Route } from './+types/contas.nubank.retorno'
import { concluirConexao, ErroBelvo, origemDoSite } from '~/lib/belvo.server'
import { esquecerExtrato } from '~/models/nubank.server'

/** Volta do login da Belvo. */
export async function loader({ request }: Route.LoaderArgs) {
	try {
		const cookie = await concluirConexao(request)
		esquecerExtrato(origemDoSite(request))
		return redirect('/contas/nubank', { headers: { 'Set-Cookie': cookie } })
	} catch (e) {
		if (!(e instanceof ErroBelvo)) console.error('Conexão com a Belvo falhou:', e)
		return redirect('/contas/nubank?falhou=1')
	}
}
