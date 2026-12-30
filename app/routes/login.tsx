import { Form, redirect, useNavigation, useSearchParams } from 'react-router'
import type { Route } from './+types/login'
import { MarcaHorizontal } from '~/components/marca'
import { Button } from '~/components/ui/button'
import { Card } from '~/components/ui/card'
import { Input } from '~/components/ui/input'
import { destinoSeguro, entrar, loginConfigurado, usuarioLogado } from '~/lib/auth.server'

export const meta: Route.MetaFunction = () => [{ title: 'Entrar | Marcioscar' }]

const NAO_CONFIGURADO = 'O login ainda não foi configurado no servidor.'

export async function loader({ request }: Route.LoaderArgs) {
	if (await usuarioLogado(request)) throw redirect('/')
	return { aviso: loginConfigurado() ? null : NAO_CONFIGURADO }
}

export async function action({ request }: Route.ActionArgs) {
	if (!loginConfigurado()) return { erro: NAO_CONFIGURADO }
	const form = await request.formData()
	const email = String(form.get('email') ?? '')
	const senha = String(form.get('senha') ?? '')
	if (!email || !senha) return { erro: 'Informe e-mail e senha.' }
	const r = await entrar(email, senha)
	if ('erro' in r) return r
	return redirect(destinoSeguro(String(form.get('voltar') ?? '')), { headers: { 'Set-Cookie': r.cookie } })
}

export default function Login({ loaderData, actionData }: Route.ComponentProps) {
	const [params] = useSearchParams()
	const enviando = useNavigation().state !== 'idle'
	const erro = actionData?.erro ?? loaderData.aviso
	return (
		<main className='flex min-h-svh items-center justify-center bg-muted/40 p-4'>
			<Card className='w-full max-w-sm gap-6 p-6'>
				<h1 className='flex justify-center'>
					<MarcaHorizontal className='h-10 w-auto' />
					<span className='sr-only'>Entrar no Marcioscar</span>
				</h1>
				<Form method='post' className='flex flex-col gap-4'>
					<input type='hidden' name='voltar' value={params.get('voltar') ?? ''} />
					<div className='flex flex-col gap-1.5'>
						<label htmlFor='email' className='text-sm font-medium'>E-mail</label>
						<Input id='email' name='email' type='email' autoComplete='username' required autoFocus />
					</div>
					<div className='flex flex-col gap-1.5'>
						<label htmlFor='senha' className='text-sm font-medium'>Senha</label>
						<Input id='senha' name='senha' type='password' autoComplete='current-password' required />
					</div>
					{erro ? <p role='alert' className='text-sm text-destructive'>{erro}</p> : null}
					<Button type='submit' disabled={enviando}>{enviando ? 'Entrando…' : 'Entrar'}</Button>
				</Form>
			</Card>
		</main>
	)
}
