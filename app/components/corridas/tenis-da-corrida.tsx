import { Link, useFetcher } from "react-router";
import type { action } from "~/routes/tenis";
import type { TenisDaCorrida as Dados } from "~/models/tenis.server";
import { formatarKm } from "~/lib/tenis";

/** Mostra o tênis da corrida e deixa trocar. */
export function TenisDaCorrida({ dados }: { dados: Dados }) {
	const fetcher = useFetcher<typeof action>();
	const salvando = fetcher.state !== "idle";
	const valor = (fetcher.formData?.get("tenisId") as string | undefined) ?? dados.tenisId ?? "";

	return (
		<div className="flex flex-wrap items-center gap-x-3 gap-y-2 rounded-xl border border-border bg-muted/30 px-3 py-2 text-sm">
			{dados.opcoes.length === 0 ? (
				<p className="text-muted-foreground">
					Nenhum tênis cadastrado.{" "}
					<Link to="/tenis" className="font-medium text-foreground underline">
						Cadastrar
					</Link>
				</p>
			) : (
				<>
					<label className="flex min-w-0 items-center gap-2">
						<span className="text-muted-foreground">Tênis</span>
						<select
							value={valor}
							disabled={salvando}
							onChange={(e) =>
								fetcher.submit(
									{ acao: "escolher", chave: dados.chave, tenisId: e.target.value },
									{ method: "post", action: "/tenis" },
								)
							}
							className="border-input bg-background min-w-0 rounded-md border px-2 py-1.5">
							<option value="">Sem tênis</option>
							{dados.opcoes.map((t) => (
								<option key={t.id} value={t.id}>
									{t.nome} · {formatarKm(t.kmTotal)} km
								</option>
							))}
						</select>
					</label>
					{dados.tenisId && !dados.manual && !salvando && (
						<span className="text-xs text-muted-foreground">tênis padrão</span>
					)}
					{salvando && <span className="text-xs text-muted-foreground">Salvando…</span>}
					{!salvando && fetcher.data && !fetcher.data.ok && (
						<span className="text-xs text-perigo">{fetcher.data.erro}</span>
					)}
				</>
			)}
		</div>
	);
}
