export interface AiBinding {
  run: (model: string, input: Record<string, unknown>) => Promise<unknown>;
}

export interface Env {
  AI?: AiBinding;
  WORKERS_AI_IMAGE_MODEL?: string;
  DATABASE_URL?: string;
  POSTGRES_URL?: string;
  POSTGRESQL_URL?: string;
  OPENROUTER_API_KEY?: string;
  OPENROUTER_MODEL?: string;
  // Neon Object Storage (S3-compatible) for generated images.
  AWS_ACCESS_KEY_ID?: string;
  AWS_SECRET_ACCESS_KEY?: string;
  AWS_ENDPOINT_URL_S3?: string;
  AWS_REGION?: string;
  NEON_STORAGE_ACCESS_KEY_ID?: string;
  NEON_STORAGE_SECRET_ACCESS_KEY?: string;
  NEON_STORAGE_ENDPOINT?: string;
  NEON_STORAGE_REGION?: string;
  NEON_STORAGE_BUCKET?: string;
}

export function databaseUrl(env: Env): string | undefined {
  return env.DATABASE_URL ?? env.POSTGRES_URL ?? env.POSTGRESQL_URL;
}

export function openRouterModel(env: Env): string {
  return env.OPENROUTER_MODEL?.trim() || "deepseek/deepseek-v4-flash";
}

