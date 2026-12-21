import assert from "node:assert/strict";
import test from "node:test";
import { parseOpenRouterResponse } from "../src/services/openrouter.ts";

test("parses OpenRouter chat response and usage", () => {
  const result = parseOpenRouterResponse(
    {
      model: "deepseek/deepseek-v4-flash",
      choices: [{ message: { content: "  Dodge the guardian!  " } }],
      usage: { prompt_tokens: 10, completion_tokens: 5, total_tokens: 15 },
    },
    "fallback",
    123,
  );
  assert.equal(result.reply, "Dodge the guardian!");
  assert.equal(result.model, "deepseek/deepseek-v4-flash");
  assert.deepEqual(result.usage, {
    promptTokens: 10,
    completionTokens: 5,
    totalTokens: 15,
  });
  assert.equal(result.latencyMs, 123);
});

test("rejects empty OpenRouter response", () => {
  assert.throws(
    () => parseOpenRouterResponse({ choices: [] }, "m", 1),
    /empty response/,
  );
});

import { validatePlayerBody, validatePlayerPatch, validateProgressBody, validateRunBody } from "../src/services/game.ts";
import { SYSTEM_PROMPT } from "../src/services/openrouter.ts";

test("system prompt asks for structured markdown", () => {
  assert.match(SYSTEM_PROMPT, /Markdown/);
  assert.match(SYSTEM_PROMPT, /Stumbling never kills/);
});

test("validates player and patch bodies", () => {
  assert.equal(validatePlayerBody({ deviceId: "dev-1" }).ok, true);
  assert.equal(validatePlayerBody({}).ok, false);
  assert.equal(validatePlayerPatch({ coins: -1 }).ok, false);
  assert.equal(validatePlayerPatch({ displayName: "Vibe" }).ok, true);
});

test("validates run submissions and bounds", () => {
  const ok = validateRunBody({ deviceId: "dev-1", score: 1200, distanceM: 640, coins: 30 });
  assert.equal(ok.ok, true);
  assert.equal(validateRunBody({ score: 1, distanceM: 1 }).ok, false);
  assert.equal(validateRunBody({ deviceId: "d", score: -5, distanceM: 1 }).ok, false);
  assert.equal(validateRunBody({ playerId: "nope", score: 1, distanceM: 1 }).ok, false);
});

test("validates progress payloads", () => {
  assert.equal(validateProgressBody({ unlockedCharacters: ["boy", "girl"], dailyStreak: 3 }).ok, true);
  assert.equal(validateProgressBody({ settings: [] }).ok, false);
  assert.equal(validateProgressBody({ lastDailyRewardAt: "not-a-date" }).ok, false);
});
