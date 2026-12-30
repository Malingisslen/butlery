/**
 * BUT-780 — moderateUpload unit tests.
 *
 * Verifies the pure helpers from `storage/moderate-upload.ts`:
 *   - `detectFormat(head)` returns the right SupportedFormat for genuine
 *     JPEG/PNG/WebP/HEIC byte signatures, null for spoofed or unknown bytes.
 *   - `resolveUploaderUid(metadata, name)` extracts uid from metadata first,
 *     then from the path conventions used in storage.rules.
 *
 * The full CF (admin SDK download + delete + audit-log write) is exercised
 * against the Firestore+Storage emulators in
 * `moderate-upload.integration.test.ts` (BUT-839,
 * `npm run test:integration:moderate-upload`); here we lock down the
 * byte-level decisions so a future regression on detection logic gets
 * caught in a fast unit run.
 *
 * Run: npx ts-node src/__tests__/moderate-upload.test.ts
 */

// `moderate-upload.ts` declares an `onObjectFinalized` trigger at module
// load, which firebase-functions resolves eagerly and demands a bucket name
// from the runtime config. For unit tests of the pure helpers only, we
// stub FIREBASE_CONFIG before the require so module-load doesn't throw.
process.env.FIREBASE_CONFIG = JSON.stringify({
  projectId: "butlery-test-moderate-upload",
  storageBucket: "butlery-test-moderate-upload.appspot.com",
});

import { getApps, initializeApp } from "firebase-admin/app";
if (!getApps().length) {
  initializeApp({ projectId: "butlery-test-moderate-upload" });
}

// eslint-disable-next-line @typescript-eslint/no-require-imports
const {
  detectFormat,
  resolveUploaderUid,
  handleFinalizedObject,
  moderateUpload,
} = require("../storage/moderate-upload");
import { hashUid } from "../shared/hash-uid";
import { ERASURE_MARKER_WINDOW_MS } from "../social/hold-shares-on-block";
import { accountExists } from "../social/sync-block-mirror";
import { CASCADE_MAX_EVENT_AGE_MS } from "../shared/with-timeout";
import { CASCADE_ABANDONED_LOG } from "../shared/cascade-abandoned";
import { printedErrorLines } from "./_printed-error-lines";

interface TestCase {
  name: string;
  fn: () => void | Promise<void>;
}
const tests: TestCase[] = [];
function test(name: string, fn: () => void | Promise<void>): void {
  tests.push({ name, fn });
}

function assertEqual<T>(actual: T, expected: T, msg?: string): void {
  if (actual !== expected) {
    throw new Error(
      `${msg ?? "assertion"}: expected ${JSON.stringify(expected)}, got ${JSON.stringify(actual)}`
    );
  }
}

// ----- detectFormat -----

test("BUT-780: JPEG magic bytes detected", () => {
  const head = Buffer.from([0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10]);
  assertEqual(detectFormat(head), "jpeg");
});

test("BUT-780: PNG magic bytes detected", () => {
  const head = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
  assertEqual(detectFormat(head), "png");
});

test("BUT-780: WebP magic bytes (RIFF...WEBP) detected", () => {
  // bytes 0-3 = RIFF, 4-7 = size, 8-11 = WEBP
  const head = Buffer.from([
    0x52, 0x49, 0x46, 0x46, 0x00, 0x00, 0x00, 0x00, 0x57, 0x45, 0x42, 0x50,
  ]);
  assertEqual(detectFormat(head), "webp");
});

test("BUT-780: HEIC magic bytes (ftypheic) detected", () => {
  // bytes 0-3 = box size (any), 4-7 = "ftyp", 8-11 = "heic"
  const head = Buffer.from([
    0x00, 0x00, 0x00, 0x18, 0x66, 0x74, 0x79, 0x70, 0x68, 0x65, 0x69, 0x63,
  ]);
  assertEqual(detectFormat(head), "heic");
});

test("BUT-780: HEIF brand 'mif1' also classifies as heic", () => {
  const head = Buffer.from([
    0x00, 0x00, 0x00, 0x18, 0x66, 0x74, 0x79, 0x70, 0x6d, 0x69, 0x66, 0x31,
  ]);
  assertEqual(detectFormat(head), "heic");
});

test("BUT-780: SVG (text starting with <?xml) returns null", () => {
  // The whole point of the magic-byte gate. Even a Content-Type of
  // image/jpeg can't sneak SVG bytes past this.
  const head = Buffer.from("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<svg ");
  assertEqual(detectFormat(head), null);
});

test("BUT-780: random binary garbage returns null", () => {
  const head = Buffer.from([0x42, 0x4d, 0x36, 0x00]); // looks like BMP — not allowed
  assertEqual(detectFormat(head), null);
});

test("BUT-780: too-short head returns null", () => {
  assertEqual(detectFormat(Buffer.from([0xff])), null);
  assertEqual(detectFormat(Buffer.from([])), null);
});

test("BUT-780: AVIF (ftypavif) returns null — not on whitelist", () => {
  const head = Buffer.from([
    0x00, 0x00, 0x00, 0x18, 0x66, 0x74, 0x79, 0x70, 0x61, 0x76, 0x69, 0x66,
  ]);
  assertEqual(detectFormat(head), null);
});

// ----- resolveUploaderUid -----

test("BUT-780: metadata.uploadedBy wins over path", () => {
  const uid = resolveUploaderUid(
    { uploadedBy: "from-metadata" },
    "users/from-path/recipes/foo.jpg"
  );
  assertEqual(uid, "from-metadata");
});

test("BUT-780: users/{uid}/... path extracts uid", () => {
  const uid = resolveUploaderUid(undefined, "users/alice/avatars/me.jpg");
  assertEqual(uid, "alice");
});

test("BUT-780: feedback/{uid}/... path extracts uid", () => {
  const uid = resolveUploaderUid(undefined, "feedback/bob/screenshot-1.png");
  assertEqual(uid, "bob");
});

test("BUT-780: shared/recipes/... without metadata returns null", () => {
  const uid = resolveUploaderUid(undefined, "shared/recipes/r1/cover.jpg");
  assertEqual(uid, null);
});

test("BUT-780: empty / unknown path returns null", () => {
  assertEqual(resolveUploaderUid(undefined, undefined), null);
  assertEqual(resolveUploaderUid(undefined, ""), null);
  assertEqual(resolveUploaderUid({}, "models/some-model.bin"), null);
});

// ----- BUT-2294: uploads that land after the owner's erasure -----

const JPEG_HEAD = Buffer.from([0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10]);
const ERASED = "erasedUid123";
const LIVE = "liveUid456";

interface Harness {
  deletes: string[];
  downloads: string[];
  audits: Record<string, unknown>[];
  ownerLookups: string[];
  markerReads: string[];
  annotateCalls: string[];
  copies: string[];
  metadataSets: Record<string, unknown>[];
  copyMetadata: Record<string, unknown>[];
  decisions: Record<string, unknown>[];
  deps: Record<string, unknown>;
}

/**
 * A fake that records every verb the handler can call and THROWS on anything
 * else, so a collection the handler was not expected to touch fails loudly.
 */
function harness(opts: {
  gone?: string[];
  authError?: string;
  markers?: Record<string, Record<string, unknown>>;
  markerError?: string;
  explicit?: boolean;
  decisionError?: boolean;
}): Harness {
  const h: Harness = {
    deletes: [],
    downloads: [],
    audits: [],
    ownerLookups: [],
    markerReads: [],
    annotateCalls: [],
    copies: [],
    metadataSets: [],
    copyMetadata: [],
    decisions: [],
    deps: {},
  };
  const db = {
    collection(name: string) {
      if (name === "erasures_in_progress") {
        return {
          doc(id: string) {
            return {
              async get() {
                h.markerReads.push(id);
                if (opts.markerError) {
                  throw Object.assign(new Error("marker"), {
                    code: opts.markerError,
                  });
                }
                const data = opts.markers?.[id];
                return {
                  exists: data !== undefined,
                  get: (f: string) => data?.[f],
                };
              },
            };
          },
        };
      }
      if (name === "audit_logs") {
        return {
          async add(row: Record<string, unknown>) {
            h.audits.push(row);
          },
        };
      }
      // BUT-818: the cache has its own suite; here every scan misses it.
      if (name === "safe_search_scans") {
        return {
          doc: () => ({
            get: async () => ({ exists: false, get: () => undefined }),
            create: async () => undefined,
            set: async () => undefined,
            delete: async () => undefined,
          }),
        };
      }
      throw new Error(`unexpected collection ${name}`);
    },
  };
  const bucket = {
    file(name: string) {
      return {
        name,
        async delete() {
          h.deletes.push(name);
        },
        async download() {
          h.downloads.push(name);
          return [JPEG_HEAD];
        },
        async copy(dest: { name: string }, options?: { metadata?: Record<string, unknown> }) {
          h.copies.push(`${name}->${dest.name}`);
          h.copyMetadata.push(options?.metadata ?? {});
        },
        async setMetadata(meta: Record<string, unknown>) {
          h.metadataSets.push({ name, ...meta });
        },
      };
    },
  };
  h.deps = {
    db,
    bucket: () => bucket,
    annotate: async (uri: string) => {
      h.annotateCalls.push(uri);
      return {
        adult: opts.explicit ? "VERY_LIKELY" : "VERY_UNLIKELY",
        violence: "VERY_UNLIKELY",
        racy: "VERY_UNLIKELY",
      };
    },
    ownerExists: async (uid: string) => {
      h.ownerLookups.push(uid);
      if (opts.authError) {
        throw Object.assign(new Error("auth"), { code: opts.authError });
      }
      return !(opts.gone ?? []).includes(uid);
    },
    push: async () => undefined,
    now: () => new Date(0),
    chooseCase: async (_db: unknown, _bucket: unknown, owner: string) => `case-of-${owner}`,
    fileDecision: async (input: Record<string, unknown>) => {
      if (opts.decisionError) throw Object.assign(new Error("decision"), { code: 14 });
      h.decisions.push(input);
      return "recorded";
    },
  };
  return h;
}

function jpegAt(name: string, metadata?: Record<string, string>) {
  return { bucket: "b", name, contentType: "image/jpeg", metadata };
}

test("BUT-2294: object of an account Auth no longer has is deleted, audited, never downloaded", async () => {
  const h = harness({ gone: [ERASED] });
  const name = `users/${ERASED}/cook_snaps/s1/p.jpg`;
  await handleFinalizedObject(jpegAt(name), h.deps);
  assertEqual(JSON.stringify(h.deletes), JSON.stringify([name]), "deletes");
  assertEqual(h.downloads.length, 0, "a doomed object must not be read");
  assertEqual(h.audits.length, 1, "audit rows");
  const row = h.audits[0];
  assertEqual(row.operation, "storage_upload_after_erasure", "operation");
  assertEqual(row.granted, false, "granted");
  assertEqual(row.userIdHash, hashUid(ERASED), "userIdHash");
  assertEqual("userId" in row, false, "no raw userId field");
  assertEqual(
    JSON.stringify(row).includes(ERASED),
    false,
    "the erased uid appears nowhere in the row"
  );
  assertEqual(
    row.resourceId,
    `users/${hashUid(ERASED)}/cook_snaps/s1/p.jpg`,
    "resourceId"
  );
  const meta = row.metadata as Record<string, unknown>;
  assertEqual(meta.reason, "erased", "reason");
  assertEqual(meta.deleted, true, "deleted");
});

test("BUT-2294: live account with no marker keeps the object and moderation runs", async () => {
  const h = harness({});
  const name = `users/${LIVE}/recipes/r1.jpg`;
  await handleFinalizedObject(jpegAt(name), h.deps);
  assertEqual(h.deletes.length, 0, "deletes");
  assertEqual(h.audits.length, 0, "audit rows");
  assertEqual(JSON.stringify(h.downloads), JSON.stringify([name]), "downloads");
  assertEqual(JSON.stringify(h.ownerLookups), JSON.stringify([LIVE]), "lookups");
  assertEqual(JSON.stringify(h.markerReads), JSON.stringify([LIVE]), "marker reads");
});

test("BUT-2294: a counting erasure marker deletes even while Auth still has the account", async () => {
  const h = harness({ markers: { [LIVE]: { startedAtMs: Date.now() - 1000 } } });
  const name = `users/${LIVE}/recipes/r1.jpg`;
  await handleFinalizedObject(jpegAt(name), h.deps);
  assertEqual(JSON.stringify(h.deletes), JSON.stringify([name]), "deletes");
  assertEqual(h.downloads.length, 0, "downloads");
  assertEqual(h.audits.length, 1, "audit rows");
  assertEqual(
    (h.audits[0].metadata as Record<string, unknown>).reason,
    "erasure_underway",
    "reason"
  );
});

test("BUT-2294: a marker past its window does not delete a live account's object", async () => {
  const h = harness({
    markers: {
      [LIVE]: { startedAtMs: Date.now() - ERASURE_MARKER_WINDOW_MS - 60_000 },
    },
  });
  await handleFinalizedObject(jpegAt(`users/${LIVE}/recipes/r1.jpg`), h.deps);
  assertEqual(h.deletes.length, 0, "deletes");
  assertEqual(h.audits.length, 0, "audit rows");
  assertEqual(h.downloads.length, 1, "downloads");
});

test("BUT-2294: an Auth error other than not-found fails OPEN (object kept)", async () => {
  const h = harness({ authError: "auth/internal-error" });
  await handleFinalizedObject(jpegAt(`users/${LIVE}/recipes/r1.jpg`), h.deps);
  assertEqual(h.deletes.length, 0, "deletes");
  assertEqual(h.audits.length, 0, "audit rows");
  assertEqual(h.downloads.length, 1, "moderation still runs");
});

test("BUT-2294: a marker read error fails OPEN for a live account", async () => {
  const h = harness({ markerError: "unavailable" });
  await handleFinalizedObject(jpegAt(`users/${LIVE}/recipes/r1.jpg`), h.deps);
  assertEqual(h.deletes.length, 0, "deletes");
  assertEqual(h.audits.length, 0, "audit rows");
  assertEqual(h.downloads.length, 1, "moderation still runs");
});

test("BUT-2294: Auth not-found still deletes when the marker read fails", async () => {
  const h = harness({ gone: [ERASED], markerError: "unavailable" });
  const name = `users/${ERASED}/recipes/r1.jpg`;
  await handleFinalizedObject(jpegAt(name), h.deps);
  assertEqual(JSON.stringify(h.deletes), JSON.stringify([name]), "deletes");
});

test("BUT-2294: the PATH owner decides, never metadata.uploadedBy", async () => {
  const h = harness({ gone: [ERASED] });
  const name = `users/${LIVE}/recipes/r1.jpg`;
  await handleFinalizedObject(jpegAt(name, { uploadedBy: ERASED }), h.deps);
  assertEqual(h.deletes.length, 0, "deletes");
  assertEqual(JSON.stringify(h.ownerLookups), JSON.stringify([LIVE]), "lookups");
});

test("BUT-2294: objects outside users/ trigger no owner lookup", async () => {
  for (const name of [
    `feedback/${ERASED}/shot.png`,
    "shared/recipes/r1/cover.jpg",
    `models/${ERASED}/m.bin`,
    `corpus/${ERASED}/p0001.jpg`,
  ]) {
    const h = harness({ gone: [ERASED] });
    await handleFinalizedObject(
      { ...jpegAt(name), metadata: { uploadedBy: ERASED } },
      h.deps
    );
    assertEqual(h.ownerLookups.length, 0, `auth lookups for ${name}`);
    assertEqual(h.markerReads.length, 0, `marker reads for ${name}`);
    assertEqual(h.deletes.length, 0, `deletes for ${name}`);
  }
});

// Kokboksprovet (decision 2026-11-07): cookbook photos under corpus/ get the
// same byte check as every other upload, and no owner lookup.
test("corpus/: a page photo whose bytes match its type is kept", async () => {
  const h = harness({});
  const name = "corpus/book-0001/p0001.jpg";
  await handleFinalizedObject(jpegAt(name), h.deps);
  assertEqual(JSON.stringify(h.downloads), JSON.stringify([name]), "downloads");
  assertEqual(h.deletes.length, 0, "deletes");
  assertEqual(h.audits.length, 0, "audit rows");
  assertEqual(h.ownerLookups.length, 0, "owner lookups");
});

test("corpus/: a page photo declared HEIC with JPEG bytes is deleted and audited", async () => {
  const h = harness({});
  const name = "corpus/book-0001/p0002.heic";
  await handleFinalizedObject(
    { bucket: "b", name, contentType: "image/heic" },
    h.deps
  );
  assertEqual(JSON.stringify(h.deletes), JSON.stringify([name]), "deletes");
  assertEqual(h.audits.length, 1, "audit rows");
  assertEqual(
    (h.audits[0].metadata as Record<string, unknown>).reason,
    "magic_byte_mismatch_declared_heic_actual_jpeg",
    "reason"
  );
});

test("BUT-2294: through accountExists, auth/user-not-found deletes and auth/internal-error keeps", async () => {
  const notFound = harness({});
  notFound.deps.ownerExists = (uid: string) =>
    accountExists(uid, async () => {
      throw Object.assign(new Error("gone"), { code: "auth/user-not-found" });
    });
  const name = `users/${ERASED}/recipes/r1.jpg`;
  await handleFinalizedObject(jpegAt(name), notFound.deps);
  assertEqual(JSON.stringify(notFound.deletes), JSON.stringify([name]), "not-found deletes");

  const transient = harness({});
  transient.deps.ownerExists = (uid: string) =>
    accountExists(uid, async () => {
      throw Object.assign(new Error("flaky"), { code: "auth/internal-error" });
    });
  await handleFinalizedObject(jpegAt(name), transient.deps);
  assertEqual(transient.deletes.length, 0, "internal-error keeps");
  assertEqual(transient.downloads.length, 1, "internal-error still moderates");
});

test("BUT-818: only users/ images are sent to Vision", async () => {
  const h = harness({});
  for (const name of [`users/${LIVE}/recipes/r.jpg`, `feedback/${LIVE}/s.jpg`, "corpus/book-1/p.jpg"]) {
    await handleFinalizedObject(jpegAt(name), h.deps);
  }
  assertEqual(JSON.stringify(h.annotateCalls), JSON.stringify([`gs://b/users/${LIVE}/recipes/r.jpg`]), "annotate");
});

test("BUT-818: explicit image is copied to quarantine without its token, then deleted; the PATH owner is audited", async () => {
  const h = harness({ explicit: true });
  const name = `users/${LIVE}/recipes/r.jpg`;
  await handleFinalizedObject(jpegAt(name, { uploadedBy: ERASED }), h.deps);
  assertEqual(JSON.stringify(h.copies), JSON.stringify([`${name}->quarantine/${name}`]), "copy");
  assertEqual(
    JSON.stringify(h.metadataSets),
    JSON.stringify([{ name: `quarantine/${name}`, metadata: { firebaseStorageDownloadTokens: null } }]),
    "token stripped from the copy"
  );
  assertEqual(JSON.stringify(h.deletes), JSON.stringify([name]), "original deleted");
  assertEqual(h.audits[0]?.operation, "storage_upload_quarantined", "audit operation");
  assertEqual(h.audits[0]?.userId, LIVE, "path owner, never metadata.uploadedBy");
});

test("BUT-818 step 2: the copy names its case and keeps the original token; the owner's decision is filed after the move", async () => {
  const h = harness({ explicit: true });
  const name = `users/${LIVE}/recipes/r.jpg`;
  await handleFinalizedObject(
    jpegAt(name, { firebaseStorageDownloadTokens: "tok-1,tok-2" }),
    h.deps
  );
  assertEqual(h.copyMetadata[0]?.reportId, `case-of-${LIVE}`, "case on the copy");
  assertEqual(h.copyMetadata[0]?.originalToken, "tok-1", "first token kept for the restore");
  assertEqual(
    JSON.stringify(h.decisions),
    JSON.stringify([{ reportId: `case-of-${LIVE}`, ownerUid: LIVE, now: new Date(0) }]),
    "one decision for the path owner"
  );
});

test("BUT-818 step 2: no decision when the image could not be moved, or was clean", async () => {
  const clean = harness({});
  await handleFinalizedObject(jpegAt(`users/${LIVE}/recipes/r.jpg`), clean.deps);
  assertEqual(clean.decisions.length, 0, "clean image");

  const h = harness({ explicit: true });
  const bucket = (h.deps.bucket as () => { file(n: string): Record<string, unknown> })();
  h.deps.bucket = () => ({
    file(n: string) {
      return {
        ...bucket.file(n),
        async copy() {
          throw Object.assign(new Error("copy"), { code: 503 });
        },
      };
    },
  });
  let threw = false;
  try {
    await handleFinalizedObject(jpegAt(`users/${LIVE}/recipes/r.jpg`), h.deps);
  } catch {
    threw = true;
  }
  assertEqual(threw, true, "transient quarantine copy error rethrows for retry");
  assertEqual(h.decisions.length, 0, "image left in place, so no decision");
});

test("BUT-818 step 2: an unreachable case pointer still quarantines, under a case of its own", async () => {
  const h = harness({ explicit: true });
  h.deps.chooseCase = async () => {
    throw Object.assign(new Error(`No such object: quarantine/users/${LIVE}/.cases/1`), { code: 503 });
  };
  const name = `users/${LIVE}/recipes/r.jpg`;
  await handleFinalizedObject(jpegAt(name), h.deps);
  assertEqual(JSON.stringify(h.deletes), JSON.stringify([name]), "original still removed");
  assertEqual(/^safesearch_[0-9a-f]{24}$/.test(String(h.copyMetadata[0]?.reportId)), true, "fresh case id");
  assertEqual(h.decisions.length, 1, "decision still filed");
});

test("BUT-818 step 2: an original that cannot be deleted files no decision, and its copy leaves the case", async () => {
  const h = harness({ explicit: true });
  const bucket = (h.deps.bucket as () => { file(n: string): Record<string, unknown> })();
  h.deps.bucket = () => ({
    file(n: string) {
      const f = bucket.file(n);
      return n.startsWith("quarantine/")
        ? f
        : {
          ...f,
          async delete() {
            throw Object.assign(new Error("delete"), { code: 503 });
          },
        };
    },
  });
  let threw = false;
  try {
    await handleFinalizedObject(jpegAt(`users/${LIVE}/recipes/r.jpg`), h.deps);
  } catch {
    threw = true;
  }
  assertEqual(threw, true, "transient original delete error rethrows for retry");
  assertEqual(h.decisions.length, 0, "the owner is not told about a still-visible image");
  assertEqual(
    JSON.stringify(h.metadataSets.at(-1)),
    JSON.stringify({ name: `quarantine/users/${LIVE}/recipes/r.jpg`, metadata: { reportId: null } }),
    "copy detached from its case"
  );
});

test("BUT-818 step 2: a copy whose token could not be stripped leaves the case, and the original stays", async () => {
  const h = harness({ explicit: true });
  const bucket = (h.deps.bucket as () => { file(n: string): Record<string, unknown> })();
  h.deps.bucket = () => ({
    file(n: string) {
      const f = bucket.file(n) as { setMetadata(m: Record<string, unknown>): Promise<void> };
      return {
        ...f,
        async setMetadata(meta: { metadata?: Record<string, unknown> }) {
          if (meta.metadata && "firebaseStorageDownloadTokens" in meta.metadata) {
            throw Object.assign(new Error("strip"), { code: 503 });
          }
          await f.setMetadata(meta);
        },
      };
    },
  });
  let threw = false;
  try {
    await handleFinalizedObject(jpegAt(`users/${LIVE}/recipes/r.jpg`), h.deps);
  } catch {
    threw = true;
  }
  assertEqual(threw, true, "transient token strip error rethrows for retry");
  assertEqual(h.decisions.length, 0, "no decision");
  assertEqual(h.deletes.length, 0, "original left in place");
  assertEqual(
    JSON.stringify(h.metadataSets.at(-1)),
    JSON.stringify({ name: `quarantine/users/${LIVE}/recipes/r.jpg`, metadata: { reportId: null } }),
    "copy detached from its case"
  );
});

test("BUT-818 step 2: a failed decision does not throw; the image stays quarantined", async () => {
  const h = harness({ explicit: true, decisionError: true });
  const name = `users/${LIVE}/recipes/r.jpg`;
  await handleFinalizedObject(jpegAt(name), h.deps);
  assertEqual(JSON.stringify(h.deletes), JSON.stringify([name]), "original still deleted");
});

test("BUT-818: an ops/ file the server wrote is left alone", async () => {
  const h = harness({});
  await handleFinalizedObject({ bucket: "b", name: "ops/resets/r1.json", contentType: "application/json" }, h.deps);
  assertEqual(h.deletes.length + h.downloads.length + h.audits.length, 0, "untouched");
});

// ----- BUT-2799: retry: true, fail-closed head/Vision errors, and event-age guard -----

test("BUT-2799: moderateUpload trigger declares retry: true", () => {
  assertEqual(moderateUpload.__endpoint?.eventTrigger?.retry, true, "retry enabled on trigger");
});

test("BUT-2799: head-bytes transient read error throws for retry; 404 returns cleanly", async () => {
  const transient = harness({});
  const b1 = (transient.deps.bucket as () => { file(n: string): Record<string, unknown> })();
  transient.deps.bucket = () => ({
    file(n: string) {
      return {
        ...b1.file(n),
        async download() {
          throw Object.assign(new Error("unavailable"), { code: 503 });
        },
      };
    },
  });
  let threw503 = false;
  try {
    await handleFinalizedObject(jpegAt(`users/${LIVE}/recipes/r.jpg`), transient.deps);
  } catch (err) {
    threw503 = (err as { code?: unknown }).code === 503;
  }
  assertEqual(threw503, true, "503 head read must throw for retry");

  const missing = harness({});
  const b2 = (missing.deps.bucket as () => { file(n: string): Record<string, unknown> })();
  missing.deps.bucket = () => ({
    file(n: string) {
      return {
        ...b2.file(n),
        async download() {
          throw Object.assign(new Error("not found"), { code: 404 });
        },
      };
    },
  });
  await handleFinalizedObject(jpegAt(`users/${LIVE}/recipes/gone.jpg`), missing.deps);
  assertEqual(missing.annotateCalls.length, 0, "404 returns without calling Vision");
});

test("BUT-2799: transient Vision failure throws for retry instead of failing open", async () => {
  const h = harness({});
  h.deps.annotate = async () => {
    throw Object.assign(new Error("vision 503"), { code: 14 });
  };
  let threw = false;
  try {
    await handleFinalizedObject(jpegAt(`users/${LIVE}/recipes/r.jpg`), h.deps);
  } catch (err) {
    threw = (err as { code?: unknown }).code === 14;
  }
  assertEqual(threw, true, "Vision 14 must throw for retry");
});

test("BUT-2799: expired retry event is abandoned via logCascadeAbandoned without downloading", async () => {
  const h = harness({});
  const oldTime = new Date(Date.now() - CASCADE_MAX_EVENT_AGE_MS - 60_000).toISOString();
  const { lines } = await printedErrorLines(() =>
    handleFinalizedObject(jpegAt(`users/${LIVE}/recipes/r.jpg`), {
      ...h.deps,
      eventTime: oldTime,
    })
  );
  assertEqual(h.downloads.length, 0, "expired event must not download");
  assertEqual(h.annotateCalls.length, 0, "expired event must not call Vision");
  assertEqual(
    JSON.stringify(lines),
    JSON.stringify([{ severity: "ERROR", message: CASCADE_ABANDONED_LOG, cascade: "moderateUpload", eventTime: oldTime }]),
    "emits cascade.abandoned alert line with no uid/path"
  );
});

async function run(): Promise<void> {
  console.log("BUT-780: moderateUpload unit tests\n");
  console.log("===================================\n");
  let failed = 0;
  for (const t of tests) {
    try {
      await t.fn();
      console.log(`  PASS  ${t.name}`);
    } catch (err) {
      failed++;
      console.log(`  FAIL  ${t.name}`);
      console.log(err);
    }
  }
  console.log(
    `\n${tests.length - failed}/${tests.length} passed` +
      (failed ? `, ${failed} failed` : "")
  );
  if (failed > 0) process.exit(1);
}

run().catch((err) => {
  console.error(err);
  process.exit(1);
});
