import { createCipheriv, createDecipheriv, createHash, randomBytes } from 'node:crypto'
import { createCookie } from 'react-router'
import { db } from '../../db.server'

// Acesso à Belvo pelo servidor MCP dela, com OAuth (PKCE) do próprio site. Só leitura do banco.

const MCP_URL = process.env.BELVO_MCP_URL?.trim() || 'https://panorama-mcp.belvo.com/mcp'
const ESCOPOS = 'openid profile email offline_access'
const TIMEOUT_MS = 45_000

export class ErroBelvo extends Error {}
/** Falta entrar na Belvo, ou o acesso venceu. */
export class BelvoDesconectada extends ErroBelvo {}

// ── cifra dos tokens ──

function chaveCifra(): Buffer {
	const segredo = process.env.SESSION_SECRET?.trim() ?? ''
	if (segredo.length < 32) throw new ErroBelvo('SESSION_SECRET ausente ou curta.')
	return createHash('sha256').update(`belvo:${segredo}`).digest()
}

function cifrar(texto: string): string {
	const iv = randomBytes(12)
	const c = createCipheriv('aes-256-gcm', chaveCifra(), iv)
	const dados = Buffer.concat([c.update(texto, 'utf8'), c.final()])
	return [iv, c.getAuthTag(), dados].map((b) => b.toString('base64url')).join('.')
}

/** null se foi cifrado com outra SESSION_SECRET. */
function decifrar(valor: string | null): string | null {
	if (!valor) return null
	try {
		const [iv, tag, dados] = valor.split('.').map((p) => Buffer.from(p, 'base64url'))
		const d = createDecipheriv('aes-256-gcm', chaveCifra(), iv)
		d.setAuthTag(tag)
		return Buffer.concat([d.update(dados), d.final()]).toString('utf8')
	} catch {
		return null
	}
}

// ── OAuth ──

type Metadados = {
	authorization_endpoint: string
	token_endpoint: string
	registration_endpoint: string
}

const buscar = (url: string, init?: RequestInit) => fetch(url, { ...init, signal: AbortSignal.timeout(TIMEOUT_MS) })

let metadados: Metadados | undefined
async function lerMetadados(): Promise<Metadados> {
	if (metadados) return metadados
	const r = await buscar(new URL('/.well-known/oauth-authorization-server', MCP_URL).href)
	if (!r.ok) throw new ErroBelvo('A Belvo não respondeu. Tente de novo em alguns minutos.')
	return (metadados = (await r.json()) as Metadados)
}

const CAMINHO_RETORNO = '/contas/nubank/retorno'

/** Atrás do proxy o pedido chega em http. */
export function origemDoSite(request: Request): string {
	const url = new URL(request.url)
	const local = url.hostname === 'localhost' || url.hostname === '127.0.0.1'
	return `${local ? url.protocol : 'https:'}//${url.host}`
}

const cookieEntrada = createCookie('__belvo_entrada', {
	httpOnly: true,
	sameSite: 'lax',
	path: CAMINHO_RETORNO,
	secure: process.env.NODE_ENV === 'production',
	maxAge: 600,
})

/** Endereço do login da Belvo e o cookie que confere a volta. */
export async function iniciarConexao(request: Request): Promise<{ url: string; cookie: string }> {
	const origem = origemDoSite(request)
	const m = await lerMetadados()
	const redirectUri = origem + CAMINHO_RETORNO
	const r = await buscar(m.registration_endpoint, {
		method: 'POST',
		headers: { 'Content-Type': 'application/json' },
		body: JSON.stringify({
			client_name: 'Minhas despesas',
			redirect_uris: [redirectUri],
			grant_types: ['authorization_code', 'refresh_token'],
			response_types: ['code'],
			token_endpoint_auth_method: 'none',
		}),
	})
	const cliente = (await r.json().catch(() => null)) as { client_id?: string; client_secret?: string } | null
	if (!r.ok || !cliente?.client_id) throw new ErroBelvo('A Belvo recusou o cadastro do site.')

	const verificador = randomBytes(32).toString('base64url')
	const estado = randomBytes(16).toString('base64url')
	const url = new URL(m.authorization_endpoint)
	url.search = new URLSearchParams({
		response_type: 'code',
		client_id: cliente.client_id,
		redirect_uri: redirectUri,
		scope: ESCOPOS,
		state: estado,
		code_challenge: createHash('sha256').update(verificador).digest('base64url'),
		code_challenge_method: 'S256',
		resource: MCP_URL,
	}).toString()
	const cookie = await cookieEntrada.serialize({
		dados: cifrar(
			JSON.stringify({ estado, verificador, clientId: cliente.client_id, clientSecret: cliente.client_secret ?? null }),
		),
	})
	return { url: url.href, cookie }
}

type Tokens = { access_token?: string; refresh_token?: string; expires_in?: number }

async function pedirToken(campos: Record<string, string>, clientId: string, clientSecret: string | null) {
	const m = await lerMetadados()
	const r = await buscar(m.token_endpoint, {
		method: 'POST',
		headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
		body: new URLSearchParams({
			...campos,
			client_id: clientId,
			...(clientSecret ? { client_secret: clientSecret } : {}),
			resource: MCP_URL,
		}),
	})
	if (r.status >= 500 || r.status === 429) throw new ErroBelvo('A Belvo não respondeu. Tente de novo em alguns minutos.')
	const t = (await r.json().catch(() => null)) as Tokens | null
	if (!r.ok || !t?.access_token) throw new BelvoDesconectada('O acesso à Belvo venceu. Conecte de novo.')
	return {
		accessToken: cifrar(t.access_token),
		// alguns servidores só mandam outro refresh token quando ele muda
		...(t.refresh_token ? { refreshToken: cifrar(t.refresh_token) } : {}),
		expiraEm: new Date(Date.now() + (t.expires_in ?? 3600) * 1000),
	}
}

export async function concluirConexao(request: Request): Promise<string> {
	const url = new URL(request.url)
	const guardado = (await cookieEntrada.parse(request.headers.get('Cookie'))) as { dados?: string } | null
	const texto = decifrar(guardado?.dados ?? null)
	const entrada = texto
		? (JSON.parse(texto) as { estado: string; verificador: string; clientId: string; clientSecret: string | null })
		: null
	const code = url.searchParams.get('code')
	if (!entrada || !code || url.searchParams.get('state') !== entrada.estado) {
		throw new ErroBelvo('A conexão com a Belvo não foi concluída. Tente de novo.')
	}
	const origem = origemDoSite(request)
	const tokens = await pedirToken(
		{
			grant_type: 'authorization_code',
			code,
			redirect_uri: origem + CAMINHO_RETORNO,
			code_verifier: entrada.verificador,
		},
		entrada.clientId,
		entrada.clientSecret,
	)
	const dados = {
		clientId: entrada.clientId,
		clientSecret: entrada.clientSecret ? cifrar(entrada.clientSecret) : null,
		refreshToken: null,
		...tokens,
	}
	await db.conexaoBelvo.upsert({ where: { origem }, create: { origem, ...dados }, update: dados })
	return cookieEntrada.serialize('', { maxAge: 0 })
}

// Um pedido de renovação por vez: o refresh token pode valer uma vez só.
const renovando = new Map<string, Promise<string>>()

async function renovar(origem: string): Promise<string> {
	const c = await db.conexaoBelvo.findUnique({ where: { origem } })
	const refresh = decifrar(c?.refreshToken ?? null)
	if (!c || !refresh) throw new BelvoDesconectada('Conecte o site à Belvo.')
	const tokens = await pedirToken(
		{ grant_type: 'refresh_token', refresh_token: refresh },
		c.clientId,
		decifrar(c.clientSecret),
	)
	await db.conexaoBelvo.update({ where: { origem }, data: tokens })
	return decifrar(tokens.accessToken)!
}

async function lerToken(origem: string, forcar = false): Promise<string> {
	if (!forcar) {
		const c = await db.conexaoBelvo.findUnique({ where: { origem } })
		const atual = decifrar(c?.accessToken ?? null)
		if (!c || !atual) throw new BelvoDesconectada('Conecte o site à Belvo.')
		if (c.expiraEm && c.expiraEm.getTime() > Date.now() + 60_000) return atual
	}
	let p = renovando.get(origem)
	if (!p) {
		p = renovar(origem).finally(() => renovando.delete(origem))
		renovando.set(origem, p)
	}
	return p
}

// ── MCP ──

type RespostaRpc = {
	id?: number
	error?: { message?: string }
	result?: { isError?: boolean; structuredContent?: unknown; content?: { type: string; text?: string }[] }
}

/** A resposta vem em JSON ou em eventos (SSE). */
function lerRpc(corpo: string, tipo: string, id: number): RespostaRpc | null {
	const partes = tipo.includes('text/event-stream')
		? corpo.split(/\r?\n\r?\n/).map((ev) =>
				ev
					.split(/\r?\n/)
					.filter((l) => l.startsWith('data:'))
					.map((l) => l.slice(5).trimStart())
					.join('\n'),
			)
		: [corpo]
	for (const p of partes) {
		if (!p) continue
		try {
			const msg = JSON.parse(p) as RespostaRpc
			if (msg.id === id) return msg
		} catch {
			// evento que não é resposta
		}
	}
	return null
}

/** Uma sessão MCP por uso; `chamar` executa uma ferramenta e devolve o JSON dela. */
export async function abrirBelvo(origem: string) {
	let token = await lerToken(origem)
	let sessao: string | null = null
	let versao = '2025-06-18'
	let proximoId = 1

	async function enviar(corpo: Record<string, unknown>, timeout = TIMEOUT_MS): Promise<Response> {
		const mandar = () =>
			fetch(MCP_URL, {
				method: 'POST',
				signal: AbortSignal.timeout(timeout),
				headers: {
					'Content-Type': 'application/json',
					Accept: 'application/json, text/event-stream',
					Authorization: `Bearer ${token}`,
					'MCP-Protocol-Version': versao,
					...(sessao ? { 'Mcp-Session-Id': sessao } : {}),
				},
				body: JSON.stringify({ jsonrpc: '2.0', ...corpo }),
			})
		let r = await mandar()
		if (r.status === 401) {
			token = await lerToken(origem, true)
			r = await mandar()
		}
		if (r.status === 401) throw new BelvoDesconectada('O acesso à Belvo venceu. Conecte de novo.')
		if (!r.ok) throw new ErroBelvo(`A Belvo respondeu com erro ${r.status}. Tente de novo em alguns minutos.`)
		return r
	}

	async function rpc(method: string, params: unknown, timeout?: number) {
		const id = proximoId++
		const r = await enviar({ id, method, params }, timeout)
		sessao = r.headers.get('mcp-session-id') ?? sessao
		const msg = lerRpc(await r.text(), r.headers.get('content-type') ?? '', id)
		if (!msg || msg.error) throw new ErroBelvo(msg?.error?.message ?? 'Resposta inesperada da Belvo.')
		return msg.result
	}

	const inicio = (await rpc('initialize', {
		protocolVersion: versao,
		capabilities: {},
		clientInfo: { name: 'despesas', version: '1.0.0' },
	})) as { protocolVersion?: string } | undefined
	versao = inicio?.protocolVersion ?? versao
	await (await enviar({ method: 'notifications/initialized' })).body?.cancel()

	return async function chamar<T>(name: string, args: Record<string, unknown>, timeout?: number): Promise<T> {
		const res = await rpc('tools/call', { name, arguments: args }, timeout)
		const texto = res?.content?.find((c) => c.type === 'text')?.text ?? ''
		if (res?.isError) throw new ErroBelvo(texto || 'A Belvo não conseguiu responder.')
		if (res?.structuredContent) return res.structuredContent as T
		try {
			return JSON.parse(texto) as T
		} catch {
			throw new ErroBelvo('Resposta inesperada da Belvo.')
		}
	}
}
