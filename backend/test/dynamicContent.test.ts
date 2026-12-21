import assert from "node:assert/strict";
import test from "node:test";
import {
  extractImage,
  extractJson,
  generateItemImage,
  imagePromptFor,
  seedItems,
  validateGeneratedItems,
} from "../src/services/dynamicContent.ts";

test("extractJson tolerates code fences and prose", () => {
  assert.deepEqual(extractJson('```json\n{"items":[1]}\n```'), { items: [1] });
  assert.deepEqual(extractJson('Here you go: {"items":[2]} enjoy'), {
    items: [2],
  });
  assert.throws(() => extractJson("no json here"));
});

test("validateGeneratedItems clamps prices, rewards and targets", () => {
  const items = validateGeneratedItems(
    {
      items: [
        { title: "Cheap Charm", description: "x", priceCoins: -50, priceGems: 999, rarity: "mythic", iconPrompt: "charm" },
        { title: "Pricey Relic", description: "y", priceCoins: 999999, rarity: "legendary" },
        { title: "Plain Boots", description: "z", priceCoins: 300 },
      ],
    },
    "shop",
  );
  assert.equal(items.length, 3);
  assert.equal(items[0].priceCoins, 0);
  assert.equal(items[0].priceGems, 50);
  assert.equal(items[0].rarity, "common");
  assert.equal(items[1].priceCoins, 5000);
  assert.equal(items[1].slug, "pricey-relic");

  const missions = validateGeneratedItems(
    [
      { title: "Far", targetType: "distance", targetValue: 999999, rewardCoins: 5 },
      { title: "Rich", targetType: "bogus", targetValue: 10, rewardCoins: 99999 },
      { title: "Gems", targetType: "gems", targetValue: 20, rewardGems: 99 },
    ],
    "mission",
  );
  assert.equal(missions[0].targetValue, 5000);
  assert.equal(missions[0].rewardCoins, 10);
  assert.equal(missions[1].targetType, "distance");
  assert.equal(missions[1].rewardCoins, 1000);
  assert.equal(missions[2].rewardGems, 25);
});

test("validateGeneratedItems rejects too few usable items", () => {
  assert.throws(() => validateGeneratedItems({ items: [{ title: "One" }] }, "shop"));
  assert.throws(() => validateGeneratedItems(null, "mission"));
});

test("seed fallback has 6 sane items per kind", () => {
  for (const kind of ["shop", "mission", "achievement"] as const) {
    const items = seedItems(kind);
    assert.equal(items.length, 6);
    assert.ok(items.every((i) => i.title && i.slug && i.description));
  }
  assert.ok(seedItems("shop").every((i) => i.priceCoins > 0));
  assert.ok(seedItems("mission").every((i) => i.targetValue > 0 && i.rewardCoins > 0));
});

test("extractImage handles flux base64 and binary shapes", async () => {
  const b64 = "a".repeat(200);
  assert.deepEqual(await extractImage({ image: b64 }), {
    base64: b64,
    mime: "image/jpeg",
  });
  const bytes = new Uint8Array([137, 80, 78, 71]);
  const fromBytes = await extractImage(bytes);
  assert.equal(fromBytes?.mime, "image/png");
  assert.equal(atob(fromBytes!.base64).length, 4);
  const fromBuffer = await extractImage(bytes.buffer);
  assert.equal(fromBuffer?.mime, "image/png");
  assert.equal(await extractImage({ image: "short" }), null);
  assert.equal(await extractImage(null), null);
  assert.equal(await extractImage({}), null);
});

test("generateItemImage degrades gracefully without AI binding", async () => {
  const item = seedItems("shop")[0];
  assert.equal(await generateItemImage({}, item, "shop"), null);
  const failing = {
    AI: {
      run: async () => {
        throw new Error("nope");
      },
    },
  };
  assert.equal(await generateItemImage(failing, item, "shop"), null);
  const ok = {
    AI: { run: async () => ({ image: "b".repeat(300) }) },
  };
  const img = await generateItemImage(ok, item, "shop");
  assert.equal(img?.mime, "image/jpeg");
});

test("menu validation fixes actions, clamps labels, sorts", () => {
  const items = validateGeneratedItems(
    { items: [
      { action: "shop", label: "Treasure Bazaar Deluxe Edition", subtitle: "Fresh relics daily, guardian approved deals!", badge: "NEW ARRIVALS TODAY", themeColor: "purple", sortOrder: 0, iconPrompt: "market stall" },
      { action: "play", label: "RUN!", subtitle: "Escape now", badge: "", themeColor: "#00ff00", sortOrder: 1 },
      { action: "refresh", label: "Fresh Scores", subtitle: "Beat the best", badge: "TOP 10", themeColor: "not-a-color", sortOrder: 2 },
      { action: "settings", label: "Hack", subtitle: "nope" },
      { action: "play", label: "Duplicate", subtitle: "nope" },
    ]},
    "menu",
  );
  assert.deepEqual(items.map((i) => i.action), ["shop", "play", "refresh"]);
  assert.deepEqual(items.map((i) => i.sortOrder), [0, 1, 2]);
  assert.ok(items[0].title.length <= 20);
  assert.ok(items[0].badge.length <= 16);
  assert.equal(items[0].themeColor, "#6A1B9A");
  assert.equal(items[1].themeColor, "#00FF00");
  assert.equal(items[2].themeColor, "#1565C0"); // invalid -> default
  assert.throws(
    () => validateGeneratedItems({ items: [{ action: "play", label: "PLAY" }] }, "menu"),
    /exactly once/,
  );
  const seed = seedItems("menu");
  assert.deepEqual(seed.map((i) => i.action), ["play", "shop", "refresh"]);
  assert.ok(seed.every((i) => i.title && i.description && i.themeColor));
});

test("character seed matches the 3 playable characters", () => {
  const items = seedItems("character");
  assert.deepEqual(items.map((i) => i.slug), ["boy", "girl", "hunter"]);
  assert.deepEqual(
    items.map((i) => i.title),
    ["Male Explorer", "Female Explorer", "Older Treasure Hunter"],
  );
  assert.ok(items.every((i) => i.iconPrompt.length > 20));
  const prompt = imagePromptFor(items[0], "character");
  assert.match(prompt, /full-body character portrait/);
  assert.match(prompt, /red bandana/);
  assert.match(prompt, /no text/);
});

test("character portrait uses Workers AI binding, null without it", async () => {
  const item = seedItems("character")[1];
  assert.equal(await generateItemImage({}, item, "character"), null);
  let seenModel = "";
  let seenPrompt = "";
  const env = {
    AI: {
      run: async (model: string, input: Record<string, unknown>) => {
        seenModel = model;
        seenPrompt = String(input.prompt);
        return { image: "a".repeat(200) };
      },
    },
  };
  const img = await generateItemImage(env, item, "character");
  assert.equal(seenModel, "@cf/black-forest-labs/flux-1-schnell");
  assert.match(seenPrompt, /long black braid/);
  assert.equal(img?.mime, "image/jpeg");
  assert.equal(img?.base64.length, 200);
});

import {
  AI_SPRITE_ACTIONS,
  aiSpritePrompt,
  fallbackAiCharacter,
  generateAiCharacterConcept,
  generateAiSprite,
  validateAiCharacter,
} from "../src/services/dynamicContent.ts";

test("AI character concept validation + fallback pool", async () => {
  const c = validateAiCharacter({
    name: "Kira",
    description: "Maps the unmapped.",
    outfit: "teal scarf, tan vest, cargo trousers, brass compass, curly hair",
  });
  assert.equal(c.name, "Kira");
  assert.throws(() => validateAiCharacter({ name: "X", outfit: "short" }));
  assert.ok(fallbackAiCharacter(3).outfit.length > 30);
  // No OpenRouter key -> pool fallback, never throws.
  const concept = await generateAiCharacterConcept({});
  assert.ok(concept.name && concept.outfit.length > 30);
  // Mocked OpenRouter JSON reply.
  const fetchFn = async () =>
    new Response(
      JSON.stringify({
        choices: [{ message: { content: JSON.stringify({
          name: "Dario Flint", description: "Fast shoes.",
          outfit: "crimson hooded jacket, fingerless gloves, red running shoes, satchel",
        }) } }],
      }),
      { status: 200 },
    );
  const generated = await generateAiCharacterConcept(
    { OPENROUTER_API_KEY: "test" }, fetchFn as typeof fetch,
  );
  assert.equal(generated.name, "Dario Flint");
});

test("AI sprite prompts: back view + white bg, portrait front", async () => {
  const concept = fallbackAiCharacter(1);
  for (const action of AI_SPRITE_ACTIONS) {
    const prompt = aiSpritePrompt(concept, action);
    assert.match(prompt, /no text/);
    assert.ok(prompt.includes(concept.outfit.slice(0, 40)));
    if (action === "portrait") {
      assert.match(prompt, /facing the camera/);
    } else {
      assert.match(prompt, /directly from behind/);
      assert.match(prompt, /pure white background/);
      assert.match(prompt, /face not visible/);
    }
  }
  assert.match(aiSpritePrompt(concept, "run-a"), /left leg forward/);
  assert.match(aiSpritePrompt(concept, "run-b"), /right leg forward/);
  assert.match(aiSpritePrompt(concept, "jump"), /jumping/);
  assert.match(aiSpritePrompt(concept, "slide"), /sliding/);
  for (const action of ["portrait", "run-a", "run-b", "jump", "slide"] as const) {
    const prompt = aiSpritePrompt(concept, action);
    assert.match(prompt, /exactly ONE single character only/);
    assert.match(prompt, /no duplicates/);
    assert.match(prompt, /no turnaround/);
    assert.match(prompt, /no character sheet/);
    assert.match(prompt, /no multiple poses/);
    assert.match(prompt, /no other people/);
  }
  // Workers AI mock + missing binding.
  assert.equal(await generateAiSprite({}, concept, "run-a"), null);
  let seen = "";
  const env = { AI: { run: async (_m: string, input: Record<string, unknown>) => {
    seen = String(input.prompt);
    return { image: "c".repeat(200) };
  } } };
  const img = await generateAiSprite(env, concept, "slide");
  assert.equal(img?.mime, "image/jpeg");
  assert.match(seen, /sliding/);
});
