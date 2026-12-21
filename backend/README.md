# Temple Escape Backend

Hono + Drizzle ORM + Postgres backend on Cloudflare Workers.
AI assistant uses OpenRouter model `deepseek/deepseek-v4-flash`
(override with `OPENROUTER_MODEL`). Every AI result is stored in Postgres.

## Architecture

- `src/index.ts` — Hono app and routes
- `src/db/schema.ts` — Drizzle schema: `conversations`, `messages`, `ai_results`
- `src/db/client.ts` — Workers-safe Postgres client (postgres-js, `prepare: false`, 1 connection)
- `src/services/openrouter.ts` — OpenRouter chat client + game-guide system prompt
- `drizzle/` — generated SQL migration

Tables:
- `conversations` (id, title, created_at, updated_at)
- `messages` (id, conversation_id FK, role user/assistant/system, content, created_at)
- `ai_results` (id, conversation_id FK, message_id FK, prompt, response, model,
  prompt/completion/total tokens, latency_ms, status success/error, error, created_at)

## Endpoints

- `GET /` — health + model
- `GET /api/health/db` — database connectivity check
- `POST /api/assistant/chat` — `{ "message": "...", "conversationId": "optional-uuid" }`
  Stores the user message, calls the AI with recent history, stores the
  assistant message and an `ai_results` row, returns
  `{ conversationId, reply, model, usage, resultId }`.
- `GET /api/assistant/conversations?limit=20`
- `GET /api/assistant/conversations/:id/messages`
- `GET /api/assistant/results?limit=20` — recent stored AI results

## Setup on Windows (exact steps)

Important: Cloudflare Workers does NOT read the project-root `.env`.
Local dev reads `backend/.dev.vars`; production reads Wrangler secrets.
Copy the values yourself from the root `.env` — never paste keys in chat.

```powershell
cd E:\mobile-game\TempleEscapeLostRelic\backend
npm install
```

Create `backend\.dev.vars` (gitignored) with the values from the root `.env`:

```
DATABASE_URL=<your postgres url>
OPENROUTER_API_KEY=<your openrouter key>
OPENROUTER_MODEL=deepseek/deepseek-v4-flash
```

If your root `.env` uses `POSTGRES_URL` instead of `DATABASE_URL`, that name
also works everywhere in this backend.

Create the tables (load root `.env` into the shell first, then push):

```powershell
Get-Content ..\.env | ForEach-Object { if ($_ -match '^\s*([^#=]+)=(.*)$') { [Environment]::SetEnvironmentVariable($matches[1].Trim(), $matches[2].Trim()) } }
npm run db:push
```

(Or `npm run db:migrate` to apply the SQL in `drizzle/`.)

Run locally and test:

```powershell
npm run dev
```

```powershell
curl http://localhost:8787/
curl http://localhost:8787/api/health/db
curl -X POST http://localhost:8787/api/assistant/chat -H "Content-Type: application/json" -d "{\"message\":\"How do I dodge the guardian?\"}"
curl "http://localhost:8787/api/assistant/results?limit=5"
```

## Deploy to Cloudflare Workers

```powershell
npx wrangler login
npx wrangler secret put DATABASE_URL
npx wrangler secret put OPENROUTER_API_KEY
npm run deploy
```

Each `secret put` prompts you to paste the value in your own terminal.

## Notes

- Postgres from Workers: the client uses TLS + no prepared statements, which
  works with Neon/Supabase-style pooled URLs. For heavier production traffic,
  add Cloudflare Hyperdrive (commented binding in `wrangler.toml`).
- `npm run typecheck` and `npm test` run without any real keys or database.


## Game backend tables & API

Tables: `players` (device_id unique, coins/gems/high_score/totals),
`game_runs` (per-run score/distance/coins/gems/character/environment/
death_reason/multiplier/duration), `player_progress` (unlocks, missions,
achievements, power-up levels, daily streak, settings as jsonb), plus
`conversations` (optional `player_id`), `messages`, `ai_results`.
Leaderboard is derived from `players.high_score` (no redundant table).

Endpoints:

- `POST /api/players {deviceId, displayName?}` get-or-create player
- `GET/PATCH /api/players/:id`
- `POST /api/game/runs` store run + update player totals/high score, returns rank
- `GET /api/game/leaderboard?limit=`
- `GET /api/players/:id/runs?limit=`
- `GET/PUT /api/players/:id/progress`
- `DELETE /api/assistant/conversations/:id` (clear chat; cascades)

After pulling schema changes, create the new tables with `npm run db:push`
(load root `.env` into the shell first, as above).

## Dynamic AI content (shop / missions / achievements)

Table: `dynamic_content_items` (kind, slug, title, description, icon_prompt,
image_base64/image_mime, prices, rewards, target, rarity, batch, expiry).
Migration: `drizzle/0002_dynamic_content.sql` (or `npm run db:push`).

- `GET /api/content/shop|missions|achievements` — active batch from DB;
  if none/expired (>24h), generates 6 items with OpenRouter
  (`deepseek/deepseek-v4-flash`, strict JSON, validated/clamped), illustrates
  each with Cloudflare Workers AI (`[ai]` binding, model
  `@cf/black-forest-labs/flux-1-schnell`, override via
  `WORKERS_AI_IMAGE_MODEL`), stores in Postgres, returns items with
  `imageUrl` paths (no base64 in list JSON).
- `POST /api/content/refresh {kind?}` — force a fresh batch.
- `GET /api/content/items/:id/image` — image bytes, cache headers.

Any AI/DB failure falls back to built-in seed content (never a 500).
Local `dev:node` has no Workers AI binding, so images are null there and
the app shows local icons; deploy with `npm run deploy` to activate images.
First fetch after expiry/refresh can take a while (content + 6 images),
then it is cached in the DB for 24h.

## Dynamic content & character portraits

`GET /api/content/shop|missions|achievements|menu|characters` returns
AI-generated content cached in Postgres (24h; character portraits 7 days).
Text is generated by OpenRouter DeepSeek V4 Flash; all images — including
the 3 character portraits — are generated by Cloudflare Workers AI
(Flux Schnell via the `AI` binding, `WORKERS_AI_IMAGE_MODEL`).
`POST /api/content/refresh {"kind":"character"}` regenerates portraits;
refresh-all excludes characters. Seed/local fallback on any failure.

## Neon Object Storage (bucket `my-bucket`)

Generated images (shop / missions / achievements / menu buttons /
character portraits / AI-character sprites) are stored in Neon Object
Storage bucket **`my-bucket`** instead of base64 in Postgres. The DB
keeps only `image_object_key` (e.g. `dynamic/shop/<batch>/<slug>.jpg`)
plus `image_mime`; `GET /api/content/items/:id/image` fetches the object
with a SigV4-signed request and streams it, so the Flutter app is
unchanged. If storage is not configured or an upload fails, images fall
back to base64 in Postgres automatically — generation never breaks.

Setup: get the storage credentials from `neon env pull` or Neon
Console > Connect > Storage, put them in root `.env` / `backend/.dev.vars`
for local dev, and set them as Wrangler secrets for production:

```powershell
npx wrangler secret put AWS_ACCESS_KEY_ID
npx wrangler secret put AWS_SECRET_ACCESS_KEY
npx wrangler secret put AWS_ENDPOINT_URL_S3
npx wrangler secret put AWS_REGION
npm run db:push   # adds image_object_key column (migration 0005)
npm run deploy
```

Bucket name is the `NEON_STORAGE_BUCKET` var in `wrangler.toml`
(default `my-bucket`). Images move to the bucket only after the secrets
are set and new content is generated/refreshed. Existing base64 rows
keep working; move them with `POST /api/content/migrate-images`
(migrates up to 50 rows per call, safe to repeat).
