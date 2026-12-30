import {
	data,
	isRouteErrorResponse,
	Links,
	Meta,
	Outlet,
	Scripts,
	ScrollRestoration,
	useLocation,
} from "react-router";

import type { Route } from "./+types/root";
import { exigirLogin, renovarSessao, usuarioLogado } from "~/lib/auth.server";
import { garantirVponto } from "~/models/vdot-config.server";
import { definirVponto, vpontoEmUso } from "~/lib/zonas-pace";
import { AppSidebar, getNavAtual } from "./components/app-sidebar";
import {
	SidebarInset,
	SidebarProvider,
	SidebarTrigger,
} from "./components/ui/sidebar";
import { Toaster } from "./components/ui/sonner";
import { TooltipProvider } from "./components/ui/tooltip";
import { MarcaIcone } from "~/components/marca";
import "./app.css";

export const middleware: Route.MiddlewareFunction[] = [
	async ({ request }, next) => (await exigirLogin(request)) ?? next(),
];

export const links: Route.LinksFunction = () => [
	{ rel: "preconnect", href: "https://fonts.googleapis.com" },
	{
		rel: "preconnect",
		href: "https://fonts.gstatic.com",
		crossOrigin: "anonymous",
	},
	{
		rel: "stylesheet",
		href: "https://fonts.googleapis.com/css2?family=Inter:ital,opsz,wght@0,14..32,100..900;1,14..32,100..900&display=swap",
	},
	{ rel: "icon", href: "/favicon.svg", type: "image/svg+xml" },
	{ rel: "apple-touch-icon", href: "/apple-touch-icon.png" },
];

export function Layout({ children }: { children: React.ReactNode }) {
	return (
		<html lang='pt-BR'>
			<head>
				<meta charSet='utf-8' />
				<meta name='viewport' content='width=device-width, initial-scale=1' />
				<Meta />
				<Links />
			</head>
			<body>
				<TooltipProvider>{children}</TooltipProvider>
				<ScrollRestoration />
				<Scripts />
			</body>
		</html>
	);
}

/** O VPONTO em uso vem do banco; as zonas do navegador são derivadas dele. */
export async function loader({ request }: Route.LoaderArgs) {
	const usuario = await usuarioLogado(request);
	if (!usuario) return data({ vponto: null, nome: null }); // tela de login
	await garantirVponto();
	return data(
		{ vponto: vpontoEmUso(), nome: usuario.nome },
		{ headers: { "Set-Cookie": await renovarSessao(request) } },
	);
}

export default function App({ loaderData }: Route.ComponentProps) {
	if (loaderData.vponto != null) definirVponto(loaderData.vponto);
	const location = useLocation();
	if (location.pathname === "/login" || loaderData.nome == null) return <Outlet />;
	const isKioskRoute = location.pathname === "/kiosk";
	const navAtual = getNavAtual(location.pathname);

	if (isKioskRoute) {
		return (
			<div className='min-h-screen bg-background'>
				<Outlet />
				<Toaster />
			</div>
		);
	}

	return (
		<SidebarProvider>
			<AppSidebar nome={loaderData.nome} />
			<SidebarInset>
				<header className='flex h-14 items-center gap-2 border-b px-4'>
					<SidebarTrigger />
					{/* no celular a barra lateral fica escondida, então a marca aparece aqui */}
					<MarcaIcone className='size-7 md:hidden' />
					{navAtual && (
						<nav aria-label='Você está em' className='flex items-center gap-1.5 text-sm'>
							<span className='text-muted-foreground'>{navAtual.grupo}</span>
							<span className='text-muted-foreground/60'>/</span>
							<span className='font-medium'>{navAtual.titulo}</span>
						</nav>
					)}
				</header>
				<div className='flex min-h-0 min-w-0 flex-1 flex-col p-4'>
					<Outlet />
				</div>
				<Toaster />
			</SidebarInset>
		</SidebarProvider>
	);
}

export function ErrorBoundary({ error }: Route.ErrorBoundaryProps) {
	let message = "Ops!";
	let details = "Ocorreu um erro inesperado.";
	let stack: string | undefined;

	if (isRouteErrorResponse(error)) {
		message = error.status === 404 ? "404" : "Erro";
		details =
			error.status === 404
				? "A página que você procura não foi encontrada."
				: error.statusText || details;
	} else if (import.meta.env.DEV && error && error instanceof Error) {
		details = error.message;
		stack = error.stack;
	}

	return (
		<main className='pt-16 p-4 container mx-auto'>
			<h1>{message}</h1>
			<p>{details}</p>
			{stack && (
				<pre className='w-full p-4 overflow-x-auto'>
					<code>{stack}</code>
				</pre>
			)}
		</main>
	);
}
