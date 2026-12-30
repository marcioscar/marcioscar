import type { Config } from "@react-router/dev/config";

export default {
  // Config options...
  // Server-side render by default, to enable SPA mode set this to `false`
  ssr: true,
  // Middleware do root: exige login em todas as rotas (app/lib/auth.server.ts).
  future: { v8_middleware: true },
} satisfies Config;
