import { defineConfig } from "drizzle-kit";

// Local CLI only (migrate/push/studio). Reads from your shell environment.
// On Windows PowerShell, load values from the project-root .env first, e.g.:
//   Get-Content ..\.env | ForEach-Object { if ($_ -match '^\s*([^#=]+)=(.*)$') { [Environment]::SetEnvironmentVariable($matches[1].Trim(), $matches[2].Trim()) } }
const url =
  process.env.DATABASE_URL ??
  process.env.POSTGRES_URL ??
  process.env.POSTGRESQL_URL;

if (!url) {
  throw new Error(
    "Set DATABASE_URL (or POSTGRES_URL) in your shell before running drizzle-kit.",
  );
}

export default defineConfig({
  schema: "./src/db/schema.ts",
  out: "./drizzle",
  dialect: "postgresql",
  dbCredentials: { url },
});
