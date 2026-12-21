import {
  boolean,
  index,
  integer,
  jsonb,
  pgEnum,
  pgTable,
  text,
  timestamp,
  uuid,
} from "drizzle-orm/pg-core";

export const messageRole = pgEnum("message_role", [
  "user",
  "assistant",
  "system",
]);
export const aiResultStatus = pgEnum("ai_result_status", ["success", "error"]);

export const players = pgTable(
  "players",
  {
    id: uuid("id").defaultRandom().primaryKey(),
    deviceId: text("device_id").notNull().unique(),
    displayName: text("display_name").notNull().default("Explorer"),
    coins: integer("coins").notNull().default(0),
    gems: integer("gems").notNull().default(0),
    highScore: integer("high_score").notNull().default(0),
    totalDistanceM: integer("total_distance_m").notNull().default(0),
    totalRuns: integer("total_runs").notNull().default(0),
    selectedCharacter: text("selected_character").notNull().default("boy"),
    createdAt: timestamp("created_at", { withTimezone: true }).notNull().defaultNow(),
    updatedAt: timestamp("updated_at", { withTimezone: true }).notNull().defaultNow(),
  },
  (t) => [index("players_high_score_idx").on(t.highScore)],
);

export const gameRuns = pgTable(
  "game_runs",
  {
    id: uuid("id").defaultRandom().primaryKey(),
    playerId: uuid("player_id").notNull().references(() => players.id, { onDelete: "cascade" }),
    score: integer("score").notNull().default(0),
    distanceM: integer("distance_m").notNull().default(0),
    coins: integer("coins").notNull().default(0),
    gems: integer("gems").notNull().default(0),
    character: text("character").notNull().default("boy"),
    environmentReached: text("environment_reached").notNull().default("Jungle Temple"),
    deathReason: text("death_reason").notNull().default("guardian_attack"),
    multiplierMax: integer("multiplier_max").notNull().default(1),
    durationSec: integer("duration_sec").notNull().default(0),
    createdAt: timestamp("created_at", { withTimezone: true }).notNull().defaultNow(),
  },
  (t) => [
    index("game_runs_player_id_idx").on(t.playerId),
    index("game_runs_score_idx").on(t.score),
    index("game_runs_created_at_idx").on(t.createdAt),
  ],
);

export const playerProgress = pgTable("player_progress", {
  playerId: uuid("player_id").primaryKey().references(() => players.id, { onDelete: "cascade" }),
  unlockedCharacters: jsonb("unlocked_characters").notNull().default(["boy"]),
  completedMissions: jsonb("completed_missions").notNull().default([]),
  achievements: jsonb("achievements").notNull().default([]),
  powerupLevels: jsonb("powerup_levels").notNull().default({}),
  dailyStreak: integer("daily_streak").notNull().default(0),
  lastDailyRewardAt: timestamp("last_daily_reward_at", { withTimezone: true }),
  settings: jsonb("settings").notNull().default({}),
  updatedAt: timestamp("updated_at", { withTimezone: true }).notNull().defaultNow(),
});

export const conversations = pgTable(
  "conversations",
  {
    id: uuid("id").defaultRandom().primaryKey(),
    playerId: uuid("player_id").references(() => players.id, { onDelete: "set null" }),
    title: text("title").notNull().default("New conversation"),
    createdAt: timestamp("created_at", { withTimezone: true })
      .notNull()
      .defaultNow(),
    updatedAt: timestamp("updated_at", { withTimezone: true })
      .notNull()
      .defaultNow(),
  },
  (t) => [index("conversations_created_at_idx").on(t.createdAt)],
);

export const messages = pgTable(
  "messages",
  {
    id: uuid("id").defaultRandom().primaryKey(),
    conversationId: uuid("conversation_id")
      .notNull()
      .references(() => conversations.id, { onDelete: "cascade" }),
    role: messageRole("role").notNull(),
    content: text("content").notNull(),
    createdAt: timestamp("created_at", { withTimezone: true })
      .notNull()
      .defaultNow(),
  },
  (t) => [
    index("messages_conversation_id_idx").on(t.conversationId),
    index("messages_created_at_idx").on(t.createdAt),
  ],
);

export const aiResults = pgTable(
  "ai_results",
  {
    id: uuid("id").defaultRandom().primaryKey(),
    conversationId: uuid("conversation_id")
      .notNull()
      .references(() => conversations.id, { onDelete: "cascade" }),
    messageId: uuid("message_id").references(() => messages.id, {
      onDelete: "set null",
    }),
    prompt: text("prompt").notNull(),
    response: text("response"),
    model: text("model").notNull(),
    promptTokens: integer("prompt_tokens"),
    completionTokens: integer("completion_tokens"),
    totalTokens: integer("total_tokens"),
    latencyMs: integer("latency_ms"),
    status: aiResultStatus("status").notNull(),
    error: text("error"),
    createdAt: timestamp("created_at", { withTimezone: true })
      .notNull()
      .defaultNow(),
  },
  (t) => [
    index("ai_results_conversation_id_idx").on(t.conversationId),
    index("ai_results_created_at_idx").on(t.createdAt),
  ],
);

export const dynamicContentKind = pgEnum("dynamic_content_kind", [
  "shop",
  "mission",
  "achievement",
  "menu",
  "character",
]);

export const dynamicContentItems = pgTable(
  "dynamic_content_items",
  {
    id: uuid("id").defaultRandom().primaryKey(),
    kind: dynamicContentKind("kind").notNull(),
    slug: text("slug").notNull(),
    title: text("title").notNull(),
    description: text("description").notNull().default(""),
    iconPrompt: text("icon_prompt").notNull().default(""),
    imageBase64: text("image_base64"),
    imageMime: text("image_mime"),
    // Neon Object Storage key (bucket "my-bucket") when the image lives
    // in object storage; image_base64 is then null. Base64 remains the
    // fallback when storage is unconfigured or an upload fails.
    imageObjectKey: text("image_object_key"),
    priceCoins: integer("price_coins").notNull().default(0),
    priceGems: integer("price_gems").notNull().default(0),
    rewardCoins: integer("reward_coins").notNull().default(0),
    rewardGems: integer("reward_gems").notNull().default(0),
    targetValue: integer("target_value").notNull().default(0),
    targetType: text("target_type").notNull().default("distance"),
    rarity: text("rarity").notNull().default("common"),
    // Menu-button fields (kind="menu"): badge chip, accent colour, and the
    // fixed navigation action (play|shop|refresh) for Leaderboard bottom
    // buttons. Empty elsewhere.
    badge: text("badge").notNull().default(""),
    themeColor: text("theme_color").notNull().default(""),
    action: text("action").notNull().default(""),
    sortOrder: integer("sort_order").notNull().default(0),
    batchId: text("batch_id").notNull(),
    source: text("source").notNull().default("ai"),
    isActive: boolean("is_active").notNull().default(true),
    createdAt: timestamp("created_at", { withTimezone: true }).notNull().defaultNow(),
    expiresAt: timestamp("expires_at", { withTimezone: true }).notNull(),
  },
  (t) => [
    index("dynamic_content_kind_active_idx").on(t.kind, t.isActive),
    index("dynamic_content_batch_idx").on(t.batchId),
    index("dynamic_content_expires_idx").on(t.expiresAt),
  ],
);
