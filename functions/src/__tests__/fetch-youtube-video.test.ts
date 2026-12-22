/**
 * BUT-2609: `fetchYoutubeVideo`.
 *
 * Driven through the exported callable, so its wrappers, its secret and both
 * rate limits are the ones that ship. Only the edges are replaced: Firestore
 * by the shared in-memory fake, `fetch` by a scripted one and the log by a
 * recorder. The timeout alone goes through the handler, where it can be short.
 *
 * Run: npx ts-node src/__tests__/fetch-youtube-video.test.ts
 */

import type { CallableRequest } from "firebase-functions/v2/https";
import { FakeFirestore } from "./_fake-firestore";
import { assertEqual, runTests, UnitCase } from "./_unit-runner";

const KEY = "test-key-that-must-not-leak";
const VIDEO = "dQw4w9WgXcQ";
const TITLE = "Farmors pannkakor";
const DESCRIPTION = "3 dl mjöl\n6 dl mjölk";
const USER = "user-uid";
const GUEST = "guest-uid";
const SHARED_BUCKET = "system_rate_limits/all-users_fetchYoutubeVideoGlobal";
const USER_BUCKET = `system_rate_limits/${USER}_fetchYoutubeVideo`;

let store = new FakeFirestore();
const logged: unknown[][] = [];

/** Replaces a module's exports before the code under test is loaded. */
function patchModule(id: string, patch: Record<string, unknown>): void {
  const real = require(id) as Record<string, unknown>;
  require.cache[require.resolve(id)]!.exports = { ...real, ...patch };
}
patchModule("firebase-admin/firestore", { getFirestore: () => store.db });
const record = (...args: unknown[]): void => void logged.push(args);
patchModule("firebase-functions/logger", {
  logger: { info: record, warn: record, error: record, debug: record, log: record },
});

// eslint-disable-next-line @typescript-eslint/no-require-imports
const { fetchYoutubeVideo, handleFetchYoutubeVideo, MAX_ATTEMPTS, REQUEST_TIMEOUT_MS } = require(
  "../import/fetch-youtube-video",
) as typeof import("../import/fetch-youtube-video");
type Response_ = Awaited<ReturnType<typeof handleFetchYoutubeVideo>>;
type Request_ = Parameters<typeof handleFetchYoutubeVideo>[0];

interface Sent {
  url: URL;
  init: RequestInit;
}
let sent: Sent[] = [];

const json = (status: number, body: unknown): Response =>
  new Response(JSON.stringify(body), { status });
const found = (): Response =>
  json(200, { items: [{ id: VIDEO, snippet: { title: TITLE, description: DESCRIPTION } }] });
const youtubeError = (status: number, reason: string): Response =>
  json(status, { error: { code: status, message: `${reason} ${KEY}`, errors: [{ reason }] } });

function request(data: Record<string, unknown>, uid: string | null = USER): Request_ {
  const provider = uid === GUEST ? "anonymous" : "password";
  return {
    data,
    auth: uid === null ? undefined : { uid, token: { firebase: { sign_in_provider: provider } } },
  } as unknown as CallableRequest<Record<string, unknown>> as Request_;
}

/** Calls the shipped callable; `answers` are YouTube's, in order. */
async function call(
  data: Record<string, unknown>,
  answers: Array<() => Response>,
  uid: string | null = USER,
): Promise<{ result?: Response_; code?: string }> {
  sent = [];
  const realFetch = globalThis.fetch;
  // The callable hands over the global it reads when it is called.
  globalThis.fetch = (async (input: unknown, init?: RequestInit) => {
    sent.push({ url: new URL(String(input)), init: init ?? {} });
    const next = answers[sent.length - 1];
    if (!next) throw new Error(`unexpected request ${sent.length}`);
    return next();
  }) as typeof fetch;
  try {
    return { result: (await fetchYoutubeVideo.run(request(data, uid))) as Response_ };
  } catch (err) {
    return { code: (err as { code?: string }).code ?? String(err) };
  } finally {
    globalThis.fetch = realFetch;
  }
}

function reset(config?: Record<string, unknown>): void {
  store = new FakeFirestore();
  logged.length = 0;
  process.env.YOUTUBE_API_KEY = KEY;
  if (config) store.seed("system/config", config);
}

function todayKey(): string {
  const now = new Date();
  return `${now.getUTCFullYear()}-${now.getUTCMonth()}-${now.getUTCDate()}`;
}

/** A bucket with `count` calls already made today and `tokens` left. */
async function seedBucket(path: string, count: number, tokens: number): Promise<void> {
  const { Timestamp } = await import("firebase-admin/firestore");
  store.seed(path, {
    tokens,
    lastRefill: Timestamp.now(),
    updatedAt: Timestamp.now(),
    operationType: "x",
    dayKey: todayKey(),
    dailyCount: count,
  });
}

const count = (path: string): unknown => store.read(path)?.dailyCount;

function assertFailure(result: Response_ | undefined, status: string): void {
  assertEqual(
    JSON.stringify(result),
    JSON.stringify({ success: false, estimatedCost: 0, status }),
    "answer",
  );
}

const cases: UnitCase[] = [
  {
    name: "what is deployed outlasts both attempts and carries the key, which no other deploy asks for",
    fn: async () => {
      const { __endpoint: endpoint } = fetchYoutubeVideo as unknown as {
        __endpoint: {
          timeoutSeconds: number;
          secretEnvironmentVariables?: Array<{ key: string }>;
        };
      };
      const attemptsMs = MAX_ATTEMPTS * REQUEST_TIMEOUT_MS;
      assertEqual(
        endpoint.timeoutSeconds * 1000 > attemptsMs,
        true,
        `${endpoint.timeoutSeconds} s against ${attemptsMs} ms of requests`,
      );
      assertEqual(
        JSON.stringify(endpoint.secretEnvironmentVariables?.map((s) => s.key)),
        JSON.stringify(["YOUTUBE_API_KEY"]),
        "bound secrets",
      );
      // The CLI checks every declared param on every deploy, whatever `--only` says.
      const { declaredParams } = await import("firebase-functions/params");
      assertEqual(
        declaredParams.some((p) => p.name === "YOUTUBE_API_KEY"),
        false,
        "declared as a param",
      );
    },
  },
  {
    name: "a found video answers with its title and description",
    fn: async () => {
      reset();
      const { result } = await call({ videoId: VIDEO }, [found]);
      assertEqual(
        JSON.stringify(result),
        JSON.stringify({
          success: true,
          estimatedCost: 0,
          status: "ok",
          title: TITLE,
          description: DESCRIPTION,
        }),
        "answer",
      );
      assertEqual(sent.length, 1, "requests");
      const { url, init } = sent[0];
      assertEqual(url.origin + url.pathname, "https://www.googleapis.com/youtube/v3/videos", "address");
      assertEqual(url.searchParams.get("part"), "snippet", "part");
      assertEqual(url.searchParams.get("id"), VIDEO, "id");
      assertEqual(url.searchParams.get("fields"), "items(id,snippet(title,description))", "fields");
      assertEqual(init.redirect, "error", "a redirect is refused");
    },
  },
  {
    name: "the key travels in the header only, and no text, id or user is logged",
    fn: async () => {
      reset();
      const answers: unknown[] = [];
      for (const answer of [found, () => youtubeError(400, "keyInvalid"), () => json(200, { items: [] })]) {
        answers.push((await call({ videoId: VIDEO }, [answer])).result);
        assertEqual(new Headers(sent[0].init.headers).get("x-goog-api-key"), KEY, "header");
        assertEqual(sent[0].url.href.includes(KEY), false, "key in the address");
      }
      // Undici quotes a header value it refuses, so the thrown text can carry the key.
      answers.push(
        (await call({ videoId: VIDEO }, [() => { throw new TypeError(`"${KEY}" is invalid`); }])).result,
      );
      assertEqual(JSON.stringify(answers).includes(KEY), false, "key in an answer");
      const log = JSON.stringify(logged);
      assertEqual(logged.length > 0, true, "something was logged");
      for (const secret of [KEY, TITLE, "mjölk", VIDEO, USER]) {
        assertEqual(log.includes(secret), false, `logged: ${secret}`);
      }
    },
  },
  {
    name: "a malformed id is refused before anything is charged or sent",
    fn: async () => {
      reset();
      for (const videoId of [
        undefined, 12345678901, "", "short", `${VIDEO}x`, `${VIDEO}\n`, "dQw4w9WgXc/", "dQw4w9WgXc&",
        "https://youtu.be/dQw4w9WgXcQ",
      ]) {
        const { code } = await call({ videoId }, []);
        assertEqual(code, "invalid-argument", `videoId ${JSON.stringify(videoId)}`);
      }
      assertEqual(store.writes.length, 0, "writes");
    },
  },
  {
    name: "a signed-out caller is refused",
    fn: async () => {
      reset();
      assertEqual((await call({ videoId: VIDEO }, [], null)).code, "unauthenticated", "code");
      assertEqual(sent.length, 0, "requests");
    },
  },
  {
    name: "a removed or private video is not_found",
    fn: async () => {
      for (const body of [{ items: [] }, {}]) {
        reset();
        assertFailure((await call({ videoId: VIDEO }, [() => json(200, body)])).result, "not_found");
      }
    },
  },
  {
    name: "YouTube's own quota is quota; its other refusals are unavailable, without a retry",
    fn: async () => {
      reset();
      const status = async (answer: () => Response) =>
        (await call({ videoId: VIDEO }, [answer])).result;
      assertFailure(await status(() => youtubeError(403, "quotaExceeded")), "quota");
      for (const refusal of [
        () => youtubeError(403, "accessNotConfigured"),
        () => new Response("<html>", { status: 403 }),
        () => youtubeError(400, "keyInvalid"),
        () => youtubeError(429, "quotaExceeded"),
        () => json(200, { items: [{ id: VIDEO }] }),
        () => json(200, { items: "x" }),
        () => new Response("not json", { status: 200 }),
        () => { throw new Error("connection reset"); },
      ]) {
        assertFailure(await status(refusal), "unavailable");
        assertEqual(sent.length, 1, "requests");
      }
    },
  },
  {
    name: "a 5xx is retried once, and both requests count against the shared cap",
    fn: async () => {
      reset();
      const { result } = await call({ videoId: VIDEO }, [() => json(503, {}), found]);
      assertEqual(result?.status, "ok", "second answer used");
      assertEqual(sent.length, 2, "requests");
      assertEqual(count(SHARED_BUCKET), 2, "shared count");
      assertEqual(count(USER_BUCKET), 1, "the caller is charged once");

      reset();
      const twice = await call({ videoId: VIDEO }, [() => json(500, {}), () => json(500, {}), found]);
      assertFailure(twice.result, "unavailable");
      assertEqual(sent.length, 2, "no third request");
    },
  },
  {
    name: "the shared cap answers quota without a request, also between the two attempts",
    fn: async () => {
      reset();
      await seedBucket(SHARED_BUCKET, 4500, 300);
      assertFailure((await call({ videoId: VIDEO }, [])).result, "quota");
      assertEqual(sent.length, 0, "requests");

      reset();
      await seedBucket(SHARED_BUCKET, 4499, 300);
      assertFailure((await call({ videoId: VIDEO }, [() => json(500, {})])).result, "quota");
      assertEqual(sent.length, 1, "the retry was not sent");
      assertEqual(count(SHARED_BUCKET), 4500, "shared count");
    },
  },
  {
    name: "the caller's own limit throws, before the shared cap is touched",
    fn: async () => {
      reset();
      await seedBucket(USER_BUCKET, 30, 10);
      assertEqual((await call({ videoId: VIDEO }, [])).code, "resource-exhausted", "daily");
      reset();
      await seedBucket(USER_BUCKET, 3, 0);
      assertEqual((await call({ videoId: VIDEO }, [])).code, "resource-exhausted", "burst");
      assertEqual(store.has(SHARED_BUCKET), false, "shared bucket");
    },
  },
  {
    name: "the AI budget and the cost ledger are not touched",
    fn: async () => {
      reset();
      await call({ videoId: VIDEO }, [found]);
      assertEqual(
        [...new Set(store.writes.map((w) => w.path))].sort().join(","),
        [SHARED_BUCKET, USER_BUCKET].sort().join(","),
        "documents written",
      );
    },
  },
  {
    name: "switched off or without a key it is unavailable and sends nothing; a missing flag is on",
    fn: async () => {
      reset({ youtubeFetchEnabled: false });
      assertFailure((await call({ videoId: VIDEO }, [])).result, "unavailable");
      assertEqual(store.has(SHARED_BUCKET), false, "shared bucket");

      for (const key of [undefined, "", " \n"]) {
        reset();
        if (key === undefined) delete process.env.YOUTUBE_API_KEY;
        else process.env.YOUTUBE_API_KEY = key;
        assertFailure((await call({ videoId: VIDEO }, [])).result, "unavailable");
      }

      reset({ aiEnabled: false });
      assertEqual((await call({ videoId: VIDEO }, [found])).result?.status, "ok", "the AI switch is another");
    },
  },
  {
    name: "a stalled answer is cut off and not retried; an unreadable switch or cap is unavailable",
    fn: async () => {
      reset();
      let requests = 0;
      const allowed = { allowed: true, remainingTokens: 1 };
      const deps = {
        chargeUser: async () => undefined,
        chargeShared: async () => allowed as { allowed: boolean; remainingTokens: number; unavailable?: true },
        isEnabled: async () => true,
        apiKey: () => KEY,
        timeoutMs: 20,
        fetch: ((_url: unknown, init?: RequestInit) => {
          requests++;
          return new Promise<Response>((_resolve, reject) => {
            init!.signal!.addEventListener("abort", () => reject(new Error("aborted")));
          });
        }) as typeof fetch,
      };
      assertFailure(await handleFetchYoutubeVideo(request({ videoId: VIDEO }), deps), "unavailable");
      assertEqual(requests, 1, "requests");
      assertEqual(JSON.stringify(logged).includes('"cause":"timeout"'), true, "logged as a timeout");

      const brokenSwitch = { ...deps, isEnabled: async () => { throw new Error("down"); } };
      assertFailure(await handleFetchYoutubeVideo(request({ videoId: VIDEO }), brokenSwitch), "unavailable");
      const brokenCap = {
        ...deps,
        chargeShared: async () => ({ allowed: false, remainingTokens: 0, unavailable: true as const }),
      };
      assertFailure(await handleFetchYoutubeVideo(request({ videoId: VIDEO }), brokenCap), "unavailable");
      assertEqual(requests, 1, "nothing more was sent");
    },
  },
  {
    name: "a guest gets the import back on every failure, and keeps it on an answer",
    fn: async () => {
      const quota = () => store.read(`guest_quotas/${GUEST}`) as
        | { importIds: string[]; calls: number }
        | undefined;
      const day = () => store.read("system/guestImportLimits")?.dailyCount;
      const data = { videoId: VIDEO, guestImportId: "import-1" };

      reset();
      assertEqual((await call({ videoId: VIDEO }, [], GUEST)).code, "failed-precondition", "no import id");

      const failures: Array<[string, () => Promise<void>, Array<() => Response>]> = [
        ["not_found", async () => undefined, [() => json(200, { items: [] })]],
        ["unavailable", async () => undefined, [() => json(500, {}), () => json(500, {})]],
        ["quota", () => seedBucket(SHARED_BUCKET, 4500, 300), []],
      ];
      for (const [status, arrange, answers] of failures) {
        reset();
        await arrange();
        assertFailure((await call(data, answers, GUEST)).result, status);
        assertEqual(quota()?.importIds.length, 0, `${status}: import slots`);
        assertEqual(quota()?.calls, 0, `${status}: calls`);
        assertEqual(day(), 0, `${status}: all guests' day count`);
      }

      // Refused by the caller's own limit, which throws.
      reset();
      await seedBucket(`system_rate_limits/${GUEST}_fetchYoutubeVideo`, 30, 10);
      assertEqual((await call(data, [], GUEST)).code, "resource-exhausted", "own limit");
      assertEqual(quota()?.importIds.length, 0, "own limit: import slots");

      reset();
      await call(data, [found], GUEST);
      assertEqual(quota()?.importIds.join(","), "import-1", "ok: slot held for the AI step");
      assertEqual(quota()?.calls, 1, "ok: calls");
    },
  },
];

void runTests("BUT-2609: fetchYoutubeVideo", cases);
