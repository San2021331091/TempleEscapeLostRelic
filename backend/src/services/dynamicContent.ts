import type { Env } from "../types";

export type ContentKind = "shop" | "mission" | "achievement" | "menu" | "character";
export const CONTENT_KINDS: ContentKind[] = ["shop", "mission", "achievement", "menu", "character"];
/** Fixed Leaderboard-screen bottom-button actions (content kind "menu"
 *  is kept for DB compatibility). AI may restyle these buttons but can
 *  never invent new actions/routes. */
export const MENU_ACTIONS = ["play", "shop", "refresh"] as const;
export type MenuAction = (typeof MENU_ACTIONS)[number];
/** The 3 playable characters (ids/names match Flutter CharacterDef).
 *  Portraits are generated via OpenRouter image model; gameplay keeps
 *  local back-view sprites for animation consistency. */
export const CHARACTERS = [
  {
    id: "boy",
    name: "Male Explorer",
    description: "Fast feet, quicker reflexes. The classic temple runner.",
    outfit:
      "young male temple explorer with brown hair, red bandana, brown jacket, backpack, jeans and boots",
  },
  {
    id: "girl",
    name: "Female Explorer",
    description: "Agile and fearless. Slides under anything.",
    outfit:
      "young female temple explorer with a long black braid, green jumpsuit and backpack",
  },
  {
    id: "hunter",
    name: "Older Treasure Hunter",
    description: "Decades of relic hunting. Slow to scare, hard to catch.",
    outfit:
      "older treasure hunter with grey hair, khaki safari hat and outfit, holding a small golden idol",
  },
] as const;
export type CharacterId = (typeof CHARACTERS)[number]["id"];

export const TARGET_TYPES = [
  "distance",
  "coins",
  "gems",
  "runs",
  "dodges",
  "score",
  "characters",
] as const;
export type TargetType = (typeof TARGET_TYPES)[number];
export const RARITIES = ["common", "rare", "epic", "legendary"] as const;

export interface GeneratedItem {
  slug: string;
  title: string;
  description: string;
  iconPrompt: string;
  priceCoins: number;
  priceGems: number;
  rewardCoins: number;
  rewardGems: number;
  targetValue: number;
  targetType: TargetType;
  rarity: string;
  sortOrder: number;
  badge: string;
  themeColor: string;
  action: string;
}

export interface GeneratedImage {
  base64: string;
  mime: string;
}

const clampInt = (v: unknown, min: number, max: number, fallback: number) => {
  const n = typeof v === "number" ? v : Number(v);
  if (!Number.isFinite(n)) return fallback;
  return Math.min(max, Math.max(min, Math.round(n)));
};

const cleanText = (v: unknown, max: number, fallback = "") =>
  typeof v === "string" && v.trim()
    ? v.trim().replace(/\s+/g, " ").slice(0, max)
    : fallback;

export function slugify(title: string, index: number): string {
  const slug = title
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-+|-+$/g, "")
    .slice(0, 48);
  return slug || `item-${index + 1}`;
}

/** Parse an OpenRouter reply that should be JSON; tolerates code fences
 *  and surrounding prose by extracting the outermost JSON object/array. */
export function extractJson(text: string): unknown {
  const trimmed = text.trim().replace(/^```(?:json)?\s*/i, "").replace(/```\s*$/, "");
  try {
    return JSON.parse(trimmed);
  } catch {
    const start = Math.min(
      ...["{", "["].map((c) => {
        const i = trimmed.indexOf(c);
        return i === -1 ? Number.POSITIVE_INFINITY : i;
      }),
    );
    const end = Math.max(trimmed.lastIndexOf("}"), trimmed.lastIndexOf("]"));
    if (!Number.isFinite(start) || end <= start) {
      throw new Error("No JSON found in AI response");
    }
    return JSON.parse(trimmed.slice(start, end + 1));
  }
}

function itemArray(data: unknown, kind: ContentKind): unknown[] {
  if (Array.isArray(data)) return data;
  if (data && typeof data === "object") {
    const obj = data as Record<string, unknown>;
    for (const key of ["items", kind, `${kind}s`, "data"]) {
      if (Array.isArray(obj[key])) return obj[key] as unknown[];
    }
  }
  return [];
}

/** Validate + clamp one kind of AI-generated items. Throws when fewer
 *  than 3 usable items remain, so the caller can use the seed fallback. */
export function validateGeneratedItems(
  data: unknown,
  kind: ContentKind,
): GeneratedItem[] {
  if (kind === "menu") return validateMenuItems(data);
  const raw = itemArray(data, kind);
  const seen = new Set<string>();
  const items: GeneratedItem[] = [];
  for (const entry of raw.slice(0, 12)) {
    if (!entry || typeof entry !== "object") continue;
    const e = entry as Record<string, unknown>;
    const title = cleanText(e.title ?? e.name, 48);
    if (!title) continue;
    let slug = slugify(cleanText(e.slug, 48, title), items.length);
    if (seen.has(slug)) slug = `${slug}-${items.length + 1}`;
    seen.add(slug);
    const rarityRaw = cleanText(e.rarity, 16, "common").toLowerCase();
    const rarity = (RARITIES as readonly string[]).includes(rarityRaw)
      ? rarityRaw
      : "common";
    const targetRaw = cleanText(e.targetType ?? e.target_type, 16, "distance").toLowerCase();
    const targetType = (TARGET_TYPES as readonly string[]).includes(targetRaw)
      ? (targetRaw as TargetType)
      : "distance";
    const targetCaps: Record<TargetType, number> = {
      distance: 5000,
      coins: 5000,
      gems: 200,
      runs: 100,
      dodges: 500,
      score: 50000,
      characters: 3,
    };
    items.push({
      slug,
      title,
      description: cleanText(
        e.description,
        160,
        kind === "shop"
          ? "A mysterious temple treasure."
          : "Complete this temple challenge.",
      ),
      iconPrompt: cleanText(
        e.iconPrompt ?? e.icon_prompt ?? e.imagePrompt,
        240,
        title,
      ),
      priceCoins:
        kind === "shop" ? clampInt(e.priceCoins ?? e.price_coins, 0, 5000, 250) : 0,
      priceGems:
        kind === "shop" ? clampInt(e.priceGems ?? e.price_gems, 0, 50, 0) : 0,
      rewardCoins:
        kind === "shop" ? 0 : clampInt(e.rewardCoins ?? e.reward_coins, 10, 1000, 100),
      rewardGems:
        kind === "shop" ? 0 : clampInt(e.rewardGems ?? e.reward_gems, 0, 25, 0),
      targetValue:
        kind === "shop"
          ? 0
          : clampInt(e.targetValue ?? e.target_value, 1, targetCaps[targetType], 100),
      targetType,
      rarity,
      sortOrder: items.length,
      badge: "",
      themeColor: "",
      action: "",
    });
    if (items.length >= 6) break;
  }
  if (items.length < 3) {
    throw new Error(`AI returned too few usable ${kind} items`);
  }
  return items;
}


const MENU_THEME_COLORS: Record<string, string> = {
  orange: "#EF6C00", green: "#2E7D32", gold: "#F9A825", purple: "#6A1B9A",
  blue: "#1565C0", red: "#C62828", teal: "#00838F", pink: "#AD1457",
};
const MENU_DEFAULTS: Record<MenuAction, {label:string;subtitle:string;badge:string;color:string;icon:string}> = {
  play: { label: "PLAY", subtitle: "Outrun the guardian", badge: "", color: "#EF6C00", icon: "golden temple gate with running explorer silhouette" },
  shop: { label: "SHOP", subtitle: "Gear up for the run", badge: "", color: "#2E7D32", icon: "temple market stall with gems and potions" },
  refresh: { label: "REFRESH", subtitle: "Latest scores", badge: "", color: "#1565C0", icon: "golden circular arrows around a temple trophy" },
};

function cleanThemeColor(v: unknown, fallback: string): string {
  const raw = cleanText(v, 16).toLowerCase();
  if (/^#[0-9a-f]{6}$/.test(raw)) return raw.toUpperCase();
  return MENU_THEME_COLORS[raw] ?? fallback;
}

/** Leaderboard bottom buttons: exactly one entry per fixed action. AI supplies label,
 *  subtitle, badge, colour, order and image prompt only; unknown or
 *  duplicate actions are dropped, missing actions throw -> seed fallback. */
export function validateMenuItems(data: unknown): GeneratedItem[] {
  const raw = itemArray(data, "menu");
  const byAction = new Map<MenuAction, GeneratedItem>();
  for (const entry of raw.slice(0, 12)) {
    if (!entry || typeof entry !== "object") continue;
    const e = entry as Record<string, unknown>;
    const actionRaw = cleanText(e.action, 16).toLowerCase();
    if (!(MENU_ACTIONS as readonly string[]).includes(actionRaw)) continue;
    const action = actionRaw as MenuAction;
    if (byAction.has(action)) continue;
    const d = MENU_DEFAULTS[action];
    byAction.set(action, {
      slug: `menu-${action}`,
      title: cleanText(e.label ?? e.title ?? e.name, 20, d.label),
      description: cleanText(e.subtitle ?? e.description ?? e.tagline, 48, d.subtitle),
      iconPrompt: cleanText(e.iconPrompt ?? e.icon_prompt ?? e.imagePrompt, 240, d.icon),
      priceCoins: 0, priceGems: 0, rewardCoins: 0, rewardGems: 0,
      targetValue: 0, targetType: "distance", rarity: "common",
      sortOrder: clampInt(e.sortOrder ?? e.sort_order ?? e.order, 0, 2, MENU_ACTIONS.indexOf(action)),
      badge: cleanText(e.badge, 16),
      themeColor: cleanThemeColor(e.themeColor ?? e.theme_color ?? e.color, d.color),
      action,
    });
  }
  if (byAction.size !== MENU_ACTIONS.length) {
    throw new Error("AI menu content must cover play, shop and refresh exactly once");
  }
  return [...byAction.values()]
    .sort((a, b) => a.sortOrder - b.sortOrder || MENU_ACTIONS.indexOf(a.action as MenuAction) - MENU_ACTIONS.indexOf(b.action as MenuAction))
    .map((item, i) => ({ ...item, sortOrder: i }));
}

/** Built-in seed content: used whenever OpenRouter is unavailable or its
 *  output cannot be validated, so the game never sees a 500. */
export function seedItems(kind: ContentKind): GeneratedItem[] {
  const base = {
    priceCoins: 0,
    priceGems: 0,
    rewardCoins: 0,
    rewardGems: 0,
    targetValue: 0,
    targetType: "distance" as TargetType,
    rarity: "common",
    badge: "",
    themeColor: "",
    action: "",
  };
  if (kind === "character") {
    return CHARACTERS.map((c, i) => ({
      ...base,
      slug: c.id,
      title: c.name,
      description: c.description,
      iconPrompt: c.outfit,
      action: c.id,
      sortOrder: i,
    }));
  }
  if (kind === "menu") {
    return MENU_ACTIONS.map((action, i) => {
      const d = MENU_DEFAULTS[action];
      return {
        ...base,
        slug: `menu-${action}`,
        title: d.label,
        description: d.subtitle,
        iconPrompt: d.icon,
        badge: d.badge,
        themeColor: d.color,
        action,
        sortOrder: i,
      };
    });
  }
  const rows: Array<Partial<GeneratedItem> & { title: string; description: string }> =
    kind === "shop"
      ? [
          { title: "Magnet+", description: "Coin magnet lasts 50% longer.", priceCoins: 400, rarity: "rare" },
          { title: "Guardian Shield", description: "Start every run with a shield.", priceCoins: 600, rarity: "epic" },
          { title: "Golden Touch", description: "+25% coins from every run.", priceCoins: 900, rarity: "epic" },
          { title: "Head Start", description: "The guardian starts further behind.", priceCoins: 500, rarity: "rare" },
          { title: "Swift Sandals", description: "Lane changes feel snappier.", priceCoins: 350, rarity: "common" },
          { title: "Relic Charm", description: "A lucky charm from the lost temple.", priceCoins: 750, priceGems: 5, rarity: "legendary" },
        ]
      : kind === "mission"
        ? [
            { title: "Jungle Sprint", description: "Reach 500 m in one run.", targetType: "distance", targetValue: 500, rewardCoins: 50 },
            { title: "Deep Temple", description: "Reach 2,000 m in one run.", targetType: "distance", targetValue: 2000, rewardCoins: 200, rarity: "rare" },
            { title: "Coin Purse", description: "Hold 100 coins.", targetType: "coins", targetValue: 100, rewardCoins: 50 },
            { title: "Gem Collector", description: "Collect 10 gems in total.", targetType: "gems", targetValue: 10, rewardCoins: 150, rarity: "rare" },
            { title: "Seasoned Runner", description: "Play 10 runs.", targetType: "runs", targetValue: 10, rewardCoins: 100 },
            { title: "Trap Dancer", description: "Dodge 50 obstacles.", targetType: "dodges", targetValue: 50, rewardCoins: 120, rarity: "epic" },
          ]
        : [
            { title: "First Steps", description: "Finish a run.", targetType: "runs", targetValue: 1, rewardCoins: 25 },
            { title: "Marathon Runner", description: "Reach 1,000 m in one run.", targetType: "distance", targetValue: 1000, rewardCoins: 100, rarity: "rare" },
            { title: "Temple Legend", description: "Reach 3,000 m in one run.", targetType: "distance", targetValue: 3000, rewardCoins: 300, rewardGems: 5, rarity: "legendary" },
            { title: "Coin Collector", description: "Hold 500 coins.", targetType: "coins", targetValue: 500, rewardCoins: 100, rarity: "rare" },
            { title: "Gem Hunter", description: "Collect 25 gems.", targetType: "gems", targetValue: 25, rewardCoins: 150, rarity: "epic" },
            { title: "High Scorer", description: "Score 10,000 points.", targetType: "score", targetValue: 10000, rewardCoins: 250, rarity: "epic" },
          ];
  return rows.map((r, i) => ({
    ...base,
    ...r,
    slug: slugify(r.title, i),
    iconPrompt: r.title,
    sortOrder: i,
  })) as GeneratedItem[];
}

const KIND_BRIEF: Record<ContentKind, string> = {
  shop: `6 shop upgrade items for an endless runner (power-up upgrades, charms, gear). Each item: {"title","description","priceCoins" (100-2000),"priceGems" (0-20, mostly 0),"rarity" (common|rare|epic|legendary),"iconPrompt" (short visual description of the item only)}`,
  mission: `6 missions. Each item: {"title","description","targetType" (distance|coins|gems|runs|dodges|score),"targetValue" (sensible: distance 300-3000, coins 100-2000, gems 5-50, runs 3-30, dodges 25-200, score 2000-20000),"rewardCoins" (50-500),"rewardGems" (0-10),"rarity","iconPrompt"}`,
  menu: `exactly 3 bottom buttons for the leaderboard screen, one for each fixed action "play", "shop", "refresh" (never invent other actions). Each item: {"action","label" (max 18 chars, punchy and recognisable for its action), "subtitle" (max 40 chars tagline), "badge" (optional max 12 chars like NEW or DAILY, or ""), "themeColor" (hex like #EF6C00), "sortOrder" (0,1,2), "iconPrompt" (short visual for a game button icon)}`,
  character: `the 3 fixed playable characters (portraits generated separately, never text-generated)`,
  achievement: `6 achievements (long-term feats). Each item: {"title","description","targetType" (distance|coins|gems|runs|dodges|score|characters),"targetValue" (harder than missions),"rewardCoins" (50-800),"rewardGems" (0-15),"rarity","iconPrompt" (badge/medallion visual)}`,
};

export async function generateItemsWithOpenRouter(
  env: Env,
  kind: ContentKind,
  fetchFn: typeof fetch = fetch,
): Promise<GeneratedItem[]> {
  if (kind === "character") return seedItems("character");
  if (!env.OPENROUTER_API_KEY) throw new Error("OPENROUTER_API_KEY not configured");
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 45_000);
  try {
    const res = await fetchFn("https://openrouter.ai/api/v1/chat/completions", {
      method: "POST",
      headers: {
        Authorization: `Bearer ${env.OPENROUTER_API_KEY}`,
        "Content-Type": "application/json",
        "HTTP-Referer": "https://temple-escape.local",
        "X-Title": "Temple Escape Dynamic Content",
      },
      body: JSON.stringify({
        model: env.OPENROUTER_MODEL?.trim() || "deepseek/deepseek-v4-flash",
        temperature: 0.9,
        messages: [
          {
            role: "system",
            content:
              'You generate game content for "Temple Escape: Lost Relic", a temple endless runner with a guardian monster, coins, gems and power-ups. Reply with ONLY valid JSON, no markdown, no commentary: {"items":[...]}',
          },
          {
            role: "user",
            content: `Generate ${KIND_BRIEF[kind]}. Fresh, varied, temple-adventure themed names. Descriptions under 90 characters.`,
          },
        ],
      }),
      signal: controller.signal,
    });
    if (!res.ok) throw new Error(`OpenRouter request failed with status ${res.status}`);
    const data = (await res.json()) as {
      choices?: Array<{ message?: { content?: unknown } }>;
    };
    const content = data.choices?.[0]?.message?.content;
    if (typeof content !== "string" || !content.trim()) {
      throw new Error("OpenRouter returned an empty response");
    }
    return validateGeneratedItems(extractJson(content), kind);
  } finally {
    clearTimeout(timer);
  }
}

function bytesToBase64(bytes: Uint8Array): string {
  let binary = "";
  const chunk = 0x8000;
  for (let i = 0; i < bytes.length; i += chunk) {
    binary += String.fromCharCode(...bytes.subarray(i, i + chunk));
  }
  return btoa(binary);
}

/** Normalise Workers AI image output: flux-1-schnell returns
 *  {image: base64 jpeg}; SDXL-style models return binary/stream. */
export async function extractImage(result: unknown): Promise<GeneratedImage | null> {
  if (!result) return null;
  if (typeof result === "object" && "image" in (result as Record<string, unknown>)) {
    const image = (result as Record<string, unknown>).image;
    if (typeof image === "string" && image.length > 100) {
      return { base64: image, mime: "image/jpeg" };
    }
    if (image instanceof Uint8Array) {
      return { base64: bytesToBase64(image), mime: "image/png" };
    }
  }
  if (result instanceof Uint8Array) {
    return { base64: bytesToBase64(result), mime: "image/png" };
  }
  if (result instanceof ArrayBuffer) {
    return { base64: bytesToBase64(new Uint8Array(result)), mime: "image/png" };
  }
  if (typeof ReadableStream !== "undefined" && result instanceof ReadableStream) {
    const buf = await new Response(result as ReadableStream).arrayBuffer();
    if (buf.byteLength > 0) {
      return { base64: bytesToBase64(new Uint8Array(buf)), mime: "image/png" };
    }
  }
  return null;
}

export function imagePromptFor(item: GeneratedItem, kind: ContentKind): string {
  const subject =
    kind === "achievement"
      ? `ornate golden achievement badge medallion: ${item.iconPrompt}`
      : kind === "mission"
        ? `adventure quest emblem: ${item.iconPrompt}`
        : kind === "character"
        ? `full-body character portrait: ${item.iconPrompt}`
        : kind === "menu"
          ? `leaderboard bottom button emblem: ${item.iconPrompt}`
          : `game shop item icon: ${item.iconPrompt}`;
  if (kind === "character") {
    return (
      `${subject}, standing hero pose facing the camera, ancient temple ` +
      `adventure theme, vibrant cartoon game art, rich gold and emerald ` +
      `colours, plain dark jungle background, single character centered, ` +
      `no text, no letters, no watermark`
    ).slice(0, 500);
  }
  return (
    `Mobile game icon, ${subject}, ancient temple adventure theme, ` +
    `rich gold and emerald colours, centered single object, dark jungle ` +
    `background, vibrant cartoon game art, no text, no letters, no watermark`
  ).slice(0, 500);
}

/** Generate one image via Workers AI; null when the binding is missing
 *  (local node dev) or generation fails — never throws. */
export async function generateItemImage(
  env: Env,
  item: GeneratedItem,
  kind: ContentKind,
): Promise<GeneratedImage | null> {
  if (!env.AI?.run) return null;
  const model =
    env.WORKERS_AI_IMAGE_MODEL?.trim() || "@cf/black-forest-labs/flux-1-schnell";
  try {
    const result = await Promise.race([
      env.AI.run(model, { prompt: imagePromptFor(item, kind), steps: 4 }),
      new Promise<never>((_, reject) => {
        const timer = setTimeout(
          () => reject(new Error("image generation timeout")),
          40_000,
        );
        (timer as { unref?: () => void }).unref?.();
      }),
    ]);
    return await extractImage(result);
  } catch (err) {
    console.error("Workers AI image failed", item.slug, err);
    return null;
  }
}


// ---- Unlockable AI character (4th slot) ----
// Existing boy/girl/hunter stay as-is. On unlock, a brand-new character
// is invented (name/outfit text via OpenRouter DeepSeek, fallback pool)
// and ALL its images are generated by Cloudflare Workers AI: portrait +
// back-view run A / run B / jump / slide sprites on pure white, which
// the Flutter client white-keys to transparency for gameplay.
export const AI_SPRITE_ACTIONS = ["portrait", "run-a", "run-b", "jump", "slide"] as const;
export type AiSpriteAction = (typeof AI_SPRITE_ACTIONS)[number];

export interface AiCharacterConcept {
  name: string;
  description: string;
  outfit: string;
}

const AI_CHARACTER_POOL: AiCharacterConcept[] = [
  { name: "Kira the Cartographer", description: "Maps paths no guardian has ever seen.", outfit: "female explorer with curly dark hair in a topknot, teal scarf, tan vest with map scrolls, cargo trousers and climbing boots, brass compass on belt" },
  { name: "Dario Flint", description: "A relic thief with a grin and very fast shoes.", outfit: "male explorer with slicked black hair, crimson hooded jacket, fingerless gloves, dark trousers, red running shoes, small satchel" },
  { name: "Professor Wren", description: "Decodes traps mid-sprint, barely breaks stride.", outfit: "older female scholar with silver bob hair, round glasses, olive field coat, satchel of books, sturdy boots" },
  { name: "Tomas Verde", description: "Jungle guide who treats lava as a shortcut.", outfit: "male jungle guide with short beard, wide-brim hat, green shirt, machete sheath, khaki shorts and hiking boots" },
  { name: "Sana Ember", description: "Fire-dancer turned temple runner.", outfit: "female explorer with long auburn ponytail, amber-orange tunic, gold armbands, dark leggings and light boots" },
  { name: "Old Man Kofi", description: "He has outrun this guardian before. Twice.", outfit: "elderly male explorer with white beard, patterned indigo robe over explorer gear, wooden staff, sandals" },
];

export function fallbackAiCharacter(seed = Date.now()): AiCharacterConcept {
  return AI_CHARACTER_POOL[Math.abs(Math.floor(seed)) % AI_CHARACTER_POOL.length];
}

export function validateAiCharacter(data: unknown): AiCharacterConcept {
  const obj = (data && typeof data === "object" ? data : {}) as Record<string, unknown>;
  const inner = (obj.character && typeof obj.character === "object"
    ? obj.character : obj) as Record<string, unknown>;
  const name = cleanText(inner.name, 40);
  const outfit = cleanText(inner.outfit ?? inner.appearance, 240);
  if (!name || outfit.length < 20) throw new Error("AI character concept incomplete");
  return {
    name,
    description: cleanText(inner.description, 120, "A mysterious new temple explorer."),
    outfit,
  };
}

export function sanitizeCharacterPrompt(v: unknown): string {
  if (typeof v !== "string") return "";
  return v.replace(/[\u0000-\u001f<>]/g, " ").replace(/\s+/g, " ").trim().slice(0, 240);
}

export async function generateAiCharacterConcept(
  env: Env,
  fetchFn: typeof fetch = fetch,
  userPrompt = "",
  userName = "",
): Promise<AiCharacterConcept> {
  const prompt = sanitizeCharacterPrompt(userPrompt);
  const name = sanitizeCharacterPrompt(userName).slice(0, 40);
  const fallback = (): AiCharacterConcept =>
    prompt
      ? {
          name: name || "Custom Explorer",
          description: `Created from: ${prompt}`.slice(0, 120),
          outfit: prompt.length >= 20 ? prompt : `${prompt}, temple explorer outfit with backpack and running boots`,
        }
      : fallbackAiCharacter();
  if (!env.OPENROUTER_API_KEY) return fallback();
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 30_000);
  try {
    const res = await fetchFn("https://openrouter.ai/api/v1/chat/completions", {
      method: "POST",
      headers: {
        Authorization: `Bearer ${env.OPENROUTER_API_KEY}`,
        "Content-Type": "application/json",
        "HTTP-Referer": "https://temple-escape.local",
        "X-Title": "Temple Escape AI Character",
      },
      body: JSON.stringify({
        model: env.OPENROUTER_MODEL?.trim() || "deepseek/deepseek-v4-flash",
        temperature: 1.0,
        messages: [
          { role: "system", content: 'Invent ONE brand-new playable character for "Temple Escape: Lost Relic", a temple endless runner. Different from a young man with red bandana, a girl with black braid/green jumpsuit, and an older hunter with safari hat. Reply ONLY valid JSON: {"name":"...","description":"one short sentence","outfit":"detailed consistent visual description: gender/age, hair, clothing colours, accessories, shoes - used verbatim in every sprite prompt"}' },
          { role: "user", content: prompt ? `Create this character exactly as described: "${prompt}"${name ? ` Name them "${name}".` : ""} Keep every visual detail from the description in the outfit field.` : "Generate the new unlockable character now. Make the outfit visually distinctive with strong colours." },
        ],
      }),
      signal: controller.signal,
    });
    if (!res.ok) throw new Error(`OpenRouter status ${res.status}`);
    const data = (await res.json()) as { choices?: Array<{ message?: { content?: unknown } }> };
    const content = data.choices?.[0]?.message?.content;
    if (typeof content !== "string" || !content.trim()) throw new Error("empty");
    const concept = validateAiCharacter(extractJson(content));
    return name ? { ...concept, name } : concept;
  } catch (err) {
    console.error("AI character concept failed, using pool", err);
    return fallback();
  } finally {
    clearTimeout(timer);
  }
}

export function aiSpritePrompt(concept: AiCharacterConcept, action: AiSpriteAction): string {
  const who = `the same character in every image: ${concept.outfit}`;
  const base = `exactly ONE single character only, no duplicates, no turnaround, no character sheet, no multiple poses, no other people, vibrant cartoon mobile game sprite, ${who}, centered, full body visible head to feet, plain pure white background, no text, no letters, no watermark, no shadow`;
  switch (action) {
    case "portrait":
      return `Full-body character portrait facing the camera, standing hero pose, ancient temple adventure theme, ${base}, plain dark jungle background instead of white`.slice(0, 600);
    case "run-a":
      return `Viewed directly from behind, back of head and back visible, face not visible, running away from camera, left leg forward right leg back, arms swinging, ${base}`.slice(0, 600);
    case "run-b":
      return `Viewed directly from behind, back of head and back visible, face not visible, running away from camera, right leg forward left leg back, opposite stride, arms swinging, ${base}`.slice(0, 600);
    case "jump":
      return `Viewed directly from behind, back of head and back visible, face not visible, jumping in the air knees tucked, arms raised, ${base}`.slice(0, 600);
    case "slide":
      return `Viewed directly from behind, back of head and back visible, face not visible, sliding low on the ground legs stretched forward, leaning back, ${base}`.slice(0, 600);
  }
}

export async function generateAiSprite(
  env: Env,
  concept: AiCharacterConcept,
  action: AiSpriteAction,
): Promise<GeneratedImage | null> {
  if (!env.AI?.run) return null;
  const model = env.WORKERS_AI_IMAGE_MODEL?.trim() || "@cf/black-forest-labs/flux-1-schnell";
  try {
    const result = await Promise.race([
      env.AI.run(model, { prompt: aiSpritePrompt(concept, action), steps: 4 }),
      new Promise<never>((_, reject) => {
        const t = setTimeout(() => reject(new Error("image generation timeout")), 40_000);
        (t as { unref?: () => void }).unref?.();
      }),
    ]);
    return await extractImage(result);
  } catch (err) {
    console.error("Workers AI sprite failed", action, err);
    return null;
  }
}
