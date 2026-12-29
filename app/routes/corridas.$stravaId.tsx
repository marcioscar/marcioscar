import type { Route } from "./+types/corridas.$stravaId";
import * as React from "react";
import { Link } from "react-router";
import { buscarCorridaPorStravaId } from "~/models/corridas.server";
import { obterProvaAtiva } from "~/models/provas.server";
import { buscarTreinoSaudeParaCorrida, type SplitSaude, type VoltaSaude } from "~/models/treino-saude.server";
import { getMapboxToken } from "~/lib/mapbox.server";
import { db } from "../../db.server";
import type { RotaDetalhada } from "~/types/rota";
import { Button } from "~/components/ui/button";
import { CorridaPaceDesnivelChart } from "~/components/corridas/corrida-pace-desnivel-chart";
import { CorridaMetricasRelogio } from "~/components/corridas/corrida-metricas-relogio";
import { GraficosCorrida } from "~/components/corridas/graficos-corrida";
import { TenisDaCorrida } from "~/components/corridas/tenis-da-corrida";
import { obterTenisDaCorrida } from "~/models/tenis.server";
import { TempoPorZona } from "~/components/corridas/tempo-por-zona";
import { obterFcMaximaReferencia } from "~/models/corrida-dashboard.server";
import { HugeiconsIcon } from "@hugeicons/react";
import { ArrowLeft01Icon } from "@hugeicons/core-free-icons";
import type {
	AnaliseResult,
	SplitMetric,
	LapData,
	AnaliseInput,
	AnalyzeApiResponse,
	BuscarDetalhesResponse,
} from "~/types/analise";

// mapbox-gl só roda no navegador: carrega sob demanda, depois da hidratação
const CorridaRotaMap = React.lazy(async () => {
	const mod = await import("~/components/corridas/corrida-rota-map");
	return { default: mod.CorridaRotaMap };
});

export function meta({ data }: Route.MetaArgs) {
	return [{ title: data ? `${data.corrida.nome} — Marcioscar` : "Corrida" }];
}

export async function loader({ params }: Route.LoaderArgs) {
	const stravaId = Number(params.stravaId);
	if (!Number.isFinite(stravaId)) {
		throw new Response("Corrida inválida", { status: 400 });
	}

	const [corrida, provaAtiva] = await Promise.all([
		buscarCorridaPorStravaId(stravaId),
		obterProvaAtiva(),
	]);

	if (!corrida) {
		throw new Response("Corrida não encontrada", { status: 404 });
	}

	const saudeBruto = await buscarTreinoSaudeParaCorrida(new Date(corrida.dataInicio));
	const saude = saudeBruto
		? {
				fcMedia: saudeBruto.fcMedia,
				fcMaxima: saudeBruto.fcMaxima,
				caloriasKcal: saudeBruto.caloriasKcal,
				cadenciaMedia: saudeBruto.cadenciaMedia,
				potenciaMediaW: saudeBruto.potenciaMediaW,
				passadaM: saudeBruto.passadaM,
				oscilacaoVerticalCm: saudeBruto.oscilacaoVerticalCm,
				contatoSoloMs: saudeBruto.contatoSoloMs,
				elevacaoGanhoM: saudeBruto.elevacaoGanhoM,
				splits: (saudeBruto.splits as SplitSaude[] | null) ?? null,
				voltas: (saudeBruto.voltas as VoltaSaude[] | null) ?? null,
			}
		: null;

	const rotaCompletaBruta = (
		await db.corrida.findUnique({ where: { stravaId }, select: { rotaCompleta: true } })
	)?.rotaCompleta;

	const fcMaximaReferencia = await obterFcMaximaReferencia();

	const distanciaKm = corrida.distanciaMetros / 1000;
	const paceMedioSegPorKm =
		distanciaKm > 0 ? Math.round(corrida.tempoMovimentoSeg / distanciaKm) : null;

	return {
		corrida: {
			stravaId: corrida.stravaId,
			nome: corrida.nome,
			distanciaMetros: corrida.distanciaMetros,
			elevacaoGanhoMetros: corrida.elevacaoGanhoMetros,
			tempoMovimentoSeg: corrida.tempoMovimentoSeg,
			paceMedioSegPorKm,
			dataInicio: new Date(corrida.dataInicio).toISOString(),
			summaryPolyline: corrida.summaryPolyline,
			rotaCompleta: (rotaCompletaBruta as RotaDetalhada | null) ?? null,
			splits: (corrida.splits as SplitMetric[] | null) ?? null,
			laps: (corrida.laps as LapData[] | null) ?? null,
			analise: (corrida.analise as AnaliseResult | null) ?? null,
			analisadaEm: corrida.analisadaEm ? corrida.analisadaEm.toISOString() : null,
		},
		saude,
		tenis: await obterTenisDaCorrida(`strava-${stravaId}`),
		fcMaximaReferencia,
		mapboxToken: getMapboxToken(),
		provaAtivaInfo: provaAtiva
			? {
					plano: provaAtiva.plano,
					paceAlvo: provaAtiva.paceAlvo,
					kmSemanais: provaAtiva.kmSemanais,
					dataProva: new Date(provaAtiva.dataProva).toLocaleDateString("pt-BR"),
				}
			: null,
	};
}

const AVALIACAO_STYLE: Record<string, { bg: string; text: string; label: string }> = {
	excelente: { bg: "bg-sucesso/10", text: "text-sucesso", label: "Excelente" },
	bom: { bg: "bg-paleta-4/10", text: "text-paleta-4", label: "Bom" },
	regular: { bg: "bg-alerta/10", text: "text-alerta", label: "Regular" },
	ruim: { bg: "bg-perigo/10", text: "text-perigo", label: "Ruim" },
};

function formatarDistancia(m: number) {
	return `${(m / 1000).toFixed(2)} km`;
}
function formatarTempo(seg: number) {
	const h = Math.floor(seg / 3600);
	const m = Math.floor((seg % 3600) / 60);
	const s = seg % 60;
	return h > 0 ? `${h}h${String(m).padStart(2, "0")}m` : `${m}min${String(s).padStart(2, "0")}s`;
}
function formatarPace(segPorKm: number | null) {
	if (!segPorKm || segPorKm <= 0) return "—";
	return `${Math.floor(segPorKm / 60)}:${String(Math.round(segPorKm % 60)).padStart(2, "0")} /km`;
}
function mpsParaPace(mps: number) {
	if (!mps || mps < 1.0) return "—";
	const spk = 1000 / mps;
	return `${Math.floor(spk / 60)}:${String(Math.round(spk % 60)).padStart(2, "0")}`;
}
function categoria(m: number) {
	const km = m / 1000;
	if (km > 40) return "Maratona";
	if (km >= 20 && km <= 23) return "Meia Maratona";
	if (km >= 10 && km < 20) return "10–20 km";
	if (km < 10) return "Curta";
	return null;
}

const MAPA_PLACEHOLDER =
	"flex h-[280px] w-full items-center justify-center rounded-md border text-sm text-muted-foreground sm:h-[360px] lg:h-[420px]";

export default function CorridaDetalhe({ loaderData }: Route.ComponentProps) {
	const { corrida, provaAtivaInfo, mapboxToken, saude, fcMaximaReferencia, tenis } = loaderData;
	const [montado, setMontado] = React.useState(false);
	React.useEffect(() => setMontado(true), []);

	// rota em alta resolução: vem do banco ou, se ainda não houver, é buscada no Strava uma vez
	const [rotaDetalhada, setRotaDetalhada] = React.useState<RotaDetalhada | null>(corrida.rotaCompleta);
	React.useEffect(() => {
		if (rotaDetalhada || !corrida.summaryPolyline) return;
		let cancelado = false;
		fetch("/api/rota-completa", {
			method: "POST",
			headers: { "Content-Type": "application/json" },
			body: JSON.stringify({ stravaId: corrida.stravaId }),
		})
			.then((r) => (r.ok ? r.json() : null))
			.then((d: { rota?: RotaDetalhada | null } | null) => {
				if (!cancelado && d?.rota) setRotaDetalhada(d.rota);
			})
			.catch(() => {});
		return () => {
			cancelado = true;
		};
	}, [corrida.stravaId, corrida.summaryPolyline, rotaDetalhada]);

	const [analise, setAnalise] = React.useState<AnaliseResult | null>(corrida.analise);
	const [splits, setSplits] = React.useState<SplitMetric[] | null>(corrida.splits);
	const [laps, setLaps] = React.useState<LapData[] | null>(corrida.laps);
	const [loading, setLoading] = React.useState(false);
	const [error, setError] = React.useState<string | null>(null);
	const [treinusPlano, setTreinusPlano] = React.useState("");

	const style = analise ? (AVALIACAO_STYLE[analise.avaliacao] ?? AVALIACAO_STYLE.regular) : null;
	const analisadaEm = corrida.analisadaEm
		? new Date(corrida.analisadaEm).toLocaleDateString("pt-BR", { day: "2-digit", month: "short", year: "numeric" })
		: null;
	const cat = categoria(corrida.distanciaMetros);
	const hasData = splits || laps;

	const lapDistances = laps?.map((l) => l.distance) ?? [];
	const lapDistMin = lapDistances.length ? Math.min(...lapDistances) : 0;
	const lapDistMax = lapDistances.length ? Math.max(...lapDistances) : 0;
	const isIntervals = lapDistMax - lapDistMin > 200;

	async function chamarAnalise() {
		setError(null);
		setLoading(true);

		const paceSegPorKm = corrida.paceMedioSegPorKm ?? corrida.tempoMovimentoSeg / (corrida.distanciaMetros / 1000);

		const input: AnaliseInput = {
			stravaId: corrida.stravaId,
			corrida: {
				nome: corrida.nome,
				distanciaKm: corrida.distanciaMetros / 1000,
				paceSegPorKm,
				tempoSeg: corrida.tempoMovimentoSeg,
				elevacaoMetros: corrida.elevacaoGanhoMetros,
				dataInicio: new Date(corrida.dataInicio).toLocaleDateString("pt-BR"),
			},
			provaAlvo: provaAtivaInfo ?? null,
			treinusPlano: treinusPlano || null,
		};

		try {
			const res = await fetch("/api/analisar-corrida", {
				method: "POST",
				headers: { "Content-Type": "application/json" },
				body: JSON.stringify(input),
			});
			if (!res.ok) {
				const corpo = (await res.json().catch(() => null)) as { error?: string } | null;
				throw new Error(corpo?.error ?? `Falha na análise (HTTP ${res.status}).`);
			}
			const result = (await res.json()) as AnalyzeApiResponse;
			setAnalise(result.analise);
			setSplits(result.splits);
			setLaps(result.laps);
		} catch (err) {
			const motivo = err instanceof Error ? err.message : "Erro desconhecido.";
			setError(`Não foi possível analisar. ${motivo}`);
		} finally {
			setLoading(false);
		}
	}

	async function handleBuscarSplits() {
		setError(null);
		setLoading(true);
		try {
			const res = await fetch("/api/buscar-splits", {
				method: "POST",
				headers: { "Content-Type": "application/json" },
				body: JSON.stringify({ stravaId: corrida.stravaId }),
			});
			if (!res.ok) throw new Error("Falha ao buscar splits");
			const data = (await res.json()) as BuscarDetalhesResponse;
			setSplits(data.splits);
			setLaps(data.laps);
		} catch {
			setError("Não foi possível buscar os splits do Strava.");
		} finally {
			setLoading(false);
		}
	}

	return (
		<main className="grid w-full min-w-0 gap-6 pb-12">
			<div className="flex items-center gap-2">
				<Button variant="ghost" size="sm" className="gap-1.5 -ml-2" render={<Link to="/corridas" />}>
					<HugeiconsIcon icon={ArrowLeft01Icon} size={16} />
					Atividades
				</Button>
			</div>

			<div>
				<h1 className="text-xl font-semibold leading-tight">{corrida.nome}</h1>
				<p className="text-sm text-muted-foreground mt-0.5">
					{new Date(corrida.dataInicio).toLocaleString("pt-BR")}
				</p>
			</div>

			{/* MÉTRICAS */}
			<div className="grid grid-cols-2 sm:grid-cols-4 gap-3">
				{[
					{ label: "Distância", val: formatarDistancia(corrida.distanciaMetros) },
					{ label: "Tempo", val: formatarTempo(corrida.tempoMovimentoSeg) },
					{ label: "Pace médio", val: formatarPace(corrida.paceMedioSegPorKm) },
					{ label: "Elevação", val: `${corrida.elevacaoGanhoMetros.toFixed(0)} m↑` },
					...(cat ? [{ label: "Categoria", val: cat }] : []),
				].map(({ label, val }) => (
					<div key={label} className="rounded-xl border border-border bg-muted/30 px-3 py-2">
						<p className="text-[10px] font-medium text-muted-foreground uppercase tracking-wide">{label}</p>
						<p className="text-sm font-semibold mt-0.5">{val}</p>
					</div>
				))}
			</div>

			<TenisDaCorrida dados={tenis} />

			{/* APPLE WATCH (app Saúde) */}
			{saude && <CorridaMetricasRelogio metricas={saude} detalhe={rotaDetalhada} distanciaMetros={corrida.distanciaMetros} />}

			{/* MAPA */}
			{corrida.summaryPolyline && (
				<div className="min-w-0">
					{montado ? (
						<React.Suspense fallback={<div className={MAPA_PLACEHOLDER}>Carregando mapa...</div>}>
							<CorridaRotaMap
								mapboxToken={mapboxToken}
								polyline={corrida.summaryPolyline}
								distanciaMetros={corrida.distanciaMetros}
								splits={splits}
								detalhe={rotaDetalhada}
							/>
						</React.Suspense>
					) : (
						<div className={MAPA_PLACEHOLDER}>Carregando mapa...</div>
					)}
				</div>
			)}

			{/* TEMPO POR ZONA E GRÁFICOS (rota de alta resolução) */}
			{rotaDetalhada && (
				<TempoPorZona detalhe={rotaDetalhada} tempoTotalSeg={corrida.tempoMovimentoSeg} fcMaxima={fcMaximaReferencia} />
			)}
			{rotaDetalhada && <GraficosCorrida detalhe={rotaDetalhada} distanciaMetros={corrida.distanciaMetros} />}

			{/* PACE × SUBIDA */}
			{splits && splits.length > 1 && <CorridaPaceDesnivelChart splits={splits} />}

			{/* BUSCAR DO STRAVA */}
			{!hasData && !loading && (
				<div className="flex items-center justify-between rounded-xl border border-dashed border-border px-4 py-3">
					<p className="text-sm text-muted-foreground">Splits e voltas não carregados</p>
					<Button variant="outline" size="sm" className="text-xs h-7" onClick={handleBuscarSplits}>
						Buscar do Strava
					</Button>
				</div>
			)}

			{/* VOLTAS (LAPS) */}
			{laps && laps.length > 1 && (() => {
				const anotacoes = analise?.lapsAnotados;
				const temAnotacao = anotacoes && anotacoes.length > 0;
				const TIPO_STYLE: Record<string, { row: string; label: string }> = {
					estimulo: { row: "font-semibold", label: "bg-paleta-4/10 text-paleta-4" },
					aquecimento: { row: "text-muted-foreground", label: "bg-alerta/10 text-alerta" },
					desaquecimento: { row: "text-muted-foreground", label: "bg-alerta/10 text-alerta" },
					recuperacao: { row: "text-muted-foreground", label: "bg-muted/60 text-muted-foreground" },
					principal: { row: "font-semibold", label: "bg-sucesso/10 text-sucesso" },
				};
				return (
					<div className="flex flex-col gap-2">
						<div className="flex items-center justify-between">
							<p className="text-xs font-medium text-muted-foreground uppercase tracking-wide">Voltas registradas</p>
							{(temAnotacao || isIntervals) && (
								<span className="rounded-full bg-paleta-6/10 px-2 py-0.5 text-[10px] font-semibold text-paleta-6">
									{temAnotacao ? "Anotado pelo plano" : "Tiros / Intervalos"}
								</span>
							)}
						</div>
						<div className="overflow-x-auto rounded-xl border border-border">
							<table className="w-full text-xs">
								<thead>
									<tr className="border-b border-border bg-muted/30">
										{temAnotacao && <th className="text-left px-3 py-2 font-medium text-muted-foreground">Tipo</th>}
										<th className="text-left px-3 py-2 font-medium text-muted-foreground">#</th>
										<th className="text-left px-3 py-2 font-medium text-muted-foreground">Dist.</th>
										<th className="text-left px-3 py-2 font-medium text-muted-foreground">Pace</th>
										{temAnotacao && <th className="text-left px-3 py-2 font-medium text-muted-foreground">Meta</th>}
										<th className="text-left px-3 py-2 font-medium text-muted-foreground">Tempo</th>
										<th className="text-left px-3 py-2 font-medium text-muted-foreground">FC</th>
									</tr>
								</thead>
								<tbody className="divide-y divide-border">
									{laps.map((lap, i) => {
										const anot = anotacoes?.find((a) => a.lap_index === (lap.lap_index ?? i));
										const tipoStyle = anot ? (TIPO_STYLE[anot.tipo] ?? TIPO_STYLE.recuperacao) : null;
										const isWork = !temAnotacao && isIntervals && lap.distance >= (lapDistMin + lapDistMax) / 2;
										const rowCls = tipoStyle?.row ?? (isWork ? "font-semibold" : "text-muted-foreground");
										const paceStr = mpsParaPace(lap.average_speed);
										const dist = lap.distance >= 950 ? `${(lap.distance / 1000).toFixed(2)} km` : `${Math.round(lap.distance)} m`;
										const mins = Math.floor(lap.moving_time / 60);
										const secs = lap.moving_time % 60;
										const tempo = `${mins}:${String(secs).padStart(2, "0")}`;

										const metaPaceStr = anot?.meta ?? null;
										const diffEl = (() => {
											if (!metaPaceStr || lap.average_speed < 1.0) return null;
											const parts = metaPaceStr.replace("/km", "").trim().split(":").map(Number);
											if (parts.length < 2 || parts.some(isNaN)) return null;
											const metaSeg = parts[0] * 60 + parts[1];
											const realSeg = 1000 / lap.average_speed;
											const diff = Math.round(realSeg - metaSeg);
											if (Math.abs(diff) < 3) return <span className="text-sucesso">✓</span>;
											return diff > 0 ? (
												<span className="text-alerta">+{diff}s</span>
											) : (
												<span className="text-sucesso">{diff}s</span>
											);
										})();

										return (
											<tr key={lap.lap_index ?? i} className={`hover:bg-muted/20 transition-colors ${rowCls}`}>
												{temAnotacao && (
													<td className="px-3 py-1.5">
														{anot && (
															<span className={`inline-flex rounded-full px-1.5 py-0.5 text-[10px] font-semibold ${tipoStyle?.label}`}>
																{anot.label}
															</span>
														)}
													</td>
												)}
												<td className="px-3 py-1.5">{i + 1}</td>
												<td className="px-3 py-1.5">{dist}</td>
												<td className="px-3 py-1.5 font-mono tabular-nums">{paceStr}</td>
												{temAnotacao && (
													<td className="px-3 py-1.5 font-mono tabular-nums text-muted-foreground">
														{metaPaceStr ? (
															<span className="flex items-center gap-1">
																{metaPaceStr} {diffEl}
															</span>
														) : (
															"—"
														)}
													</td>
												)}
												<td className="px-3 py-1.5 tabular-nums">{tempo}</td>
												<td className="px-3 py-1.5">{lap.average_heartrate ? Math.round(lap.average_heartrate) : "—"}</td>
											</tr>
										);
									})}
								</tbody>
							</table>
						</div>
						{!temAnotacao && isIntervals && (
							<p className="text-[10px] text-muted-foreground">Negrito = estímulos · esmaecido = recuperações</p>
						)}
						{temAnotacao && (
							<p className="text-[10px] text-muted-foreground">Meta = pace alvo do plano · diff vs pace realizado</p>
						)}
					</div>
				);
			})()}

			{/* SPLITS POR KM */}
			{splits && splits.length > 0 && (
				<div className="flex flex-col gap-2">
					<p className="text-xs font-medium text-muted-foreground uppercase tracking-wide">Splits por km</p>
					<div className="overflow-x-auto rounded-xl border border-border">
						<table className="w-full text-xs">
							<thead>
								<tr className="border-b border-border bg-muted/30">
									<th className="text-left px-3 py-2 font-medium text-muted-foreground">Km</th>
									<th className="text-left px-3 py-2 font-medium text-muted-foreground">Pace</th>
									<th className="text-left px-3 py-2 font-medium text-muted-foreground">FC</th>
									<th className="text-left px-3 py-2 font-medium text-muted-foreground">Elev.</th>
								</tr>
							</thead>
							<tbody className="divide-y divide-border">
								{splits.map((s) => {
									const paceStr = mpsParaPace(s.average_speed);
									const elevStr = s.elevation_difference >= 0 ? `+${s.elevation_difference.toFixed(0)}m` : `${s.elevation_difference.toFixed(0)}m`;
									const elevColor =
										s.elevation_difference > 10
											? "text-paleta-2"
											: s.elevation_difference < -10
												? "text-sucesso"
												: "text-muted-foreground";
									return (
										<tr key={s.split} className="hover:bg-muted/20 transition-colors">
											<td className="px-3 py-1.5 font-medium">{s.split}</td>
											<td className="px-3 py-1.5 font-mono tabular-nums">{paceStr}</td>
											<td className="px-3 py-1.5 text-muted-foreground">{s.average_heartrate ? Math.round(s.average_heartrate) : "—"}</td>
											<td className={`px-3 py-1.5 ${elevColor}`}>{elevStr}</td>
										</tr>
									);
								})}
							</tbody>
						</table>
					</div>
				</div>
			)}

			{hasData && <div className="border-t border-border" />}

			{/* ANÁLISE CANOVA */}
			<div className="flex flex-col gap-4 max-w-xl">
				<div className="flex items-center justify-between">
					<p className="text-xs font-medium text-muted-foreground uppercase tracking-wide">Análise Canova</p>
					{!analise && !loading && (
						<Button size="sm" onClick={chamarAnalise} className="text-xs h-7">
							✦ Analisar com IA
						</Button>
					)}
				</div>

				<div className="flex flex-col gap-1.5">
					<p className="text-[10px] font-medium text-muted-foreground uppercase tracking-wide">Treino planejado (Treinus)</p>
					<textarea
						value={treinusPlano}
						onChange={(e) => setTreinusPlano(e.target.value)}
						placeholder="Cole aqui o treino prescrito, ex: 6x800m a 4:15/km · rec 90s"
						rows={2}
						className="w-full rounded-xl border border-border bg-muted/20 px-3 py-2 text-sm text-foreground placeholder:text-muted-foreground resize-none focus:outline-none focus:ring-1 focus:ring-ring"
					/>
				</div>

				{loading && (
					<div className="flex items-center gap-3 py-8 text-muted-foreground">
						<div className="size-5 rounded-full border-2 border-foreground/20 border-t-foreground animate-spin shrink-0" />
						<p className="text-sm">Buscando dados e analisando com Claude...</p>
					</div>
				)}

				{error && !loading && (
					<div className="rounded-xl border border-perigo/20 bg-perigo/10 px-4 py-3 text-sm text-perigo">
						{error}
					</div>
				)}

				{!analise && !loading && !error && (
					<p className="text-sm text-muted-foreground leading-relaxed">
						Clique em "Analisar com IA" para obter uma análise do treino baseada na metodologia Canova.
					</p>
				)}

				{analise && !loading && style && (
					<div className="flex flex-col gap-4">
						<div className="flex items-start justify-between gap-3">
							<div className="flex flex-col gap-0.5">
								<span className="text-[10px] text-muted-foreground uppercase tracking-wide">Tipo de sessão</span>
								<span className="text-base font-semibold">{analise.tipoSessao}</span>
							</div>
							<div className={`shrink-0 rounded-full px-3 py-1 text-sm font-semibold ${style.bg} ${style.text}`}>{style.label}</div>
						</div>

						<div className="rounded-2xl border border-border bg-muted/30 px-4 py-3 text-sm leading-relaxed">{analise.resumo}</div>

						{analise.pontosPositivos.length > 0 && (
							<ul className="flex flex-col gap-2">
								{analise.pontosPositivos.map((p, i) => (
									<li key={i} className="flex gap-2 text-sm text-sucesso">
										<span className="mt-0.5 shrink-0">✓</span>
										<span>{p}</span>
									</li>
								))}
							</ul>
						)}

						{analise.pontosAtencao.length > 0 && (
							<ul className="flex flex-col gap-2">
								{analise.pontosAtencao.map((p, i) => (
									<li key={i} className="flex gap-2 text-sm text-alerta">
										<span className="mt-0.5 shrink-0">⚠</span>
										<span>{p}</span>
									</li>
								))}
							</ul>
						)}

						<div className="flex flex-col gap-1">
							<p className="text-xs font-medium text-muted-foreground uppercase tracking-wide">Metodologia Canova</p>
							<p className="text-sm leading-relaxed">{analise.alinhamentoCanova}</p>
						</div>

						{analise.comparacaoTreinus && (
							<div className="rounded-2xl border border-paleta-6/20 bg-paleta-6/5 px-4 py-3">
								<p className="text-xs font-medium text-paleta-6 uppercase tracking-wide mb-1">Planejado vs Executado</p>
								<p className="text-sm leading-relaxed">{analise.comparacaoTreinus}</p>
							</div>
						)}

						<div className="rounded-2xl border border-foreground/10 bg-foreground/5 px-4 py-3">
							<p className="text-xs font-medium text-muted-foreground uppercase tracking-wide mb-1">Próximo treino</p>
							<p className="text-sm leading-relaxed">{analise.recomendacao}</p>
						</div>

						<div className="flex items-center justify-between pt-1 border-t border-border">
							{analisadaEm && <p className="text-xs text-muted-foreground">Analisado em {analisadaEm}</p>}
							<Button variant="outline" size="sm" onClick={chamarAnalise} className="ml-auto text-xs h-7">
								Re-analisar
							</Button>
						</div>
					</div>
				)}
			</div>
		</main>
	);
}
