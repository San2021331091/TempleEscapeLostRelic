import assert from "node:assert/strict";
import test from "node:test";
import {
  buildObjectKey,
  getObject,
  isObjectStorageConfigured,
  objectStorageConfig,
  putObject,
  signS3Request,
  storeGeneratedImage,
} from "../src/services/objectStorage.ts";
import type { Env } from "../src/types.ts";

const configuredEnv: Env = {
  AWS_ACCESS_KEY_ID: "test-access-key",
  AWS_SECRET_ACCESS_KEY: "test-secret-key",
  AWS_ENDPOINT_URL_S3:
    "https://ep-test.storage.c-1.us-east-2.aws.neon.tech",
  AWS_REGION: "us-east-2",
};

test("config: unconfigured without AWS vars, bucket defaults my-bucket", () => {
  assert.equal(isObjectStorageConfigured({}), false);
  assert.equal(objectStorageConfig({}), null);
  const config = objectStorageConfig(configuredEnv);
  assert.equal(config?.bucket, "my-bucket");
  assert.equal(
    objectStorageConfig({ ...configuredEnv, NEON_STORAGE_BUCKET: "other" })
      ?.bucket,
    "other",
  );
  // NEON_STORAGE_* aliases work too.
  assert.equal(
    isObjectStorageConfigured({
      NEON_STORAGE_ACCESS_KEY_ID: "a",
      NEON_STORAGE_SECRET_ACCESS_KEY: "b",
      NEON_STORAGE_ENDPOINT: "https://example.storage.neon.tech/",
      NEON_STORAGE_REGION: "us-east-2",
    }),
    true,
  );
});

test("buildObjectKey: dynamic/{kind}/{batch}/{slug}.ext, sanitised", () => {
  assert.equal(
    buildObjectKey("shop", "shop-123", "golden idol!", "image/jpeg"),
    "dynamic/shop/shop-123/golden-idol.jpg",
  );
  assert.equal(
    buildObjectKey("character", "ai-char-abc", "ai-run-a", "image/png"),
    "dynamic/character/ai-char-abc/ai-run-a.png",
  );
});

test("signS3Request: deterministic SigV4 with fixed date/keys", async () => {
  const headers = await signS3Request({
    method: "PUT",
    url: "https://ep-test.storage.c-1.us-east-2.aws.neon.tech/my-bucket/dynamic/shop/b1/item.jpg",
    payload: new TextEncoder().encode("hello"),
    region: "us-east-2",
    accessKeyId: "test-access-key",
    secretAccessKey: "test-secret-key",
    contentType: "image/jpeg",
    now: new Date("2026-12-21T12:00:00Z"),
  });
  assert.equal(headers["x-amz-date"], "20261221T120000Z");
  assert.match(
    headers.Authorization,
    /^AWS4-HMAC-SHA256 Credential=test-access-key\/20261221\/us-east-2\/s3\/aws4_request, SignedHeaders=content-type;host;x-amz-content-sha256;x-amz-date, Signature=[0-9a-f]{64}$/,
  );
  // Same inputs -> same signature.
  const again = await signS3Request({
    method: "PUT",
    url: "https://ep-test.storage.c-1.us-east-2.aws.neon.tech/my-bucket/dynamic/shop/b1/item.jpg",
    payload: new TextEncoder().encode("hello"),
    region: "us-east-2",
    accessKeyId: "test-access-key",
    secretAccessKey: "test-secret-key",
    contentType: "image/jpeg",
    now: new Date("2026-12-21T12:00:00Z"),
  });
  assert.equal(again.Authorization, headers.Authorization);
});

test("storeGeneratedImage: base64 fallback when unconfigured", async () => {
  const stored = await storeGeneratedImage({}, "shop", "b1", "item", {
    base64: "aGVsbG8=",
    mime: "image/jpeg",
  });
  assert.deepEqual(stored, {
    imageBase64: "aGVsbG8=",
    imageMime: "image/jpeg",
    imageObjectKey: null,
  });
  assert.deepEqual(
    await storeGeneratedImage(configuredEnv, "shop", "b1", "item", null),
    { imageBase64: null, imageMime: null, imageObjectKey: null },
  );
});

test("storeGeneratedImage: uploads to my-bucket, DB keeps only key", async () => {
  const calls: { url: string; method?: string }[] = [];
  const fetchFn = (async (url: string, init?: RequestInit) => {
    calls.push({ url: String(url), method: init?.method });
    return new Response(null, { status: 200 });
  }) as typeof fetch;
  const stored = await storeGeneratedImage(
    configuredEnv,
    "menu",
    "menu-99",
    "play",
    { base64: "aGVsbG8=", mime: "image/jpeg" },
    fetchFn,
  );
  assert.deepEqual(stored, {
    imageBase64: null,
    imageMime: "image/jpeg",
    imageObjectKey: "dynamic/menu/menu-99/play.jpg",
  });
  assert.equal(calls.length, 1);
  assert.equal(calls[0].method, "PUT");
  assert.match(calls[0].url, /\/my-bucket\/dynamic\/menu\/menu-99\/play\.jpg$/);
});

test("storeGeneratedImage: upload failure falls back to base64", async () => {
  const fetchFn = (async () =>
    new Response("nope", { status: 403 })) as typeof fetch;
  const stored = await storeGeneratedImage(
    configuredEnv,
    "shop",
    "b1",
    "item",
    { base64: "aGVsbG8=", mime: "image/jpeg" },
    fetchFn,
  );
  assert.equal(stored.imageBase64, "aGVsbG8=");
  assert.equal(stored.imageObjectKey, null);
});

test("put/getObject: signed round-trip via mock fetch, null when missing", async () => {
  const fetchFn = (async (url: string, init?: RequestInit) => {
    const headers = init?.headers as Record<string, string>;
    assert.match(headers.Authorization, /^AWS4-HMAC-SHA256 /);
    if (init?.method === "PUT") return new Response(null, { status: 200 });
    if (String(url).endsWith("missing.jpg")) {
      return new Response("not found", { status: 404 });
    }
    return new Response(new TextEncoder().encode("img-bytes"), {
      status: 200,
      headers: { "content-type": "image/jpeg" },
    });
  }) as typeof fetch;
  assert.equal(
    await putObject(
      configuredEnv,
      "dynamic/shop/b1/item.jpg",
      new TextEncoder().encode("img-bytes"),
      "image/jpeg",
      fetchFn,
    ),
    true,
  );
  const got = await getObject(
    configuredEnv,
    "dynamic/shop/b1/item.jpg",
    fetchFn,
  );
  assert.equal(new TextDecoder().decode(got?.bytes), "img-bytes");
  assert.equal(got?.mime, "image/jpeg");
  assert.equal(
    await getObject(configuredEnv, "dynamic/shop/b1/missing.jpg", fetchFn),
    null,
  );
  // Unconfigured: no network, graceful false/null.
  assert.equal(
    await putObject({}, "k", new Uint8Array(0), "image/jpeg", fetchFn),
    false,
  );
  assert.equal(await getObject({}, "k", fetchFn), null);
});
