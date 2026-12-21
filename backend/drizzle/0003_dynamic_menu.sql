ALTER TYPE "public"."dynamic_content_kind" ADD VALUE 'menu';--> statement-breakpoint
ALTER TABLE "dynamic_content_items" ADD COLUMN "badge" text DEFAULT '' NOT NULL;--> statement-breakpoint
ALTER TABLE "dynamic_content_items" ADD COLUMN "theme_color" text DEFAULT '' NOT NULL;--> statement-breakpoint
ALTER TABLE "dynamic_content_items" ADD COLUMN "action" text DEFAULT '' NOT NULL;