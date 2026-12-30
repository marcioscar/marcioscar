import type { Route } from './+types/belvo-cliente'
import { documentoCliente } from '~/lib/belvo.server'

/** Aberto de propósito: só diz o endereço do site e para onde a Belvo devolve o login. */
export function loader({ request }: Route.LoaderArgs) {
	return Response.json(documentoCliente(request))
}
