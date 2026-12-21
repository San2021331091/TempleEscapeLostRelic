CREATE TABLE "game_runs" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
	"player_id" uuid NOT NULL,
	"score" integer DEFAULT 0 NOT NULL,
	"distance_m" integer DEFAULT 0 NOT NULL,
	"coins" integer DEFAULT 0 NOT NULL,
	"gems" integer DEFAULT 0 NOT NULL,
	"character" text DEFAULT 'boy' NOT NULL,
	"environment_reached" text DEFAULT 'Jungle Temple' NOT NULL,
	"death_reason" text DEFAULT 'guardian_attack' NOT NULL,
	"multiplier_max" integer DEFAULT 1 NOT NULL,
	"duration_sec" integer DEFAULT 0 NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL
);
--> statement-breakpoint
CREATE TABLE "player_progress" (
	"player_id" uuid PRIMARY KEY NOT NULL,
	"unlocked_characters" jsonb DEFAULT '["boy"]'::jsonb NOT NULL,
	"completed_missions" jsonb DEFAULT '[]'::jsonb NOT NULL,
	"achievements" jsonb DEFAULT '[]'::jsonb NOT NULL,
	"powerup_levels" jsonb DEFAULT '{}'::jsonb NOT NULL,
	"daily_streak" integer DEFAULT 0 NOT NULL,
	"last_daily_reward_at" timestamp with time zone,
	"settings" jsonb DEFAULT '{}'::jsonb NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL
);
--> statement-breakpoint
CREATE TABLE "players" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
	"device_id" text NOT NULL,
	"display_name" text DEFAULT 'Explorer' NOT NULL,
	"coins" integer DEFAULT 0 NOT NULL,
	"gems" integer DEFAULT 0 NOT NULL,
	"high_score" integer DEFAULT 0 NOT NULL,
	"total_distance_m" integer DEFAULT 0 NOT NULL,
	"total_runs" integer DEFAULT 0 NOT NULL,
	"selected_character" text DEFAULT 'boy' NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "players_device_id_unique" UNIQUE("device_id")
);
--> statement-breakpoint
ALTER TABLE "conversations" ADD COLUMN "player_id" uuid;--> statement-breakpoint
ALTER TABLE "game_runs" ADD CONSTRAINT "game_runs_player_id_players_id_fk" FOREIGN KEY ("player_id") REFERENCES "public"."players"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "player_progress" ADD CONSTRAINT "player_progress_player_id_players_id_fk" FOREIGN KEY ("player_id") REFERENCES "public"."players"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
CREATE INDEX "game_runs_player_id_idx" ON "game_runs" USING btree ("player_id");--> statement-breakpoint
CREATE INDEX "game_runs_score_idx" ON "game_runs" USING btree ("score");--> statement-breakpoint
CREATE INDEX "game_runs_created_at_idx" ON "game_runs" USING btree ("created_at");--> statement-breakpoint
CREATE INDEX "players_high_score_idx" ON "players" USING btree ("high_score");--> statement-breakpoint
ALTER TABLE "conversations" ADD CONSTRAINT "conversations_player_id_players_id_fk" FOREIGN KEY ("player_id") REFERENCES "public"."players"("id") ON DELETE set null ON UPDATE no action;