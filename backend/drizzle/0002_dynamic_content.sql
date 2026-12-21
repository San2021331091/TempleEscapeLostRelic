CREATE TYPE "public"."dynamic_content_kind" AS ENUM('shop', 'mission', 'achievement');--> statement-breakpoint
CREATE TABLE "dynamic_content_items" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
	"kind" "dynamic_content_kind" NOT NULL,
	"slug" text NOT NULL,
	"title" text NOT NULL,
	"description" text DEFAULT '' NOT NULL,
	"icon_prompt" text DEFAULT '' NOT NULL,
	"image_base64" text,
	"image_mime" text,
	"price_coins" integer DEFAULT 0 NOT NULL,
	"price_gems" integer DEFAULT 0 NOT NULL,
	"reward_coins" integer DEFAULT 0 NOT NULL,
	"reward_gems" integer DEFAULT 0 NOT NULL,
	"target_value" integer DEFAULT 0 NOT NULL,
	"target_type" text DEFAULT 'distance' NOT NULL,
	"rarity" text DEFAULT 'common' NOT NULL,
	"sort_order" integer DEFAULT 0 NOT NULL,
	"batch_id" text NOT NULL,
	"source" text DEFAULT 'ai' NOT NULL,
	"is_active" boolean DEFAULT true NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"expires_at" timestamp with time zone NOT NULL
);
--> statement-breakpoint
CREATE INDEX "dynamic_content_kind_active_idx" ON "dynamic_content_items" USING btree ("kind","is_active");--> statement-breakpoint
CREATE INDEX "dynamic_content_batch_idx" ON "dynamic_content_items" USING btree ("batch_id");--> statement-breakpoint
CREATE INDEX "dynamic_content_expires_idx" ON "dynamic_content_items" USING btree ("expires_at");