import { useEffect, useState } from 'react'
import { Form, Link, redirect, useFetcher, useNavigation, useRevalidator, useSubmit } from 'react-router'
import { toast } from 'sonner'
import type { Route } from './+types/contas.banco'
import { CONTAS_DESPESA, PESSOA_PADRAO, PESSOAS_DESPESA } from '~/components/despesas/despesa-options'
import { Button } from '~/components/ui/button'
import { Checkbox } from '~/components/ui/checkbox'
import { Input } from '~/components/ui/input'
import { BelvoDesconectada, ErroBelvo, iniciarConexao, origemDoSite } from '~/lib/belvo.server'
import {
	atualizarNoBanco,
	confirmarCompra,
	desfazerPulo,
	marcarJaLancadas,
	obterFatura,
	pularCompra,
	situacaoAtualizacao,
	type ItemFatura,
} from '~/models/banco.server'

export function meta() {
	return [{ title: 'Lançamentos do banco' }]
}

export async function loader({ request }: Route.LoaderArgs) {
	const origem = origemDoSite(request)
	const params = new URL(request.url).searchParams
	const comum = { falhou: params.has('falhou'), atualizacao: situacaoAtualizacao(origem) }
	try {
		return { ...comum, conectada: true, erro: null, dados: await obterFatura(origem, params.get('conta'), params.get('fatura')) }
	} catch (e) {
		if (!(e instanceof ErroBelvo)) console.error('Lançamentos do banco falharam:', e)
		return {
			...comum,
			conectada: !(e instanceof BelvoDesconectada),
			erro: e instanceof ErroBelvo ? e.message : 'Não foi possível buscar os lançamentos agora.',
			dados: null,
		}
	}
}

export async function action({ request }: Route.ActionArgs) {
	const origem = origemDoSite(request)
	const form = await request.formData()
	const texto = (campo: string) => String(form.get(campo) ?? '').trim()
	const tela = { origem, conta: texto('banco'), fatura: texto('fatura') }
	try {
		switch (texto('intent')) {
			case 'conectar': {
				const { url, cookie } = await iniciarConexao(request)
				return redirect(url, { headers: { 'Set-Cookie': cookie } })
			}
			case 'atualizar':
				atualizarNoBanco(origem, tela.conta)
				return { ok: true, message: 'Consultando o banco. Pode levar alguns minutos.' }
			case 'ja-lancadas': {
				const n = await marcarJaLancadas(tela)
				return { ok: true, message: `${n} marcadas como já lançadas.` }
			}
			case 'pular':
				await pularCompra(tela, texto('chave'))
				return { ok: true, message: null }
			case 'desfazer':
				await desfazerPulo(texto('chave'))
				return { ok: true, message: null }
			case 'confirmar': {
				const dia = texto('data')
				const data = new Date(`${dia}T00:00:00.000Z`)
				if (Number.isNaN(data.getTime()) || data.toISOString().slice(0, 10) !== dia) {
					return { ok: false, message: 'Data inválida.' }
				}
				await confirmarCompra(tela, {
					chave: texto('chave'),
					conta: texto('conta'),
					nome: texto('nome'),
					categoria: texto('categoria'),
					data,
					pessoa: texto('pessoa'),
					brassaco: form.get('brassaco') === 'on',
				})
				return { ok: true, message: null }
			}
		}
		return { ok: false, message: 'Ação desconhecida.' }
	} catch (e) {
		if (!(e instanceof ErroBelvo)) console.error('Ação nos lançamentos do banco falhou:', e)
		return { ok: false, message: e instanceof Error ? e.message : 'Algo deu errado.' }
	}
}

const moeda = (v: number) => v.toLocaleString('pt-BR', { style: 'currency', currency: 'BRL' })
const diaMes = (d: string) => d.slice(0, 10).split('-').reverse().join('/')
const nomeFatura = (f: string) =>
	new Date(`${f}-01T00:00:00Z`).toLocaleString('pt-BR', { month: 'long', year: 'numeric', timeZone: 'UTC' })
const soma = (itens: { valor: number }[]) => itens.reduce((s, i) => s + i.valor, 0)

const SELECT = 'h-9 w-full rounded-md border border-input bg-background px-2 text-sm'

function useAviso(data: { ok: boolean; message: string | null } | undefined) {
	useEffect(() => {
		if (!data?.message) return
		if (data.ok) toast.success(data.message)
		else toast.error(data.message)
	}, [data])
}

type TelaIds = { banco: string; fatura: string }

function CamposTela({ tela }: { tela: TelaIds }) {
	return (
		<>
			<input type='hidden' name='banco' value={tela.banco} />
			<input type='hidden' name='fatura' value={tela.fatura} />
		</>
	)
}

function Pendente({ item, categorias, tela }: { item: ItemFatura; categorias: string[]; tela: TelaIds }) {
	const fetcher = useFetcher<typeof action>()
	useAviso(fetcher.data as { ok: boolean; message: string | null } | undefined)
	const [categoria, setCategoria] = useState(item.categoria)
	const [brassaco, setBrassaco] = useState(false)
	const ocupado = fetcher.state !== 'idle'

	return (
		<li className='px-4 py-3'>
			<fetcher.Form method='post' className='grid gap-3'>
				<CamposTela tela={tela} />
				<input type='hidden' name='chave' value={item.chave} />
				{brassaco && <input type='hidden' name='brassaco' value='on' />}
				<div className='flex items-start justify-between gap-3'>
					<Input name='nome' aria-label='Nome' defaultValue={item.nome} required className='max-w-sm font-medium' />
					<div className='text-right'>
						<p className='font-semibold tabular-nums'>{moeda(item.valor)}</p>
						<p className='text-xs text-muted-foreground'>compra em {diaMes(item.compra)}</p>
					</div>
				</div>
				{item.parecida && (
					<p className='text-xs text-alerta'>
						{item.parecida.certa ? 'Parece já lançada' : 'Mesmo valor de uma despesa do site'}: {item.parecida.nome}, em {diaMes(item.parecida.data)}
					</p>
				)}
				<div className='grid grid-cols-2 gap-3 sm:grid-cols-5'>
					<label className='grid gap-1 text-xs text-muted-foreground'>
						<span>
							Categoria
							{categoria === item.categoria && item.origemCategoria === 'ia' && ' (sugestão da IA)'}
							{categoria === item.categoria && item.origemCategoria === 'historico' && ' (da última vez)'}
						</span>
						<select
							name='categoria'
							required
							value={categoria}
							onChange={(e) => setCategoria(e.target.value)}
							className={`${SELECT} text-foreground`}>
							<option value=''>Escolha</option>
							{categorias.map((c) => (
								<option key={c}>{c}</option>
							))}
						</select>
					</label>
					<label className='grid gap-1 text-xs text-muted-foreground'>
						Lançar em
						<Input type='date' name='data' defaultValue={item.data} required className='text-foreground' />
					</label>
					<label className='grid gap-1 text-xs text-muted-foreground'>
						Conta
						<select name='conta' required defaultValue={item.conta} className={`${SELECT} text-foreground`}>
							<option value=''>Escolha</option>
							{CONTAS_DESPESA.map((c) => (
								<option key={c}>{c}</option>
							))}
						</select>
					</label>
					<label className='grid gap-1 text-xs text-muted-foreground'>
						Quem fez
						<select name='pessoa' defaultValue={PESSOAS_DESPESA.find((p) => item.conta.endsWith(` ${p}`)) ?? PESSOA_PADRAO} className={`${SELECT} text-foreground`}>
							{PESSOAS_DESPESA.map((p) => (
								<option key={p}>{p}</option>
							))}
						</select>
					</label>
					<label className='flex items-end gap-2 pb-2 text-sm'>
						<Checkbox checked={brassaco} onCheckedChange={(v) => setBrassaco(v === true)} />
						Brassaco
					</label>
				</div>
				<div className='flex justify-end gap-2'>
					<Button type='submit' name='intent' value='pular' variant='outline' formNoValidate disabled={ocupado}>
						Pular
					</Button>
					<Button type='submit' name='intent' value='confirmar' disabled={ocupado}>
						{ocupado ? 'Salvando…' : 'Confirmar'}
					</Button>
				</div>
			</fetcher.Form>
		</li>
	)
}

function Tratada({ item }: { item: ItemFatura }) {
	const fetcher = useFetcher<typeof action>()
	return (
		<li className='flex items-center justify-between gap-3 px-4 py-2 text-sm'>
			<span className='min-w-0 truncate'>
				{item.nome} <span className='text-muted-foreground'>· {diaMes(item.compra)}</span>
			</span>
			<span className='flex shrink-0 items-center gap-3'>
				{item.situacao === 'pulada' && (
					<fetcher.Form method='post'>
						<input type='hidden' name='chave' value={item.chave} />
						<Button type='submit' name='intent' value='desfazer' variant='outline' size='sm' disabled={fetcher.state !== 'idle'}>
							Trazer de volta
						</Button>
					</fetcher.Form>
				)}
				<span className='tabular-nums'>{moeda(item.valor)}</span>
			</span>
		</li>
	)
}

function Cartao({ titulo, valor, nota }: { titulo: string; valor: string; nota: string }) {
	return (
		<div className='rounded-2xl border border-border bg-card px-4 py-3.5'>
			<p className='text-xs text-muted-foreground'>{titulo}</p>
			<p className='mt-1 text-xl font-bold tabular-nums'>{valor}</p>
			<p className='mt-0.5 text-xs text-muted-foreground'>{nota}</p>
		</div>
	)
}

export default function LancamentosBanco({ loaderData }: Route.ComponentProps) {
	const { conectada, erro, falhou, dados, atualizacao } = loaderData
	const acao = useFetcher<typeof action>()
	useAviso(acao.data as { ok: boolean; message: string | null } | undefined)
	const submit = useSubmit()
	const navegando = useNavigation().state !== 'idle'
	const { revalidate, state } = useRevalidator()

	useEffect(() => {
		if (!atualizacao.rodando || state !== 'idle') return
		const t = setTimeout(revalidate, 5000)
		return () => clearTimeout(t)
	}, [atualizacao, revalidate, state])

	const tela = { banco: dados?.conta.id ?? '', fatura: dados?.fatura ?? '' }
	const itens = dados?.itens ?? []
	const pendentes = itens.filter((i) => i.situacao === 'pendente')
	const lancadas = itens.filter((i) => i.situacao === 'lancada')
	const puladas = itens.filter((i) => i.situacao === 'pulada')
	const repetidas = pendentes.filter((i) => i.parecida?.certa).length

	return (
		<main className='grid w-full min-w-0 gap-4'>
			<div className='flex flex-wrap items-center justify-between gap-2'>
				<div>
					<Link to='/contas' className='text-sm text-muted-foreground hover:underline'>
						← Despesas
					</Link>
					<h1 className='text-2xl font-bold'>Lançamentos do banco</h1>
				</div>
				{dados && (
					<div className='flex flex-wrap items-center gap-2'>
						<Form method='get'>
							<input type='hidden' name='conta' value={dados.conta.id} />
							<select
								name='fatura'
								aria-label={dados.conta.corrente ? 'Mês' : 'Fatura'}
								value={dados.fatura ?? ''}
								disabled={navegando}
								onChange={(e) => submit(e.currentTarget.form)}
								className={SELECT}>
								{dados.faturas.map((f) => (
									<option key={f} value={f}>
										{nomeFatura(f)}
										{f === dados.atual ? ' (atual)' : dados.atual && f > dados.atual ? ' (futura)' : ''}
									</option>
								))}
							</select>
						</Form>
						<acao.Form method='post'>
							<CamposTela tela={tela} />
							<Button type='submit' name='intent' value='atualizar' variant='outline' disabled={atualizacao.rodando || acao.state !== 'idle'}>
								{atualizacao.rodando ? 'Consultando o banco…' : 'Atualizar do banco'}
							</Button>
						</acao.Form>
					</div>
				)}
			</div>

			{falhou && <p className='text-sm text-destructive'>A conexão com a Belvo não foi concluída. Tente de novo.</p>}

			{!dados && (
				<section className='grid justify-items-start gap-3 rounded-2xl border bg-card p-5'>
					<p>{erro}</p>
					{conectada ? (
						<Button type='button' variant='outline' onClick={() => revalidate()} disabled={state !== 'idle'}>
							Tentar de novo
						</Button>
					) : (
						<acao.Form method='post'>
							<Button type='submit' name='intent' value='conectar' disabled={acao.state !== 'idle'}>
								{acao.state !== 'idle' ? 'Abrindo…' : 'Entrar na Belvo'}
							</Button>
						</acao.Form>
					)}
				</section>
			)}

			{dados && (
				<>
					<nav aria-label='Contas' className='flex flex-wrap gap-2'>
						{dados.contas.map((c) => (
							<Link
								key={c.id}
								to={`?conta=${c.id}`}
								aria-current={c.id === dados.conta.id ? 'page' : undefined}
								className='rounded-full border px-3 py-1.5 text-sm hover:bg-accent aria-[current=page]:border-foreground aria-[current=page]:bg-accent aria-[current=page]:font-medium'>
								{c.nome}
							</Link>
						))}
						{navegando && <span className='self-center text-sm text-muted-foreground'>Buscando…</span>}
					</nav>
					<p className='text-xs text-muted-foreground'>
						{dados.sincronizadoEm &&
							`Dados do banco de ${new Date(dados.sincronizadoEm).toLocaleString('pt-BR', { dateStyle: 'short', timeStyle: 'short', timeZone: 'America/Sao_Paulo' })}. `}
						{atualizacao.mensagem}
						{!dados.conexaoValida && ' O acesso ao banco venceu: reconecte pelo painel da Belvo.'}
					</p>
					<section className='grid grid-cols-2 gap-3 lg:grid-cols-4'>
						<Cartao
							titulo={
								dados.valorFatura != null
									? 'Valor da fatura'
									: dados.fatura && dados.atual && dados.fatura > dados.atual
										? 'Parcelas já previstas'
										: dados.conta.corrente
											? 'Saídas do mês'
											: dados.fatura && dados.atual && dados.fatura < dados.atual
												? 'Total da fatura'
												: 'Fatura aberta até agora'
							}
							valor={moeda(dados.valorFatura ?? soma(itens) - soma(dados.estornos))}
							nota={`${itens.length} lançamentos`}
						/>
						<Cartao titulo='No site' valor={moeda(soma(lancadas))} nota={`${lancadas.length} lançadas`} />
						<Cartao titulo='Puladas' valor={moeda(soma(puladas))} nota={`${puladas.length} de fora`} />
						<Cartao titulo='Falta conferir' valor={moeda(soma(pendentes))} nota={`${pendentes.length} pendentes`} />
					</section>
					{dados.estornos.length > 0 && (
						<p className='text-sm text-muted-foreground'>
							Estornos e créditos nesta fatura (não são lançados):{' '}
							{dados.estornos.map((e) => `${e.nome} ${moeda(e.valor)}`).join(', ')}
						</p>
					)}

					{dados.ignoradas.length > 0 && (
						<p className='text-sm text-muted-foreground'>
							Fora da lista, por não ser gasto novo (fatura de cartão ou aplicação):{' '}
							{dados.ignoradas.map((e) => `${e.nome} ${moeda(e.valor)}`).join(', ')}
						</p>
					)}

					<section className='min-w-0 rounded-md border'>
						<div className='flex flex-wrap items-center justify-between gap-2 border-b px-4 py-3'>
							<h2 className='text-lg font-semibold'>Falta conferir</h2>
							{repetidas > 0 && (
								<acao.Form method='post'>
									<CamposTela tela={tela} />
									<Button type='submit' name='intent' value='ja-lancadas' variant='outline' disabled={acao.state !== 'idle'}>
										Marcar {repetidas} como já lançadas
									</Button>
								</acao.Form>
							)}
						</div>
						{pendentes.length === 0 ? (
							<p className='px-4 py-6 text-sm text-muted-foreground'>Nada pendente neste mês.</p>
						) : (
							<ul className='divide-y'>
								{pendentes.map((i) => (
									<Pendente key={i.chave} item={i} categorias={dados.categorias} tela={tela} />
								))}
							</ul>
						)}
					</section>

					{[
						{ titulo: 'Puladas', lista: puladas },
						{ titulo: 'Já no site', lista: lancadas },
					].map(
						({ titulo, lista }) =>
							lista.length > 0 && (
								<details key={titulo} className='rounded-md border'>
									<summary className='cursor-pointer px-4 py-3 text-sm font-medium'>
										{titulo} ({lista.length})
									</summary>
									<ul className='divide-y border-t'>
										{lista.map((i) => (
											<Tratada key={i.chave} item={i} />
										))}
									</ul>
								</details>
							),
					)}
				</>
			)}
		</main>
	)
}
