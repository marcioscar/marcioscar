import { useEffect, useRef, useState } from "react";
import { useFetcher } from "react-router";
import type { Route } from "./+types/tenis";
import { Badge } from "~/components/ui/badge";
import { Button } from "~/components/ui/button";
import { Input } from "~/components/ui/input";
import { chaveDia } from "~/lib/carga-treino";
import { formatarKm } from "~/lib/tenis";
import { ErroTenis, executarAcaoTenis, obterPainelTenis, type TenisComKm } from "~/models/tenis.server";

export function meta({}: Route.MetaArgs) {
	return [
		{ title: "Tênis | Marcioscar" },
		{ name: "description", content: "Km rodados em cada tênis de corrida" },
	];
}

export async function loader({}: Route.LoaderArgs) {
	const { tenis } = await obterPainelTenis();
	return { tenis, hoje: chaveDia(new Date()) };
}

export async function action({ request }: Route.ActionArgs) {
	try {
		await executarAcaoTenis(Object.fromEntries(await request.formData()));
		return { ok: true as const };
	} catch (e) {
		if (e instanceof ErroTenis) return { ok: false as const, erro: e.message };
		throw e;
	}
}

const kmParaCampo = (km: number) => String(km).replace(".", ",");

function Campo({ rotulo, children }: { rotulo: string; children: React.ReactNode }) {
	return (
		<label className="grid gap-1 text-sm">
			<span className="text-muted-foreground">{rotulo}</span>
			{children}
		</label>
	);
}

function NovoTenis({ primeiro, hoje }: { primeiro: boolean; hoje: string }) {
	const fetcher = useFetcher<typeof action>();
	const [padrao, setPadrao] = useState(primeiro);
	const formRef = useRef<HTMLFormElement>(null);
	useEffect(() => {
		if (fetcher.state === "idle" && fetcher.data?.ok) {
			formRef.current?.reset();
			setPadrao(false);
		}
	}, [fetcher.state, fetcher.data]);

	return (
		<section className="rounded-xl border bg-card p-4 sm:p-5">
			<h2 className="text-base font-semibold">Cadastrar tênis</h2>
			<fetcher.Form ref={formRef} method="post" className="mt-3 grid gap-3">
				<input type="hidden" name="acao" value="criar" />
				<div className="grid gap-3 sm:grid-cols-[1fr_9rem]">
					<Campo rotulo="Nome">
						<Input name="nome" required maxLength={60} placeholder="ex.: tênis de rodagem azul" />
					</Campo>
					<Campo rotulo="Km inicial">
						<Input name="kmInicial" inputMode="decimal" placeholder="0" />
					</Campo>
				</div>
				<label className="flex items-center gap-2 text-sm">
					<input type="checkbox" name="padrao" checked={padrao} onChange={(e) => setPadrao(e.target.checked)} className="size-4" />
					Usar como tênis padrão
				</label>
				{padrao && (
					<div className="grid gap-1">
						<Campo rotulo="Padrão a partir de">
							<Input type="date" name="desde" defaultValue={hoje} max={hoje} className="w-44" />
						</Campo>
						<p className="text-xs text-muted-foreground">
							As corridas desse dia em diante contam neste tênis, menos as que você trocar à mão. O km inicial é o que ele já tinha
							antes dessa data.
						</p>
					</div>
				)}
				<div className="flex items-center gap-3">
					<Button type="submit" disabled={fetcher.state !== "idle"}>
						{fetcher.state !== "idle" ? "Salvando…" : "Cadastrar"}
					</Button>
					{fetcher.data && !fetcher.data.ok && <p className="text-sm text-perigo">{fetcher.data.erro}</p>}
				</div>
			</fetcher.Form>
		</section>
	);
}

function CartaoTenis({ t }: { t: TenisComKm }) {
	const fetcher = useFetcher<typeof action>();
	const [editando, setEditando] = useState(false);
	const ocupado = fetcher.state !== "idle";
	useEffect(() => {
		if (fetcher.state === "idle" && fetcher.data?.ok) setEditando(false);
	}, [fetcher.state, fetcher.data]);
	const agir = (acao: string) => fetcher.submit({ acao, id: t.id }, { method: "post" });

	return (
		<li className={`rounded-xl border bg-card p-4 ${t.aposentado ? "opacity-70" : ""}`}>
			<div className="flex flex-wrap items-start justify-between gap-3">
				<div className="min-w-0">
					<div className="flex flex-wrap items-center gap-2">
						<h3 className="font-semibold">{t.nome}</h3>
						{t.padrao && <Badge variant="outline" className="bg-sucesso/15 text-sucesso">Padrão</Badge>}
						{t.aposentado && <Badge variant="outline">Aposentado</Badge>}
					</div>
					<p className="mt-1 text-sm text-muted-foreground">
						{t.corridas} {t.corridas === 1 ? "corrida" : "corridas"} ({formatarKm(t.kmCorridas)} km) + {formatarKm(t.kmInicial)} km
						iniciais
					</p>
				</div>
				<p className="text-2xl font-extrabold tabular-nums">
					{formatarKm(t.kmTotal)} <span className="text-sm font-medium text-muted-foreground">km</span>
				</p>
			</div>

			{editando ? (
				<fetcher.Form method="post" className="mt-3 flex flex-wrap items-end gap-3">
					<input type="hidden" name="acao" value="editar" />
					<input type="hidden" name="id" value={t.id} />
					<Campo rotulo="Nome">
						<Input name="nome" required maxLength={60} defaultValue={t.nome} />
					</Campo>
					<Campo rotulo="Km inicial">
						<Input name="kmInicial" inputMode="decimal" defaultValue={kmParaCampo(t.kmInicial)} className="w-28" />
					</Campo>
					<Button type="submit" size="sm" disabled={ocupado}>Salvar</Button>
					<Button type="button" size="sm" variant="ghost" onClick={() => setEditando(false)}>Cancelar</Button>
				</fetcher.Form>
			) : (
				<div className="mt-3 flex flex-wrap gap-2">
					{!t.padrao && !t.aposentado && (
						<Button size="sm" variant="outline" disabled={ocupado} onClick={() => agir("padrao")}>Tornar padrão</Button>
					)}
					<Button size="sm" variant="outline" disabled={ocupado} onClick={() => setEditando(true)}>Editar</Button>
					<Button size="sm" variant="outline" disabled={ocupado} onClick={() => agir(t.aposentado ? "reativar" : "aposentar")}>
						{t.aposentado ? "Reativar" : "Aposentar"}
					</Button>
					{t.corridas === 0 && (
						<Button size="sm" variant="ghost" disabled={ocupado} onClick={() => agir("excluir")}>Excluir</Button>
					)}
				</div>
			)}
			{fetcher.data && !fetcher.data.ok && <p className="mt-2 text-sm text-perigo">{fetcher.data.erro}</p>}
		</li>
	);
}

export default function TenisPage({ loaderData }: Route.ComponentProps) {
	const { tenis, hoje } = loaderData;
	return (
		<main className="mx-auto grid w-full max-w-3xl gap-4 pb-12">
			<header>
				<h1 className="text-2xl font-bold">Tênis</h1>
				<p className="text-sm text-muted-foreground">
					Cada corrida soma no tênis padrão do dia. Para trocar, abra a corrida em Atividades. Mudar o padrão vale das próximas corridas em
					diante.
				</p>
			</header>
			{tenis.length > 0 && (
				<ul className="grid gap-3">
					{tenis.map((t) => (
						<CartaoTenis key={t.id} t={t} />
					))}
				</ul>
			)}
			<NovoTenis key={tenis.length === 0 ? "primeiro" : "outro"} primeiro={tenis.length === 0} hoje={hoje} />
		</main>
	);
}
