import type { Env } from "../types";

/**
 * Neon Object Storage (S3-compatible) for generated images.
 *
 * Path-style addressing: {endpoint}/{bucket}/{key}, SigV4 signed with
 * WebCrypto so it runs on Cloudflare Workers without the AWS SDK.
 * Config comes from `neon env pull` / Neon Console > Connect > Storage:
 * AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY, AWS_ENDPOINT_URL_S3,
 * AWS_REGION. Bucket defaults to "my-bucket"
 * (override with NEON_STORAGE_BUCKET).
 *
 * Every function degrades gracefully: when storage is not configured or
 * an upload fails, callers fall back to base64 in Postgres, so image
 * generation never breaks because of storage.
 */

export interface ObjectStorageConfig {
  accessKeyId: string;
  secretAccessKey: string;
  endpoint: string;
  region: string;
  bucket: string;
}

export function objectStorageConfig(env: Env): ObjectStorageConfig | null {
  const accessKeyId =
    env.AWS_ACCESS_KEY_ID ?? env.NEON_STORAGE_ACCESS_KEY_ID;
  const secretAccessKey =
    env.AWS_SECRET_ACCESS_KEY ?? env.NEON_STORAGE_SECRET_ACCESS_KEY;
  const endpoint = env.AWS_ENDPOINT_URL_S3 ?? env.NEON_STORAGE_ENDPOINT;
  const region = env.AWS_REGION ?? env.NEON_STORAGE_REGION;
  if (!accessKeyId || !secretAccessKey || !endpoint || !region) return null;
  return {
    accessKeyId,
    secretAccessKey,
    endpoint: endpoint.replace(/\/+$/, ""),
    region,
    bucket: env.NEON_STORAGE_BUCKET?.trim() || "my-bucket",
  };
}

export function isObjectStorageConfigured(env: Env): boolean {
  return objectStorageConfig(env) !== null;
}

function extensionForMime(mime: string): string {
  if (mime.includes("png")) return "png";
  if (mime.includes("webp")) return "webp";
  return "jpg";
}

/** dynamic/{kind}/{batch}/{slug}.jpg — slug/batch sanitised for S3 keys. */
export function buildObjectKey(
  kind: string,
  batchId: string,
  slug: string,
  mime: string,
): string {
  const clean = (s: string) =>
    s.replace(/[^a-zA-Z0-9._-]+/g, "-").replace(/^-+|-+$/g, "") || "item";
  return `dynamic/${clean(kind)}/${clean(batchId)}/${clean(slug)}.${extensionForMime(mime)}`;
}

export function base64ToBytes(base64: string): Uint8Array {
  const binary = atob(base64);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  return bytes;
}

const encoder = new TextEncoder();

async function sha256Hex(data: Uint8Array | string): Promise<string> {
  const buf = typeof data === "string" ? encoder.encode(data) : data;
  const digest = await crypto.subtle.digest("SHA-256", buf as BufferSource);
  return [...new Uint8Array(digest)]
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

async function hmac(key: Uint8Array, data: string): Promise<Uint8Array> {
  const cryptoKey = await crypto.subtle.importKey(
    "raw",
    key as BufferSource,
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const sig = await crypto.subtle.sign("HMAC", cryptoKey, encoder.encode(data));
  return new Uint8Array(sig);
}

function amzDates(now: Date): { amzDate: string; dateStamp: string } {
  const iso = now.toISOString().replace(/[-:]/g, "").replace(/\.\d{3}/, "");
  return { amzDate: iso, dateStamp: iso.slice(0, 8) };
}

export interface SignOptions {
  method: string;
  url: string;
  payload: Uint8Array;
  region: string;
  accessKeyId: string;
  secretAccessKey: string;
  now?: Date;
  contentType?: string;
}

/** SigV4-sign an S3 request; returns headers to send (incl. Authorization). */
export async function signS3Request(
  opts: SignOptions,
): Promise<Record<string, string>> {
  const url = new URL(opts.url);
  const { amzDate, dateStamp } = amzDates(opts.now ?? new Date());
  const payloadHash = await sha256Hex(opts.payload);
  const canonicalUri = url.pathname
    .split("/")
    .map((seg) => encodeURIComponent(decodeURIComponent(seg)))
    .join("/");
  const headers: Record<string, string> = {
    host: url.host,
    "x-amz-content-sha256": payloadHash,
    "x-amz-date": amzDate,
  };
  if (opts.contentType) headers["content-type"] = opts.contentType;
  const signedHeaderNames = Object.keys(headers).sort();
  const canonicalHeaders = signedHeaderNames
    .map((n) => `${n}:${headers[n].trim()}\n`)
    .join("");
  const signedHeaders = signedHeaderNames.join(";");
  const canonicalRequest = [
    opts.method.toUpperCase(),
    canonicalUri,
    url.searchParams.toString(),
    canonicalHeaders,
    signedHeaders,
    payloadHash,
  ].join("\n");
  const scope = `${dateStamp}/${opts.region}/s3/aws4_request`;
  const stringToSign = [
    "AWS4-HMAC-SHA256",
    amzDate,
    scope,
    await sha256Hex(canonicalRequest),
  ].join("\n");
  let key = await hmac(encoder.encode(`AWS4${opts.secretAccessKey}`), dateStamp);
  key = await hmac(key, opts.region);
  key = await hmac(key, "s3");
  key = await hmac(key, "aws4_request");
  const signatureBytes = await hmac(key, stringToSign);
  const signature = [...signatureBytes]
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
  return {
    ...headers,
    Authorization:
      `AWS4-HMAC-SHA256 Credential=${opts.accessKeyId}/${scope}, ` +
      `SignedHeaders=${signedHeaders}, Signature=${signature}`,
  };
}

type FetchFn = typeof fetch;

function objectUrl(config: ObjectStorageConfig, key: string): string {
  const encodedKey = key.split("/").map(encodeURIComponent).join("/");
  return `${config.endpoint}/${config.bucket}/${encodedKey}`;
}

/** Upload bytes; returns true on success, false on any failure. */
export async function putObject(
  env: Env,
  key: string,
  bytes: Uint8Array,
  mime: string,
  fetchFn: FetchFn = fetch,
  now?: Date,
): Promise<boolean> {
  const config = objectStorageConfig(env);
  if (!config) return false;
  try {
    const url = objectUrl(config, key);
    const headers = await signS3Request({
      method: "PUT",
      url,
      payload: bytes,
      region: config.region,
      accessKeyId: config.accessKeyId,
      secretAccessKey: config.secretAccessKey,
      contentType: mime,
      now,
    });
    const res = await fetchFn(url, {
      method: "PUT",
      headers,
      body: bytes as BodyInit,
    });
    if (!res.ok) {
      console.error(`object storage PUT failed (${res.status}) for ${key}`);
      return false;
    }
    return true;
  } catch (err) {
    console.error("object storage PUT error", err);
    return false;
  }
}

/** Download bytes; returns null when unconfigured/missing/failed. */
export async function getObject(
  env: Env,
  key: string,
  fetchFn: FetchFn = fetch,
  now?: Date,
): Promise<{ bytes: Uint8Array; mime: string | null } | null> {
  const config = objectStorageConfig(env);
  if (!config) return null;
  try {
    const url = objectUrl(config, key);
    const headers = await signS3Request({
      method: "GET",
      url,
      payload: new Uint8Array(0),
      region: config.region,
      accessKeyId: config.accessKeyId,
      secretAccessKey: config.secretAccessKey,
      now,
    });
    const res = await fetchFn(url, { method: "GET", headers });
    if (!res.ok) {
      console.error(`object storage GET failed (${res.status}) for ${key}`);
      return null;
    }
    return {
      bytes: new Uint8Array(await res.arrayBuffer()),
      mime: res.headers.get("content-type"),
    };
  } catch (err) {
    console.error("object storage GET error", err);
    return null;
  }
}

export interface StoredImageFields {
  imageBase64: string | null;
  imageMime: string | null;
  imageObjectKey: string | null;
}

/**
 * Persist a generated image: upload to Neon Object Storage when
 * configured (DB keeps only the object key), else keep base64 in DB.
 */
export async function storeGeneratedImage(
  env: Env,
  kind: string,
  batchId: string,
  slug: string,
  image: { base64: string; mime: string } | null,
  fetchFn: FetchFn = fetch,
): Promise<StoredImageFields> {
  if (!image) {
    return { imageBase64: null, imageMime: null, imageObjectKey: null };
  }
  if (isObjectStorageConfigured(env)) {
    const key = buildObjectKey(kind, batchId, slug, image.mime);
    const uploaded = await putObject(
      env,
      key,
      base64ToBytes(image.base64),
      image.mime,
      fetchFn,
    );
    if (uploaded) {
      return { imageBase64: null, imageMime: image.mime, imageObjectKey: key };
    }
  }
  return {
    imageBase64: image.base64,
    imageMime: image.mime,
    imageObjectKey: null,
  };
}
