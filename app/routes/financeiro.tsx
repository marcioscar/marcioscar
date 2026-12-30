import { useMemo } from "react";
import { Form, Link, useLoaderData, useSubmit } from "react-router";
import { Bar, BarChart, Cell, XAxis } from "recharts";
import { CreditCard, Landmark, Receipt, TrendingDown, TrendingUp, type LucideIcon } from "lucide-react";
import type { Route } from "./+types/financeiro";
import {
	Card,
	CardContent,
	CardDescription,
	CardHeader,
	CardTitle,
} from "~/components/ui/card";
import {
	ChartContainer,
	ChartTooltip,
	ChartTooltipContent,
	type ChartConfig,
} from "~/components/ui/chart";
import {
	obterResumoDashboardBrassaco,
	obterResumoDespesasPorCategoriaNoPeriodo,
	obterResumoDespesasPorContaNoPeriodo,
	obterResumoDespesasPorPeriodo,
	obterCategoriasPorUltimosMeses,
	obterResumoDespesasPorPessoaNoPeriodo,
	type CategoriasMesItem,
	type CategoriaComDespesas,
	type ResumoPessoaPeriodo,
} from "~/models/dashboard.server";
import {
	COR_PESSOA,
	CONTAS_DESPESA,
	PESSOAS_DESPESA,
	isPessoaDespesa,
	type PessoaDespesa,
} from "~/components/despesas/despesa-options";
import { PALETA_GRAFICOS } from "~/lib/chart-palette";
import { DespesasPieChart } from "~/components/dashboard/despesas-pie-chart";
import { CategoriasBarChart } from "~/components/dashboard/categorias-bar-chart";
import { CategoriasTrendChart } from "~/components/dashboard/categorias-trend-chart";

type LoaderData = {
	filtroMes: number;
	filtroAno: number;
	filtroPessoa: PessoaDespesa | null;
	saldosPorPessoa: ResumoPessoaPeriodo[];
	totalDespesasPeriodo: number;
	totalValorDespesasPeriodo: number;
	totalValorDespesasMesAnterior: number;
	// Mês em andamento: compara só até o dia de hoje nos dois meses
	comparacaoAteDia: number | null;
	totalValorAteHoje: number;
	saldosPorContaAteHoje: { conta: string; totalValorDespesas: number }[];
	saldoBrassaco: number;
	totalDespesasBrassaco: number;
	totalPagoBrassaco: number;
	saldosPorConta: {
		conta: string;
		totalDespesas: number;
		totalValorDespesas: number;
	}[];
	saldosPorContaMesAnterior: {
		conta: string;
		totalValorDespesas: number;
	}[];
	saldosPorCategoria: CategoriaComDespesas[];
	categoriasTrend: CategoriasMesItem[];
};

type ContaConfig = { cor: string; Icone: LucideIcon };

const CONTA_CONFIG: Record<string, ContaConfig> = {
	Corrente: { cor: "var(--paleta-4)", Icone: Landmark },
	"Cartão Itau": { cor: "var(--paleta-2)", Icone: CreditCard },
	Nubank: { cor: "var(--paleta-6)", Icone: CreditCard },
	"Cartão Camila": { cor: "var(--paleta-7)", Icone: CreditCard },
	"Cartão Marcio": { cor: "var(--paleta-5)", Icone: CreditCard },
};

function getContaConfig(conta: string): ContaConfig {
	return CONTA_CONFIG[conta] ?? { cor: "var(--paleta-8)", Icone: CreditCard };
}

// mesma ordem do CONTA_CONFIG, para a pizza bater com os cards
const PALETA_CONTA = [
	"var(--paleta-4)",
	"var(--paleta-2)",
	"var(--paleta-6)",
	"var(--paleta-7)",
	"var(--paleta-5)",
	...PALETA_GRAFICOS,
] as const;

function formatarMoeda(valor: number): string {
	return valor.toLocaleString("pt-BR", {
		style: "currency",
		currency: "BRL",
	});
}

function getMesAnoAtual(): { mes: number; ano: number } {
	const hoje = new Date();
	return {
		mes: hoje.getUTCMonth() + 1,
		ano: hoje.getUTCFullYear(),
	};
}

function getHojeBrasil(): { dia: number; mes: number; ano: number } {
	const [ano, mes, dia] = new Intl.DateTimeFormat("en-CA", {
		timeZone: "America/Sao_Paulo",
	})
		.format(new Date())
		.split("-")
		.map(Number);
	return { dia, mes, ano };
}

function parseMes(valor: string | null, fallback: number): number {
	const parsed = Number(valor);
	if (!Number.isInteger(parsed) || parsed < 1 || parsed > 12) {
		return fallback;
	}
	return parsed;
}

function parseAno(valor: string | null, fallback: number): number {
	const parsed = Number(valor);
	if (!Number.isInteger(parsed) || parsed < 2000 || parsed > 2100) {
		return fallback;
	}
	return parsed;
}

function parsePessoa(valor: string | null): PessoaDespesa | null {
	return valor && isPessoaDespesa(valor) ? valor : null;
}

function montarQuery(mes: number, ano: number, pessoa: string | null): string {
	const params = new URLSearchParams({ mes: String(mes), ano: String(ano) });
	if (pessoa) params.set("pessoa", pessoa);
	return `?${params.toString()}`;
}

const COR_SEM_PESSOA = "var(--paleta-8)";

// Ordem fixa (Marcio, Janaina, Arthur, Camila, Sem pessoa) para as cores baterem
function montarItensPorPessoa(saldos: ResumoPessoaPeriodo[]) {
	const mapa = new Map(saldos.map((s) => [s.pessoa, s] as const));
	return [...PESSOAS_DESPESA, "Sem pessoa"]
		.map((pessoa) => ({
			pessoa,
			cor: isPessoaDespesa(pessoa) ? COR_PESSOA[pessoa] : COR_SEM_PESSOA,
			valor: mapa.get(pessoa)?.totalValorDespesas ?? 0,
			quantidade: mapa.get(pessoa)?.totalDespesas ?? 0,
		}))
		.filter((item) => item.quantidade > 0);
}

function getOpcoesAno(anoBase: number): number[] {
	return [anoBase - 3, anoBase - 2, anoBase - 1, anoBase, anoBase + 1];
}

function getNomeMes(mes: number): string {
	const data = new Date(Date.UTC(2025, mes - 1, 1));
	return data.toLocaleString("pt-BR", {
		month: "long",
		timeZone: "UTC",
	});
}

function getNomeMesAbreviado(mes: number): string {
	const data = new Date(Date.UTC(2025, mes - 1, 1));
	return data.toLocaleString("pt-BR", {
		month: "short",
		timeZone: "UTC",
	});
}

function getPrevMesAno(mes: number, ano: number) {
	if (mes === 1) return { mes: 12, ano: ano - 1 };
	return { mes: mes - 1, ano };
}

function getNextMesAno(mes: number, ano: number) {
	if (mes === 12) return { mes: 1, ano: ano + 1 };
	return { mes: mes + 1, ano };
}

function montarSaldosPorContaComPadrao(
	saldosPorConta: LoaderData["saldosPorConta"],
): LoaderData["saldosPorConta"] {
	const contasPadrao: readonly string[] = CONTAS_DESPESA;
	const mapaSaldos = new Map(
		saldosPorConta.map((item) => [item.conta, item] as const),
	);

	const contasBase = contasPadrao.map((conta) => {
		const saldoConta = mapaSaldos.get(conta);
		if (saldoConta) return saldoConta;
		return { conta, totalDespesas: 0, totalValorDespesas: 0 };
	});

	const extras = saldosPorConta.filter(
		(item) => !contasPadrao.includes(item.conta),
	);

	return [...contasBase, ...extras];
}

export function meta({}: Route.MetaArgs) {
	return [
		{ title: "Resumo financeiro | Marcioscar" },
		{ name: "description", content: "Dashboard financeiro do Marcioscar" },
	];
}

export async function loader({
	request,
}: Route.LoaderArgs): Promise<LoaderData> {
	const url = new URL(request.url);
	const mesAnoAtual = getMesAnoAtual();
	const filtroMes = parseMes(url.searchParams.get("mes"), mesAnoAtual.mes);
	const filtroAno = parseAno(url.searchParams.get("ano"), mesAnoAtual.ano);
	const filtroPessoa = parsePessoa(url.searchParams.get("pessoa"));
	const pessoa = filtroPessoa ?? undefined;
	const prev = getPrevMesAno(filtroMes, filtroAno);
	const hoje = getHojeBrasil();
	const comparacaoAteDia =
		hoje.mes === filtroMes && hoje.ano === filtroAno ? hoje.dia : null;
	const ateDia = comparacaoAteDia ?? undefined;

	const [
		resumoBrassaco,
		resumoDespesasPeriodo,
		resumoDespesasMesAnterior,
		saldosPorConta,
		saldosPorContaMesAnterior,
		saldosPorCategoria,
		categoriasTrend,
		saldosPorPessoa,
		resumoAteHoje,
		saldosPorContaAteHoje,
	] = await Promise.all([
		obterResumoDashboardBrassaco(6),
		obterResumoDespesasPorPeriodo(filtroAno, filtroMes, pessoa),
		obterResumoDespesasPorPeriodo(prev.ano, prev.mes, pessoa, ateDia),
		obterResumoDespesasPorContaNoPeriodo(filtroAno, filtroMes, pessoa),
		obterResumoDespesasPorContaNoPeriodo(prev.ano, prev.mes, pessoa, ateDia),
		obterResumoDespesasPorCategoriaNoPeriodo(filtroAno, filtroMes, pessoa),
		obterCategoriasPorUltimosMeses(6, pessoa),
		obterResumoDespesasPorPessoaNoPeriodo(filtroAno, filtroMes),
		ateDia
			? obterResumoDespesasPorPeriodo(filtroAno, filtroMes, pessoa, ateDia)
			: null,
		ateDia
			? obterResumoDespesasPorContaNoPeriodo(filtroAno, filtroMes, pessoa, ateDia)
			: null,
	]);

	return {
		filtroMes,
		filtroAno,
		filtroPessoa,
		saldosPorPessoa,
		totalDespesasPeriodo: resumoDespesasPeriodo.totalDespesas,
		totalValorDespesasPeriodo: resumoDespesasPeriodo.totalValorDespesas,
		totalValorDespesasMesAnterior: resumoDespesasMesAnterior.totalValorDespesas,
		comparacaoAteDia,
		totalValorAteHoje:
			resumoAteHoje?.totalValorDespesas ?? resumoDespesasPeriodo.totalValorDespesas,
		saldosPorContaAteHoje: saldosPorContaAteHoje ?? saldosPorConta,
		saldoBrassaco: resumoBrassaco.saldoBrassaco,
		totalDespesasBrassaco: resumoBrassaco.totalDespesasBrassaco,
		totalPagoBrassaco: resumoBrassaco.totalPagoBrassaco,
		saldosPorConta,
		saldosPorContaMesAnterior,
		saldosPorCategoria,
		categoriasTrend,
	};
}

const NAV_BTN =
	"inline-flex h-9 w-9 items-center justify-center rounded-md border border-input bg-background text-sm hover:bg-accent hover:text-accent-foreground transition-colors";
const SELECT_CLASS =
	"border-input bg-background rounded-md border px-3 py-2 text-sm capitalize";

const COR_ANTERIOR = "var(--paleta-8)";
const COR_ATUAL = "var(--paleta-1)";

const miniChartConfig = {
	valor: { label: "Total" },
} satisfies ChartConfig;

function calcPct(atual: number, anterior: number) {
	// sem gasto no mês a variação é sempre -100%: não informa nada
	if (anterior <= 0 || atual <= 0) return null;
	return ((atual - anterior) / anterior) * 100;
}

type MiniBarChartProps = {
	atual: number;
	anterior: number;
	labelAnterior: string;
	labelAtual: string;
};

function MiniBarChart({ atual, anterior, labelAnterior, labelAtual }: MiniBarChartProps) {
	const data = [
		{ label: labelAnterior, valor: anterior, cor: COR_ANTERIOR },
		{ label: labelAtual, valor: atual, cor: COR_ATUAL },
	];

	return (
		<ChartContainer config={miniChartConfig} className='aspect-auto h-28 w-full'>
			<BarChart
				accessibilityLayer
				data={data}
				barSize={36}
				margin={{ top: 2, right: 2, bottom: 0, left: 2 }}>
				<XAxis
					dataKey='label'
					axisLine={false}
					tickLine={false}
					tick={{ fontSize: 9 }}
				/>
				<Bar dataKey='valor' radius={[4, 4, 0, 0]} isAnimationActive={false} activeBar={false}>
					{data.map((item, i) => (
						<Cell key={i} fill={item.cor} />
					))}
				</Bar>
				<ChartTooltip
					cursor={false}
					content={
						<ChartTooltipContent
							hideIndicator
							labelFormatter={(_, payload) => payload?.[0]?.payload?.label ?? ""}
							formatter={(value) => (
								<span className='font-medium tabular-nums'>
									{formatarMoeda(Number(value))}
								</span>
							)}
						/>
					}
				/>
			</BarChart>
		</ChartContainer>
	);
}

export default function Financeiro() {
	const {
		filtroMes,
		filtroAno,
		filtroPessoa,
		saldosPorPessoa,
		totalDespesasPeriodo,
		totalValorDespesasPeriodo,
		totalValorDespesasMesAnterior,
		comparacaoAteDia,
		totalValorAteHoje,
		saldosPorContaAteHoje,
		saldosPorConta,
		saldosPorContaMesAnterior,
		saldosPorCategoria,
		saldoBrassaco,
		totalDespesasBrassaco,
		totalPagoBrassaco,
		categoriasTrend,
	} = useLoaderData<typeof loader>();

	const submit = useSubmit();
	const opcoesAno = useMemo(() => getOpcoesAno(getMesAnoAtual().ano), []);
	const saldosPorContaExibicao = useMemo(
		() => montarSaldosPorContaComPadrao(saldosPorConta),
		[saldosPorConta],
	);
	const mapaContaMesAnterior = useMemo(
		() => new Map(saldosPorContaMesAnterior.map((c) => [c.conta, c.totalValorDespesas])),
		[saldosPorContaMesAnterior],
	);

	const prev = getPrevMesAno(filtroMes, filtroAno);
	const next = getNextMesAno(filtroMes, filtroAno);
	const labelAnterior = getNomeMesAbreviado(prev.mes);
	const labelAtual = getNomeMesAbreviado(filtroMes);
	const mapaContaAteHoje = useMemo(
		() => new Map(saldosPorContaAteHoje.map((c) => [c.conta, c.totalValorDespesas])),
		[saldosPorContaAteHoje],
	);
	const sufixoComparacao = comparacaoAteDia
		? ` (até dia ${comparacaoAteDia})`
		: "";
	const itensPorPessoa = montarItensPorPessoa(saldosPorPessoa);
	const sufixoPessoa = filtroPessoa ? ` · ${filtroPessoa}` : "";

	return (
		<main className='grid gap-4 md:gap-6'>
			<div className='flex flex-wrap items-center justify-between gap-2'>
				<h1 className='text-2xl font-bold'>Resumo financeiro</h1>
				<div className='flex items-center gap-2'>
					<Link
						to={montarQuery(prev.mes, prev.ano, filtroPessoa)}
						className={NAV_BTN}
						aria-label='Mês anterior'>
						←
					</Link>
					<Form method='get' className='flex items-center gap-2'>
						{filtroPessoa && (
							<input type='hidden' name='pessoa' value={filtroPessoa} />
						)}
						<select
							name='mes'
							value={String(filtroMes)}
							onChange={(e) => submit(e.currentTarget.form)}
							className={SELECT_CLASS}>
							{Array.from({ length: 12 }, (_, i) => i + 1).map((mes) => (
								<option key={mes} value={mes}>
									{getNomeMes(mes)}
								</option>
							))}
						</select>
						<select
							name='ano'
							value={String(filtroAno)}
							onChange={(e) => submit(e.currentTarget.form)}
							className={SELECT_CLASS}>
							{opcoesAno.map((ano) => (
								<option key={ano} value={ano}>
									{ano}
								</option>
							))}
						</select>
					</Form>
					<Link
						to={montarQuery(next.mes, next.ano, filtroPessoa)}
						className={NAV_BTN}
						aria-label='Próximo mês'>
						→
					</Link>
				</div>
			</div>

			<nav aria-label='Filtrar por pessoa' className='flex flex-wrap items-center gap-1.5'>
				{[null, ...PESSOAS_DESPESA].map((pessoa) => {
					const ativa = filtroPessoa === pessoa;
					const cor = pessoa ? COR_PESSOA[pessoa] : "var(--foreground)";
					return (
						<Link
							key={pessoa ?? "todos"}
							to={montarQuery(filtroMes, filtroAno, pessoa)}
							aria-current={ativa ? "page" : undefined}
							className='inline-flex h-8 items-center rounded-full border px-3 text-sm transition-colors hover:bg-accent'
							style={
								ativa
									? {
											color: cor,
											borderColor: cor,
											background: `color-mix(in oklch, ${cor} 12%, transparent)`,
											fontWeight: 500,
										}
									: undefined
							}>
							{pessoa ?? "Todos"}
						</Link>
					);
				})}
			</nav>

			{/* --- Card total + cards por conta --- */}
			<section className='grid min-w-0 gap-4 lg:grid-cols-[1fr_2fr]'>
				{/* Total de despesas */}
				<Card className='flex min-w-0 flex-col overflow-hidden'>
					<CardHeader>
						<div className='flex items-start justify-between gap-3'>
							<div className='grid gap-0.5'>
								<CardDescription>
									Total de despesas{sufixoPessoa}
								</CardDescription>
								<CardTitle className='text-3xl font-bold tabular-nums'>
									{formatarMoeda(totalValorDespesasPeriodo)}
								</CardTitle>
							</div>
							<div className='flex h-10 w-10 shrink-0 items-center justify-center rounded-full bg-paleta-4/15'>
								<Receipt size={18} className='text-paleta-4' />
							</div>
						</div>
					</CardHeader>
					<CardContent className='flex flex-1 items-end justify-between gap-4'>
						<div className='flex flex-col gap-1'>
							<p className='text-muted-foreground text-xs'>
								{totalDespesasPeriodo} despesas · {getNomeMes(filtroMes)} {filtroAno}
							</p>
							{(() => {
								const pct = calcPct(totalValorAteHoje, totalValorDespesasMesAnterior);
								if (pct === null) return null;
								const subindo = pct > 0;
								return (
									<p className={`flex items-center gap-1 text-xs font-medium ${subindo ? "text-perigo" : "text-sucesso"}`}>
										{subindo ? <TrendingUp size={12} /> : <TrendingDown size={12} />}
										{Math.abs(pct).toFixed(1)}% vs {labelAnterior}
										{sufixoComparacao}
									</p>
								);
							})()}
						</div>
						<div className='w-40 shrink-0'>
							<MiniBarChart
								atual={totalValorAteHoje}
								anterior={totalValorDespesasMesAnterior}
								labelAnterior={labelAnterior}
								labelAtual={labelAtual}
							/>
						</div>
					</CardContent>
				</Card>

				{/* Cards por conta em grid 2x2 */}
				<div className='grid grid-cols-2 gap-3'>
				{saldosPorContaExibicao.map((saldoConta) => {
					const { cor, Icone } = getContaConfig(saldoConta.conta);
					const anterior = mapaContaMesAnterior.get(saldoConta.conta) ?? 0;
					const pct = calcPct(
						mapaContaAteHoje.get(saldoConta.conta) ?? 0,
						anterior,
					);
					const subindo = (pct ?? 0) > 0;
					return (
						<Card
							key={saldoConta.conta}
							className='min-w-0 overflow-hidden'
							style={{ borderTop: `3px solid ${cor}` }}>
							<CardHeader className='pb-2'>
								<div className='flex items-center justify-between gap-2'>
									<CardDescription className='text-xs font-medium'>
										{saldoConta.conta}
									</CardDescription>
									<div
										className='flex h-7 w-7 shrink-0 items-center justify-center rounded-full'
										style={{
											background: `color-mix(in oklch, ${cor} 14%, transparent)`,
										}}>
										<Icone size={13} style={{ color: cor }} />
									</div>
								</div>
							</CardHeader>
							<CardContent className='pt-0'>
								<p className='text-xl font-bold tabular-nums'>
									{formatarMoeda(saldoConta.totalValorDespesas)}
								</p>
								<div className='mt-1 flex items-center justify-between'>
									<p className='text-muted-foreground text-xs'>
										{saldoConta.totalDespesas} desp.
									</p>
									{pct !== null && (
										<p className={`flex items-center gap-0.5 text-xs font-medium ${subindo ? "text-perigo" : "text-sucesso"}`}>
											{subindo ? <TrendingUp size={10} /> : <TrendingDown size={10} />}
											{Math.abs(pct).toFixed(1)}%
										</p>
									)}
								</div>
							</CardContent>
						</Card>
					);
				})}
				</div>
			</section>

			<section className='grid gap-4 md:grid-cols-2'>
				<DespesasPieChart
					title='Despesas por conta'
					description={`${getNomeMes(filtroMes)} / ${filtroAno}${sufixoPessoa}`}
					palette={PALETA_CONTA}
					items={saldosPorContaExibicao.map((item) => ({
						label: item.conta,
						valor: item.totalValorDespesas,
						quantidade: item.totalDespesas,
					}))}
				/>
				<DespesasPieChart
					title='Despesas por pessoa'
					description={`${getNomeMes(filtroMes)} / ${filtroAno} · todas as pessoas`}
					palette={itensPorPessoa.map((item) => item.cor)}
					items={itensPorPessoa.map((item) => ({
						label: item.pessoa,
						valor: item.valor,
						quantidade: item.quantidade,
					}))}
				/>
			</section>

			<CategoriasBarChart
				title='Despesas por categoria'
				description={`${getNomeMes(filtroMes)} / ${filtroAno}${sufixoPessoa}`}
				items={saldosPorCategoria.map((item) => ({
					label: item.categoria,
					valor: item.totalValorDespesas,
					quantidade: item.totalDespesas,
					despesas: item.despesas,
				}))}
			/>

			<CategoriasTrendChart dados={categoriasTrend} />
		</main>
	);
}
