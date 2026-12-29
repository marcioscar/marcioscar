import { useState } from "react";
import { Dialog, DialogContent, DialogDescription, DialogTitle } from "~/components/ui/dialog";
import { formatarData, formatarPace, formatarTempo } from "~/lib/formatar-corrida";
import { LOCAIS_MARATONAS } from "~/lib/maratonas-locais";
import type { MaratonaDetalhada } from "~/types/maratonas";

type Props = {
	maratonas: MaratonaDetalhada[];
	/** stravaId → id da foto da medalha */
	medalhas: Record<string, string>;
};

// o mesmo escuro que o app põe atrás da medalha recortada: a imagem se funde com o quadro
const FUNDO = "#1a1c24";

/** As medalhas colocadas pelo app do iPhone. Aqui só mostra. */
export function QuadroMedalhas({ maratonas, medalhas }: Props) {
	const [abertaId, setAbertaId] = useState<number | null>(null);
	const comMedalha = maratonas.filter((m) => medalhas[m.stravaId]);
	const aberta = comMedalha.find((m) => m.stravaId === abertaId) ?? null;
	if (comMedalha.length === 0) return null;

	return (
		<section className='rounded-2xl p-4 text-white sm:p-5' style={{ background: FUNDO }}>
			<div className='flex items-baseline justify-between gap-2'>
				<h2 className='text-lg font-semibold'>Medalhas</h2>
				<p className='text-sm tabular-nums text-white/65'>
					{comMedalha.length} de {maratonas.length}
				</p>
			</div>
			<ul className='mt-3 grid grid-cols-[repeat(auto-fill,minmax(140px,1fr))] gap-x-3 gap-y-4'>
				{comMedalha.map((m) => (
					<li key={m.stravaId}>
						<button
							type='button'
							onClick={() => setAbertaId(m.stravaId)}
							className='group block w-full cursor-pointer rounded-xl text-center outline-none focus-visible:ring-2 focus-visible:ring-white/70'>
							<img
								src={`/api/medalha?id=${medalhas[m.stravaId]}&mini=1`}
								alt={`Medalha: ${m.nome}`}
								loading='lazy'
								className='aspect-square w-full rounded-xl object-cover transition-transform group-hover:scale-[1.03]'
							/>
							<span className='mt-1.5 block truncate text-sm font-semibold'>
								{LOCAIS_MARATONAS[m.stravaId]?.cidade ?? m.nome} {new Date(m.dataInicioIso).getUTCFullYear()}
							</span>
							<span className='block text-xs tabular-nums text-white/65'>{formatarTempo(m.tempoTotalSeg)}</span>
						</button>
					</li>
				))}
			</ul>

			<Dialog open={aberta !== null} onOpenChange={(abrir) => !abrir && setAbertaId(null)}>
				{aberta && (
					<DialogContent className='text-white sm:max-w-lg' style={{ background: FUNDO }}>
						<DialogTitle className='pr-8'>{aberta.nome}</DialogTitle>
						<img
							src={`/api/medalha?id=${medalhas[aberta.stravaId]}`}
							alt={`Medalha: ${aberta.nome}`}
							className='mx-auto max-h-[65vh] w-full rounded-xl object-contain'
						/>
						<DialogDescription className='text-center text-white/75'>
							<span className='block text-3xl font-extrabold tabular-nums text-[#eba81a]'>{formatarTempo(aberta.tempoTotalSeg)}</span>
							{formatarData(aberta.dataInicioIso)} · {formatarPace(aberta.paceMedioSegPorKm)}
						</DialogDescription>
					</DialogContent>
				)}
			</Dialog>
		</section>
	);
}
