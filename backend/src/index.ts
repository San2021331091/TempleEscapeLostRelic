import { Hono } from "hono";
import { cors } from "hono/cors";
import { and, asc, desc, eq, gt, like, notLike, sql } from "drizzle-orm";
import { createDb } from "./db/client";
import { aiResults, conversations, dynamicContentItems, gameRuns, messages, playerProgress, players } from "./db/schema";
import { isUuid, validatePlayerBody, validatePlayerPatch, validateProgressBody, validateRunBody } from "./services/game";
import { chatWithOpenRouter, type ChatMessage } from "./services/openrouter";
import { openRouterModel, type Env } from "./types";
import {
  base64ToBytes,
  buildObjectKey,
  getObject,
  isObjectStorageConfigured,
  putObject,
  storeGeneratedImage,
} from "./services/objectStorage";
import {
  CONTENT_KINDS,
  MENU_ACTIONS,
  AI_SPRITE_ACTIONS,
  generateAiCharacterConcept,
  generateAiSprite,
  generateItemImage,
  generateItemsWithOpenRouter,
  seedItems,
  type ContentKind,
  type GeneratedItem,
} from "./services/dynamicContent";

const app = new Hono<{ Bindings: Env }>();

app.use("*", cors());

const UUID_RE =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export function validateChatBody(body: unknown):
  | { ok: true; message: string; conversationId?: string }
  | { ok: false; error: string } {
  if (typeof body !== "object" || body === null) {
    return { ok: false, error: "JSON body is required" };
  }
  const b = body as Record<string, unknown>;
  const message = typeof b.message === "string" ? b.message.trim() : "";
  if (!message) return { ok: false, error: "message is required" };
  if (message.length > 4000) {
    return { ok: false, error: "message is too long (max 4000 characters)" };
  }
  let conversationId: string | undefined;
  if (b.conversationId !== undefined && b.conversationId !== null) {
    if (typeof b.conversationId !== "string" || !UUID_RE.test(b.conversationId)) {
      return { ok: false, error: "conversationId must be a UUID" };
    }
    conversationId = b.conversationId;
  }
  return { ok: true, message, conversationId };
}

function clampLimit(raw: string | undefined, fallback = 20): number {
  const n = Number(raw);
  if (!Number.isFinite(n) || n <= 0) return fallback;
  return Math.min(Math.floor(n), 100);
}

app.get("/", (c) =>
  c.json({
    ok: true,
    service: "temple-escape-backend",
    model: openRouterModel(c.env),
  }),
);

app.get("/api/health/db", async (c) => {
  try {
    const db = createDb(c.env);
    await db.execute(sql`select 1`);
    return c.json({ ok: true, database: "connected" });
  } catch (err) {
    console.error("health/db failed", err);
    const code = (err as { code?: string })?.code;
    const parts: string[] = [];
    let cur: unknown = err;
    for (let i = 0; i < 4 && cur; i++) {
      const e = cur as Error & { errors?: unknown[]; code?: string };
      parts.push(
        `${e?.name ?? typeof cur}: ${e?.message ?? String(cur)}` +
          (e?.code ? ` [${e.code}]` : ""),
      );
      if (Array.isArray(e?.errors)) {
        for (const sub of e.errors.slice(0, 3)) {
          const se = sub as Error & { code?: string };
          parts.push(
            `sub: ${se?.name ?? typeof sub}: ${se?.message ?? String(sub)}` +
              (se?.code ? ` [${se.code}]` : ""),
          );
        }
      }
      cur = (cur as { cause?: unknown })?.cause;
    }
    const raw = parts.join(" | cause: ");
    const message = raw
      .replace(/postgres(?:ql)?:\/\/[^\s"']+/gi, "[database-url]")
      .replace(/password=[^\s&]+/gi, "password=[redacted]")
      .slice(0, 600);
    return c.json(
      { ok: false, database: "error", code: code ?? "unknown", message },
      503,
    );
  }
});

app.post("/api/assistant/chat", async (c) => {
  let body: unknown;
  try {
    body = await c.req.json();
  } catch {
    return c.json({ ok: false, error: "Invalid JSON body" }, 400);
  }
  const validated = validateChatBody(body);
  if (!validated.ok) return c.json({ ok: false, error: validated.error }, 400);
  const { message } = validated;
  const model = openRouterModel(c.env);
  if (!c.env.OPENROUTER_API_KEY) {
    return c.json(
      { ok: false, error: "OPENROUTER_API_KEY is not configured" },
      503,
    );
  }

  const db = createDb(c.env);
  let conversationId = validated.conversationId;
  if (conversationId) {
    const existing = await db
      .select({ id: conversations.id })
      .from(conversations)
      .where(eq(conversations.id, conversationId))
      .limit(1);
    if (existing.length === 0) {
      return c.json({ ok: false, error: "Conversation not found" }, 404);
    }
  } else {
    const rawPlayerId = (body as Record<string, unknown>).playerId;
    const playerId = isUuid(rawPlayerId) ? rawPlayerId : null;
    const [created] = await db
      .insert(conversations)
      .values({ title: message.slice(0, 80), playerId })
      .returning({ id: conversations.id });
    conversationId = created.id;
  }

  const historyRows = await db
    .select({ role: messages.role, content: messages.content })
    .from(messages)
    .where(eq(messages.conversationId, conversationId))
    .orderBy(desc(messages.createdAt))
    .limit(10);
  const history: ChatMessage[] = historyRows
    .reverse()
    .filter((m) => m.role === "user" || m.role === "assistant")
    .map((m) => ({ role: m.role as "user" | "assistant", content: m.content }));

  await db.insert(messages).values({
    conversationId,
    role: "user",
    content: message,
  });

  try {
    const result = await chatWithOpenRouter({
      apiKey: c.env.OPENROUTER_API_KEY,
      model,
      history,
      message,
    });
    const [assistantMessage] = await db
      .insert(messages)
      .values({
        conversationId,
        role: "assistant",
        content: result.reply,
      })
      .returning({ id: messages.id });
    const [stored] = await db
      .insert(aiResults)
      .values({
        conversationId,
        messageId: assistantMessage.id,
        prompt: message,
        response: result.reply,
        model: result.model,
        promptTokens: result.usage.promptTokens,
        completionTokens: result.usage.completionTokens,
        totalTokens: result.usage.totalTokens,
        latencyMs: result.latencyMs,
        status: "success",
      })
      .returning({ id: aiResults.id });
    await db
      .update(conversations)
      .set({ updatedAt: new Date() })
      .where(eq(conversations.id, conversationId));
    return c.json({
      ok: true,
      conversationId,
      reply: result.reply,
      model: result.model,
      usage: result.usage,
      resultId: stored.id,
    });
  } catch (err) {
    const safeError =
      err instanceof Error ? err.message : "AI request failed";
    const [stored] = await db
      .insert(aiResults)
      .values({
        conversationId,
        prompt: message,
        model,
        status: "error",
        error: safeError.slice(0, 500),
      })
      .returning({ id: aiResults.id });
    return c.json(
      {
        ok: false,
        error: "AI assistant request failed. Please try again.",
        conversationId,
        resultId: stored.id,
      },
      502,
    );
  }
});

app.get("/api/assistant/conversations", async (c) => {
  const db = createDb(c.env);
  const rows = await db
    .select()
    .from(conversations)
    .orderBy(desc(conversations.updatedAt))
    .limit(clampLimit(c.req.query("limit")));
  return c.json({ ok: true, conversations: rows });
});

app.get("/api/assistant/conversations/:id/messages", async (c) => {
  const id = c.req.param("id");
  if (!UUID_RE.test(id)) {
    return c.json({ ok: false, error: "Invalid conversation id" }, 400);
  }
  const db = createDb(c.env);
  const rows = await db
    .select()
    .from(messages)
    .where(eq(messages.conversationId, id))
    .orderBy(messages.createdAt)
    .limit(200);
  return c.json({ ok: true, conversationId: id, messages: rows });
});

app.get("/api/assistant/results", async (c) => {
  const db = createDb(c.env);
  const rows = await db
    .select()
    .from(aiResults)
    .orderBy(desc(aiResults.createdAt))
    .limit(clampLimit(c.req.query("limit")));
  return c.json({ ok: true, results: rows });
});

async function jsonBody(c: { req: { json: () => Promise<unknown> } }) {
  try { return await c.req.json(); } catch { return null; }
}

app.delete("/api/assistant/conversations/:id", async (c) => {
  const id = c.req.param("id");
  if (!UUID_RE.test(id)) return c.json({ ok: false, error: "Invalid conversation id" }, 400);
  const db = createDb(c.env);
  const deleted = await db.delete(conversations).where(eq(conversations.id, id)).returning({ id: conversations.id });
  if (deleted.length === 0) return c.json({ ok: false, error: "Conversation not found" }, 404);
  return c.json({ ok: true, deleted: true, conversationId: id });
});

// ---- Game backend: players, runs, progress, leaderboard ----
app.post("/api/players", async (c) => {
  const validated = validatePlayerBody(await jsonBody(c));
  if (!validated.ok) return c.json({ ok: false, error: validated.error }, 400);
  const db = createDb(c.env);
  const [player] = await db.insert(players)
    .values({ deviceId: validated.deviceId, displayName: validated.displayName })
    .onConflictDoUpdate({ target: players.deviceId, set: { updatedAt: new Date() } })
    .returning();
  await db.insert(playerProgress).values({ playerId: player.id }).onConflictDoNothing();
  return c.json({ ok: true, player });
});

app.get("/api/players/:id", async (c) => {
  const id = c.req.param("id");
  if (!isUuid(id)) return c.json({ ok: false, error: "Invalid player id" }, 400);
  const db = createDb(c.env);
  const [player] = await db.select().from(players).where(eq(players.id, id)).limit(1);
  if (!player) return c.json({ ok: false, error: "Player not found" }, 404);
  return c.json({ ok: true, player });
});

app.patch("/api/players/:id", async (c) => {
  const id = c.req.param("id");
  if (!isUuid(id)) return c.json({ ok: false, error: "Invalid player id" }, 400);
  const validated = validatePlayerPatch(await jsonBody(c));
  if (!validated.ok) return c.json({ ok: false, error: validated.error }, 400);
  const db = createDb(c.env);
  const [player] = await db.update(players)
    .set({ ...validated.patch, updatedAt: new Date() })
    .where(eq(players.id, id)).returning();
  if (!player) return c.json({ ok: false, error: "Player not found" }, 404);
  return c.json({ ok: true, player });
});

app.post("/api/game/runs", async (c) => {
  const validated = validateRunBody(await jsonBody(c));
  if (!validated.ok) return c.json({ ok: false, error: validated.error }, 400);
  const db = createDb(c.env);
  const result = await db.transaction(async (tx) => {
    let player;
    if (validated.playerId) {
      [player] = await tx.select().from(players).where(eq(players.id, validated.playerId)).limit(1);
      if (!player) return null;
    } else {
      [player] = await tx.insert(players).values({ deviceId: validated.deviceId! })
        .onConflictDoUpdate({ target: players.deviceId, set: { updatedAt: new Date() } }).returning();
    }
    const [run] = await tx.insert(gameRuns).values({
      playerId: player.id, score: validated.score, distanceM: validated.distanceM,
      coins: validated.coins, gems: validated.gems, character: validated.character,
      environmentReached: validated.environmentReached, deathReason: validated.deathReason,
      multiplierMax: validated.multiplierMax, durationSec: validated.durationSec,
    }).returning();
    const [updated] = await tx.update(players).set({
      coins: sql`${players.coins} + ${validated.coins}`,
      gems: sql`${players.gems} + ${validated.gems}`,
      highScore: sql`greatest(${players.highScore}, ${validated.score})`,
      totalDistanceM: sql`${players.totalDistanceM} + ${validated.distanceM}`,
      totalRuns: sql`${players.totalRuns} + 1`,
      selectedCharacter: validated.character,
      updatedAt: new Date(),
    }).where(eq(players.id, player.id)).returning();
    const [{ value }] = await tx.select({ value: sql<number>`count(*)::int` })
      .from(players).where(gt(players.highScore, updated.highScore));
    return { run, player: updated, rank: Number(value) + 1 };
  });
  if (!result) return c.json({ ok: false, error: "Player not found" }, 404);
  return c.json({ ok: true, ...result });
});

app.get("/api/game/leaderboard", async (c) => {
  const db = createDb(c.env);
  const rows = await db.select({
    playerId: players.id, displayName: players.displayName,
    highScore: players.highScore, totalDistanceM: players.totalDistanceM,
    totalRuns: players.totalRuns, selectedCharacter: players.selectedCharacter,
  }).from(players).orderBy(desc(players.highScore), desc(players.totalDistanceM))
    .limit(clampLimit(c.req.query("limit")));
  return c.json({ ok: true, leaderboard: rows.map((r, i) => ({ rank: i + 1, ...r })) });
});

app.get("/api/players/:id/runs", async (c) => {
  const id = c.req.param("id");
  if (!isUuid(id)) return c.json({ ok: false, error: "Invalid player id" }, 400);
  const db = createDb(c.env);
  const rows = await db.select().from(gameRuns).where(eq(gameRuns.playerId, id))
    .orderBy(desc(gameRuns.createdAt)).limit(clampLimit(c.req.query("limit")));
  return c.json({ ok: true, playerId: id, runs: rows });
});

app.get("/api/players/:id/progress", async (c) => {
  const id = c.req.param("id");
  if (!isUuid(id)) return c.json({ ok: false, error: "Invalid player id" }, 400);
  const db = createDb(c.env);
  const [progress] = await db.select().from(playerProgress).where(eq(playerProgress.playerId, id)).limit(1);
  if (!progress) return c.json({ ok: false, error: "Progress not found" }, 404);
  return c.json({ ok: true, progress });
});

app.put("/api/players/:id/progress", async (c) => {
  const id = c.req.param("id");
  if (!isUuid(id)) return c.json({ ok: false, error: "Invalid player id" }, 400);
  const validated = validateProgressBody(await jsonBody(c));
  if (!validated.ok) return c.json({ ok: false, error: validated.error }, 400);
  const db = createDb(c.env);
  const [player] = await db.select({ id: players.id }).from(players).where(eq(players.id, id)).limit(1);
  if (!player) return c.json({ ok: false, error: "Player not found" }, 404);
  const { ok: _ok, ...fields } = validated;
  const values = { playerId: id, ...fields, updatedAt: new Date() };
  const [progress] = await db.insert(playerProgress).values(values)
    .onConflictDoUpdate({ target: playerProgress.playerId, set: values }).returning();
  return c.json({ ok: true, progress });
});


// ---- Dynamic AI content: shop / missions / achievements / menu ----
// ("menu" = the Leaderboard screen's dynamic bottom buttons;
//  "character" = Workers AI character portraits, 7-day cache.)
// Items are generated by OpenRouter (DeepSeek V4 Flash), illustrated by
// Cloudflare Workers AI, cached in Postgres for 24h. Any failure falls
// back to seed content so the game never sees a 500 here.

type ContentRow = typeof dynamicContentItems.$inferSelect;

function serializeContentItem(row: ContentRow) {
  const { imageBase64, imageObjectKey, ...rest } = row;
  return {
    ...rest,
    imageUrl:
      imageBase64 || imageObjectKey
        ? `/api/content/items/${row.id}/image`
        : null,
  };
}

function seedResponse(kind: ContentKind) {
  const now = new Date();
  return {
    ok: true,
    kind,
    source: "seed",
    batchId: "seed",
    expiresAt: new Date(now.getTime() + 3600_000).toISOString(),
    items: seedItems(kind).map((item, i) => ({
      id: `seed-${kind}-${item.slug}`,
      kind,
      ...item,
      imageMime: null,
      imageObjectKey: null,
      imageUrl: null,
      source: "seed",
      isActive: true,
      createdAt: now.toISOString(),
      batchId: "seed",
      sortOrder: i,
    })),
  };
}

const generationInFlight = new Map<ContentKind, Promise<ContentRow[]>>();

async function generateAndStoreBatch(
  env: Env,
  kind: ContentKind,
): Promise<ContentRow[]> {
  let items: GeneratedItem[];
  let source = "ai";
  try {
    items = await generateItemsWithOpenRouter(env, kind);
  } catch (err) {
    console.error(`dynamic content generation failed (${kind}), using seed`, err);
    items = seedItems(kind);
    source = "seed";
  }
  // All images (incl. character portraits) via Cloudflare Workers AI.
  const images = await Promise.all(
    items.map((item) => generateItemImage(env, item, kind)),
  );
  if (kind === "character") {
    source = images.some(Boolean) ? "ai" : "seed";
  }
  const batchId = `${kind}-${Date.now()}`;
  // Upload to Neon Object Storage (my-bucket) when configured; the DB
  // then keeps only the object key. Base64 fallback otherwise.
  const storedImages = await Promise.all(
    items.map((item, i) =>
      storeGeneratedImage(env, kind, batchId, item.slug, images[i]),
    ),
  );
  const expiresAt = new Date(
    Date.now() + (kind === "character" ? 7 * 24 : 24) * 3600_000,
  );
  const db = createDb(env);
  return db.transaction(async (tx) => {
    await tx
      .update(dynamicContentItems)
      .set({ isActive: false })
      .where(
        and(
          eq(dynamicContentItems.kind, kind),
          eq(dynamicContentItems.isActive, true),
          // Unlockable AI-character sprite batches share kind=character
          // but must never be deactivated by portrait regeneration.
          notLike(dynamicContentItems.batchId, "ai-char-%"),
        ),
      );
    return tx
      .insert(dynamicContentItems)
      .values(
        items.map((item, i) => ({
          kind,
          ...item,
          ...storedImages[i],
          batchId,
          source,
          isActive: true,
          expiresAt,
        })),
      )
      .returning();
  });
}

async function getOrGenerateContent(
  env: Env,
  kind: ContentKind,
  force: boolean,
): Promise<ContentRow[]> {
  if (!force) {
    const db = createDb(env);
    const rows = await db
      .select()
      .from(dynamicContentItems)
      .where(
        and(
          eq(dynamicContentItems.kind, kind),
          eq(dynamicContentItems.isActive, true),
          gt(dynamicContentItems.expiresAt, new Date()),
          notLike(dynamicContentItems.batchId, "ai-char-%"),
        ),
      )
      .orderBy(asc(dynamicContentItems.sortOrder));
    if (rows.length >= 3) {
      // A character batch whose portrait generation failed (no images)
      // must retry on next fetch, not sit imageless for 7 days.
      if (kind === "character" && !rows.some((r) => r.imageBase64 || r.imageObjectKey)) {
        // fall through to regeneration
      } else
      // A cached "menu" batch from before the bottom-button actions
      // changed (play/leaderboard/shop) must regenerate, not be served.
      if (kind !== "menu") return rows;
      const actions = new Set(rows.map((r) => r.action));
      if (
        rows.length === MENU_ACTIONS.length &&
        MENU_ACTIONS.every((a) => actions.has(a))
      ) {
        return rows;
      }
    }
  }
  let pending = generationInFlight.get(kind);
  if (!pending) {
    pending = generateAndStoreBatch(env, kind).finally(() =>
      generationInFlight.delete(kind),
    );
    generationInFlight.set(kind, pending);
  }
  return pending;
}

async function contentResponse(env: Env, kind: ContentKind, force: boolean) {
  try {
    const rows = await getOrGenerateContent(env, kind, force);
    if (rows.length === 0) return seedResponse(kind);
    return {
      ok: true,
      kind,
      source: rows[0].source,
      batchId: rows[0].batchId,
      expiresAt: rows[0].expiresAt,
      items: rows.map(serializeContentItem),
    };
  } catch (err) {
    // e.g. table not pushed yet, DB unreachable: seed keeps game working.
    console.error(`dynamic content unavailable (${kind})`, err);
    return seedResponse(kind);
  }
}

for (const kind of CONTENT_KINDS) {
  const path =
    kind === "shop" || kind === "menu" ? kind : `${kind}s`;
  app.get(`/api/content/${path}`, async (c) =>
    c.json(await contentResponse(c.env, kind, false)),
  );
}

app.post("/api/content/refresh", async (c) => {
  const body = (await jsonBody(c)) as { kind?: unknown } | null;
  const requested =
    typeof body?.kind === "string" &&
    (CONTENT_KINDS as string[]).includes(body.kind)
      ? (body.kind as ContentKind)
      : null;
  // Refresh-all deliberately excludes "character" (7-day cache); it only
  // regenerates via {"kind":"character"} or when the cache expires.
  const kinds = requested
    ? [requested]
    : CONTENT_KINDS.filter((k) => k !== "character");
  const results: Record<string, unknown> = {};
  for (const kind of kinds) {
    results[kind] = await contentResponse(c.env, kind, true);
  }
  return c.json({ ok: true, refreshed: kinds, content: results });
});


// ---- Unlockable AI character (4th slot) ----
// POST unlock: invent character (OpenRouter text, pool fallback) +
// Workers AI portrait/back-view sprites, stored as one ai-char batch in
// dynamic_content_items (kind=character, action=portrait|run-a|run-b|
// jump|slide). requestId makes retries idempotent: same id returns the
// same batch instead of generating/charging again client-side.
function aiCharacterResponse(rows: ContentRow[]) {
  const first = rows[0];
  const sprites: Record<string, string | null> = {};
  for (const a of AI_SPRITE_ACTIONS) {
    const row = rows.find((r) => r.action === a);
    sprites[a] =
      row?.imageBase64 || row?.imageObjectKey
        ? `/api/content/items/${row.id}/image`
        : null;
  }
  return {
    ok: true,
    character: first
      ? {
          id: first.batchId,
          batchId: first.batchId,
          name: first.title,
          description: first.description,
          outfit: first.iconPrompt,
          source: first.source,
          sprites,
        }
      : null,
  };
}

async function latestAiCharacterRows(env: Env, batchId?: string) {
  const db = createDb(env);
  const rows = await db
    .select()
    .from(dynamicContentItems)
    .where(
      and(
        eq(dynamicContentItems.kind, "character"),
        eq(dynamicContentItems.isActive, true),
        like(dynamicContentItems.batchId, "ai-char-%"),
        ...(batchId ? [eq(dynamicContentItems.batchId, batchId)] : []),
      ),
    )
    .orderBy(desc(dynamicContentItems.createdAt), asc(dynamicContentItems.sortOrder));
  if (rows.length === 0) return [];
  const latest = rows[0].batchId;
  return rows.filter((r) => r.batchId === latest);
}

app.get("/api/content/characters/unlocked", async (c) => {
  try {
    return c.json(aiCharacterResponse(await latestAiCharacterRows(c.env)));
  } catch (err) {
    console.error("unlocked character fetch failed", err);
    return c.json({ ok: true, character: null });
  }
});

async function handleAiCharacterCreate(c: any, created: boolean) {
  const body = (await jsonBody(c)) as { requestId?: unknown; prompt?: unknown; name?: unknown } | null;
  const requestId =
    typeof body?.requestId === "string" &&
    /^[a-zA-Z0-9-]{8,80}$/.test(body.requestId)
      ? body.requestId
      : null;
  const prefix = created ? "ai-created-" : "ai-char-";
  const batchId = requestId ? `${prefix}${requestId}` : `${prefix}${Date.now()}`;
  try {
    if (requestId) {
      const existing = await latestAiCharacterRows(c.env, batchId);
      if (existing.length > 0) return c.json(aiCharacterResponse(existing));
    }
    const concept = await generateAiCharacterConcept(
      c.env,
      fetch,
      created && typeof body?.prompt === "string" ? body.prompt : "",
      created && typeof body?.name === "string" ? body.name : "",
    );
    const images = await Promise.all(
      AI_SPRITE_ACTIONS.map((a) => generateAiSprite(c.env, concept, a)),
    );
    const source = images.some(Boolean) ? "ai" : "seed";
    const storedImages = await Promise.all(
      AI_SPRITE_ACTIONS.map((action, i) =>
        storeGeneratedImage(c.env, "character", batchId, `ai-${action}`, images[i]),
      ),
    );
    const expiresAt = new Date(Date.now() + 365 * 24 * 3600_000);
    const db = createDb(c.env);
    const rows = await db.transaction(async (tx) => {
      if (!created) {
        await tx
          .update(dynamicContentItems)
          .set({ isActive: false })
          .where(
            and(
              eq(dynamicContentItems.kind, "character"),
              eq(dynamicContentItems.isActive, true),
              like(dynamicContentItems.batchId, "ai-char-%"),
            ),
          );
      }
      return tx
        .insert(dynamicContentItems)
        .values(
          AI_SPRITE_ACTIONS.map((action, i) => ({
            kind: "character" as const,
            slug: `ai-${action}`,
            title: concept.name,
            description: concept.description,
            iconPrompt: concept.outfit,
            ...storedImages[i],
            priceCoins: 0,
            priceGems: 0,
            rewardCoins: 0,
            rewardGems: 0,
            targetValue: 0,
            targetType: "distance",
            rarity: "legendary",
            badge: "AI",
            themeColor: "",
            action,
            sortOrder: i,
            batchId,
            source,
            isActive: true,
            expiresAt,
          })),
        )
        .returning();
    });
    return c.json(aiCharacterResponse(rows));
  } catch (err) {
    console.error("AI character unlock failed", err);
    return c.json(
      { ok: false, error: "Character generation failed. Please retry." },
      502,
    );
  }
}

app.post("/api/content/characters/unlock", (c) => handleAiCharacterCreate(c, false));
app.post("/api/content/characters/create", (c) => handleAiCharacterCreate(c, true));

app.get("/api/content/items/:id/image", async (c) => {
  const id = c.req.param("id");
  if (!UUID_RE.test(id)) return c.json({ ok: false, error: "Invalid item id" }, 400);
  const db = createDb(c.env);
  const [row] = await db
    .select({
      imageBase64: dynamicContentItems.imageBase64,
      imageMime: dynamicContentItems.imageMime,
      imageObjectKey: dynamicContentItems.imageObjectKey,
    })
    .from(dynamicContentItems)
    .where(eq(dynamicContentItems.id, id))
    .limit(1);
  if (!row?.imageBase64 && !row?.imageObjectKey) {
    return c.json({ ok: false, error: "Image not found" }, 404);
  }
  const headers = {
    "Content-Type": row.imageMime ?? "image/jpeg",
    "Cache-Control": "public, max-age=86400, immutable",
  };
  if (row.imageObjectKey) {
    const object = await getObject(c.env, row.imageObjectKey);
    if (object) {
      return new Response(object.bytes as BodyInit, {
        headers: {
          ...headers,
          "Content-Type": object.mime ?? headers["Content-Type"],
        },
      });
    }
    if (!row.imageBase64) {
      return c.json({ ok: false, error: "Image not found" }, 404);
    }
  }
  return new Response(base64ToBytes(row.imageBase64!) as BodyInit, {
    headers,
  });
});

// Move existing base64 images into Neon Object Storage (my-bucket) and
// clear the base64 column. Safe to run repeatedly; each call migrates up
// to 50 rows. Requires the AWS_* storage secrets to be configured.
app.post("/api/content/migrate-images", async (c) => {
  if (!isObjectStorageConfigured(c.env)) {
    return c.json(
      { ok: false, error: "Object storage is not configured" },
      503,
    );
  }
  const db = createDb(c.env);
  const rows = await db
    .select()
    .from(dynamicContentItems)
    .where(
      and(
        sql`${dynamicContentItems.imageBase64} is not null`,
        sql`${dynamicContentItems.imageObjectKey} is null`,
      ),
    )
    .limit(50);
  let migrated = 0;
  let failed = 0;
  for (const row of rows) {
    const mime = row.imageMime ?? "image/jpeg";
    const key = buildObjectKey(row.kind, row.batchId, row.slug, mime);
    const uploaded = await putObject(
      c.env,
      key,
      base64ToBytes(row.imageBase64!),
      mime,
    );
    if (!uploaded) {
      failed++;
      continue;
    }
    await db
      .update(dynamicContentItems)
      .set({ imageObjectKey: key, imageBase64: null })
      .where(eq(dynamicContentItems.id, row.id));
    migrated++;
  }
  return c.json({ ok: true, migrated, failed, remaining: rows.length === 50 });
});

app.notFound((c) => c.json({ ok: false, error: "Not found" }, 404));
app.onError((err, c) => {
  console.error("unhandled error", err);
  const code = (err as { code?: string })?.code;
  return c.json(
    { ok: false, error: "Internal server error", code: code ?? "unknown" },
    500,
  );
});

export default app;
