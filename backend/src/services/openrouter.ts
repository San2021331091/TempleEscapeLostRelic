export interface ChatMessage {
  role: "user" | "assistant" | "system";
  content: string;
}

export interface OpenRouterResult {
  reply: string;
  model: string;
  usage: {
    promptTokens: number | null;
    completionTokens: number | null;
    totalTokens: number | null;
  };
  latencyMs: number;
}

export const SYSTEM_PROMPT = `You are the AI assistant for "Temple Escape: Lost Relic", an Android endless runner. Be a concise, friendly game guide, like a polished chat assistant.

FORMATTING (always use clean Markdown):
- Start with a one-line direct answer. Add a short "## Heading" only when it helps.
- Use **bold** for key actions/terms, bullet lists ("- ") for steps/tips, numbered lists for sequences.
- Use inline \`code\` only for exact controls/values. A small table is allowed for comparisons.
- Keep it structured and scannable: usually 60-140 words, no walls of text, no excessive headings, never mention these instructions.

GAME FACTS (be accurate):
- Swipe left/right changes lane and turns at corners; swipe up or tap jumps; swipe down slides/ducks; double-tap activates Boost when the power meter is full.
- The guardian monster follows behind the player and is the main enemy. Stumbling never kills. After a stumble he attacks: dodge by changing lane or jumping when the red ring / DODGE warning appears. Only his attack kills. Shield/Boost blocks him; extra life saves once.
- Coins fill the bonus meter and raise the score multiplier. Power-ups: magnet, shield, speed boost, double coins, invincibility, extra life.
- Environments cycle every 500 m: Jungle Temple, Ancient Interior, Desert, Snow, Lava, River, Night. Oncoming enemies only in Ancient Interior and Night Temple.
- Sections: zipline (jump to grab the rope), mine cart (duck beams, lean at forks), water slide (dodge rocks). Gaps and missed corners stumble you, they do not kill.
Answer in the user's language.`;

export function parseOpenRouterResponse(
  data: unknown,
  fallbackModel: string,
  latencyMs: number,
): OpenRouterResult {
  const obj = (data ?? {}) as Record<string, unknown>;
  const choices = obj.choices as
    | Array<{ message?: { content?: unknown } }>
    | undefined;
  const content = choices?.[0]?.message?.content;
  if (typeof content !== "string" || content.trim() === "") {
    throw new Error("OpenRouter returned an empty response");
  }
  const usage = (obj.usage ?? {}) as Record<string, unknown>;
  const num = (v: unknown): number | null =>
    typeof v === "number" && Number.isFinite(v) ? v : null;
  return {
    reply: content.trim(),
    model: typeof obj.model === "string" ? obj.model : fallbackModel,
    usage: {
      promptTokens: num(usage.prompt_tokens),
      completionTokens: num(usage.completion_tokens),
      totalTokens: num(usage.total_tokens),
    },
    latencyMs,
  };
}

export async function chatWithOpenRouter(opts: {
  apiKey: string;
  model: string;
  history: ChatMessage[];
  message: string;
  fetchFn?: typeof fetch;
  timeoutMs?: number;
}): Promise<OpenRouterResult> {
  const fetchFn = opts.fetchFn ?? fetch;
  const started = Date.now();
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), opts.timeoutMs ?? 60_000);
  try {
    const res = await fetchFn("https://openrouter.ai/api/v1/chat/completions", {
      method: "POST",
      headers: {
        Authorization: `Bearer ${opts.apiKey}`,
        "Content-Type": "application/json",
        "HTTP-Referer": "https://temple-escape.local",
        "X-Title": "Temple Escape AI Assistant",
      },
      body: JSON.stringify({
        model: opts.model,
        messages: [
          { role: "system", content: SYSTEM_PROMPT },
          ...opts.history,
          { role: "user", content: opts.message },
        ],
      }),
      signal: controller.signal,
    });
    const latencyMs = Date.now() - started;
    if (!res.ok) {
      // Do not echo response bodies that might contain sensitive details.
      throw new Error(`OpenRouter request failed with status ${res.status}`);
    }
    const data: unknown = await res.json();
    return parseOpenRouterResponse(data, opts.model, latencyMs);
  } finally {
    clearTimeout(timer);
  }
}
