import { serve } from "@hono/node-server";
import app from "./index";
import type { Env } from "./types";

// Local development without Wrangler/workerd (e.g. workerd blocked on Windows).
// Production still deploys to Cloudflare Workers via `npm run deploy`.
const port = Number(process.env.PORT ?? 8787);
serve(
  {
    fetch: (request) => app.fetch(request, process.env as Env),
    port,
  },
  (info) => {
    console.log(`Temple Escape backend (node) ready on http://localhost:${info.port}`);
  },
);
