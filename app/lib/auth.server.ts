import { createHash, scryptSync, timingSafeEqual } from 'node:crypto'
import { createCookieSessionStorage, redirect, type Session, type SessionStorage } from 'react-router'
import { exigirTokenTreino } from '~/lib/token-treino.server'
import { db } from '../../db.server'

// Login do site. As contas ficam em `Usuario` e são criadas (ou têm a senha trocada)
// no computador, com `npm run criar-acesso`: não existe cadastro pela internet.

/** Renovada a cada visita (loader do root). */
const SESSAO_SEGUNDOS = 60 * 60 * 24 * 30

export type UsuarioLogado = { email: string; nome: string }

const COOKIE = '__sessao_marcioscar'

let storage: SessionStorage | undefined

/** Sem a variável ninguém entra, mas o app do iPhone (que usa token) segue funcionando. */
export function loginConfigurado(): boolean {
	return (process.env.SESSION_SECRET?.trim().length ?? 0) >= 32
}

function sessoes(): SessionStorage {
	if (!loginConfigurado()) throw new Error('SESSION_SECRET ausente ou com menos de 32 caracteres.')
	return (storage ??= createCookieSessionStorage({
		cookie: {
			name: COOKIE,
			httpOnly: true,
			sameSite: 'lax',
			path: '/',
			secure: process.env.NODE_ENV === 'production',
			secrets: [process.env.SESSION_SECRET!.trim()],
			maxAge: SESSAO_SEGUNDOS,
		},
	}))
}

/** "salt:hash" em hex (scrypt), igual ao scripts/criar-acesso.mjs. */
function verificarSenha(senha: string, senhaHash: string): boolean {
	const [salt, hash] = senhaHash.split(':')
	if (!salt || !hash) return false
	const calculado = scryptSync(senha, salt, 64)
	const esperado = Buffer.from(hash, 'hex')
	return calculado.length === esperado.length && timingSafeEqual(calculado, esperado)
}

/** Vai na sessão: trocar a senha derruba as sessões abertas. */
const marcaDaSenha = (senhaHash: string) => createHash('sha256').update(senhaHash).digest('hex').slice(0, 16)

// Tentativas erradas por e-mail, em memória (um servidor só).
const MAX_ERROS = 10
const JANELA_MS = 15 * 60_000
const erros = new Map<string, { n: number; ate: number }>()

function bloqueado(email: string): boolean {
	const e = erros.get(email)
	if (e && e.ate < Date.now()) erros.delete(email)
	return (erros.get(email)?.n ?? 0) >= MAX_ERROS
}

function registrarErro(email: string) {
	if (erros.size > 1000) for (const [k, v] of erros) if (v.ate < Date.now()) erros.delete(k)
	erros.set(email, { n: (erros.get(email)?.n ?? 0) + 1, ate: Date.now() + JANELA_MS })
}

/** Confere a senha e devolve o Set-Cookie da sessão, ou a mensagem de erro. */
export async function entrar(emailDigitado: string, senha: string): Promise<{ cookie: string } | { erro: string }> {
	const email = emailDigitado.trim().toLowerCase()
	if (bloqueado(email)) return { erro: 'Muitas tentativas. Espere 15 minutos e tente de novo.' }
	const u = await db.usuario.findUnique({ where: { email } })
	if (!u || !verificarSenha(senha, u.senhaHash)) {
		registrarErro(email)
		return { erro: 'E-mail ou senha incorretos.' }
	}
	erros.delete(email)
	const s = await sessoes().getSession()
	s.set('email', u.email)
	s.set('senha', marcaDaSenha(u.senhaHash))
	return { cookie: await sessoes().commitSession(s) }
}

/**
 * Entrada do app Finanças: devolve a sessão assinada, que ele guarda no Keychain e manda em
 * `Authorization: Bearer`. Não vence sozinha; trocar a senha (npm run criar-acesso) derruba.
 */
export async function entrarPeloApp(email: string, senha: string): Promise<{ token: string } | { erro: string }> {
	const r = await entrar(email, senha)
	if ('erro' in r) return r
	return { token: r.cookie.slice(COOKIE.length + 1).split(';')[0] }
}

/** Do cookie (navegador) ou do Bearer (app Finanças). */
async function lerSessao(request: Request): Promise<Session> {
	const doApp = /^Bearer\s+([^\s;,]+)$/i.exec(request.headers.get('Authorization') ?? '')?.[1]
	return sessoes().getSession(doApp ? `${COOKIE}=${doApp}` : request.headers.get('Cookie'))
}

export async function usuarioLogado(request: Request): Promise<UsuarioLogado | null> {
	if (!loginConfigurado()) return null
	const s = await lerSessao(request)
	const email = s.get('email')
	if (typeof email !== 'string' || !email) return null
	const u = await db.usuario.findUnique({ where: { email } })
	if (!u || s.get('senha') !== marcaDaSenha(u.senhaHash)) return null
	return { email: u.email, nome: u.nome }
}

export async function renovarSessao(request: Request): Promise<string> {
	return sessoes().commitSession(await sessoes().getSession(request.headers.get('Cookie')))
}

export async function sair(request: Request) {
	return redirect('/login', {
		headers: { 'Set-Cookie': await sessoes().destroySession(await sessoes().getSession(request.headers.get('Cookie'))) },
	})
}

/** Só caminho interno: evita mandar para outro site depois do login. */
export function destinoSeguro(valor: string | null | undefined): string {
	if (!valor || !valor.startsWith('/')) return '/'
	const base = 'http://interno'
	const url = URL.canParse(valor, base) ? new URL(valor, base) : null
	return url?.origin === base && url.pathname !== '/login' ? url.pathname + url.search : '/'
}

/**
 * Para as rotas de /api que o token do app de corrida NÃO pode abrir (finanças): o portão deixa
 * esse token entrar em /api/*, então a própria rota precisa chamar isto.
 */
export async function exigirSessao(request: Request): Promise<Response | null> {
	if (await usuarioLogado(request)) return null
	return Response.json({ error: 'Entre de novo.' }, { status: 401, headers: { 'Cache-Control': 'no-store' } })
}

/**
 * O portão, chamado pelo middleware do root em TODO pedido (páginas, `.data`, formulários e APIs).
 * Rota nova já nasce fechada. Em /api/* também entra o app do iPhone, com o TREINO_API_TOKEN.
 */
export async function exigirLogin(request: Request): Promise<Response | null> {
	const url = new URL(request.url)
	const abertas = ['/login', '/robots.txt', '/api/entrar', '/belvo-cliente.json']
	if (abertas.includes(url.pathname)) return null
	const ehApi = url.pathname.startsWith('/api/')
	const semToken = ehApi ? exigirTokenTreino(request) : null
	if (ehApi && !semToken) return null
	if (await usuarioLogado(request)) return null
	if (semToken) return semToken // 401 em JSON: é o que o app e os fetch do site esperam
	const destino = request.method === 'GET' ? destinoSeguro(url.pathname + url.search) : '/'
	throw redirect(destino === '/' ? '/login' : `/login?voltar=${encodeURIComponent(destino)}`)
}
