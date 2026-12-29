/**
 * BUT-2788: GDPR Art. 17 feedback screenshot erasure (12-month TTL + account
 * deletion), `onUserDeleted` retry/error-isolation/log-hashing hardening, and
 * synchronous main-cascade + residual-probe parity for collections previously
 * left to the async Auth trigger.
 *
 * Run: npx ts-node src/__tests__/but2788-gdpr-feedback-erasure.test.ts
 */

import * as assert from "assert";
import { Timestamp } from "firebase-admin/firestore";
import { getApps, initializeApp } from "firebase-admin/app";
if (!getApps().length) {
  initializeApp({ projectId: "butlery-test-but2788" });
}

import { FakeFirestore } from "./_account-deletion-cascade-fake-firestore";
import {
  OTHER,
  UID,
  asDb,
  emptyResult,
  sawResidual,
} from "./_account-deletion-cascade-test-seeds";
import { runTests, UnitCase } from "./_unit-runner";
import { feedbackScreenshotPath } from "../cleanup/storage-path-guard";
import { handleFeedbackDeleted } from "../feedback/on-feedback-deleted";
import {
  cleanupFeedbackWithDeps,
  cleanupUserSocialData,
  FeedbackStorageBucket,
} from "../cleanup/on-user-deleted";
import {
  anonymizeReportedContentOwner,
  deleteFeedback,
  deletePublicProfile,
  deleteRecipeCookEvents,
  deleteScheduledNotifications,
  deleteSocialRequests,
  LEGACY_FRIEND_REQUESTS,
} from "../account/cascade/erasure-sync-steps";
import {
  probeRecipeCookEvents,
  probeUidKeyedAccountDocs,
} from "../account/cascade/residual-probe-account-docs";
import {
  feedbackStoragePrefix,
  userStoragePrefixes,
} from "../account/cascade/storage";
import {
  probeResidualData,
  USER_MODERATION,
} from "../account/account-deletion-cascade";
import { deleteUserStorageFiles } from "../account/request-account-deletion";
import { Storage } from "firebase-admin/storage";
import { hashUid } from "../shared/hash-uid";

const downloadUrl = (objectPath: string) =>
  `https://firebasestorage.googleapis.com/v0/b/butlery.firebasestorage.app/o/${encodeURIComponent(
    objectPath,
  )}?alt=media&token=secret`;

const cases: UnitCase[] = [
  // ── 1. feedbackScreenshotPath & onFeedbackDeleted ────────────────────────
  {
    name: "feedbackScreenshotPath accepts valid download and gs:// URLs strictly under feedback/{uid}/",
    fn: () => {
      assert.strictEqual(
        feedbackScreenshotPath(downloadUrl(`feedback/${UID}/1700000.png`), UID),
        `feedback/${UID}/1700000.png`,
      );
      assert.strictEqual(
        feedbackScreenshotPath(`gs://bucket/feedback/${UID}/shot.png`, UID),
        `feedback/${UID}/shot.png`,
      );
    },
  },
  {
    name: "feedbackScreenshotPath refuses traversal, double-encoding, other uids, and non-feedback paths",
    fn: () => {
      const bad = [
        downloadUrl(`feedback/${OTHER}/1700000.png`),
        downloadUrl(`users/${UID}/recipes/a.jpg`),
        downloadUrl(`feedback/${UID}/../${OTHER}/1.png`),
        `https://firebasestorage.googleapis.com/v0/b/b/o/feedback%2F${UID}%2F%252e%252e%2F1.png?alt=media`,
        downloadUrl(`feedback/${UID}/`),
        downloadUrl(`feedback/${UID}//1.png`),
        "https://example.com/not-firebase.png",
        "",
      ];
      for (const url of bad) {
        assert.strictEqual(
          feedbackScreenshotPath(url, UID),
          null,
          `expected null for ${url}`,
        );
      }
      assert.strictEqual(
        feedbackScreenshotPath(downloadUrl("feedback/a/b/1.png"), "a/b"),
        null,
      );
    },
  },
  {
    name: "onFeedbackDeleted deletes the screenshot when a feedback doc is deleted or expires via TTL",
    fn: async () => {
      const deleted: string[] = [];
      const bucket = {
        file: (p: string) => ({
          delete: async () => {
            deleted.push(p);
          },
        }),
      };
      const outcome = await handleFeedbackDeleted(bucket, "fb-1", {
        userId: UID,
        screenshotUrl: downloadUrl(`feedback/${UID}/1700000.png`),
      });
      assert.strictEqual(outcome, "deleted");
      assert.deepStrictEqual(deleted, [`feedback/${UID}/1700000.png`]);
    },
  },
  {
    name: "onFeedbackDeleted treats Storage 404 as idempotent success",
    fn: async () => {
      const bucket = {
        file: () => ({
          delete: async () => {
            throw Object.assign(new Error("No such object"), { code: 404 });
          },
        }),
      };
      const outcome = await handleFeedbackDeleted(bucket, "fb-404", {
        userId: UID,
        screenshotUrl: downloadUrl(`feedback/${UID}/gone.png`),
      });
      assert.strictEqual(outcome, "already-gone");
    },
  },
  {
    name: "onFeedbackDeleted refuses forged paths and never calls bucket.delete",
    fn: async () => {
      let called = false;
      const bucket = {
        file: () => ({
          delete: async () => {
            called = true;
          },
        }),
      };
      const outcome = await handleFeedbackDeleted(bucket, "fb-bad", {
        userId: UID,
        screenshotUrl: downloadUrl(`users/${OTHER}/avatars/me.png`),
      });
      assert.strictEqual(outcome, "refused-path");
      assert.strictEqual(called, false);
    },
  },
  {
    name: "onFeedbackDeleted rethrows transient Storage errors so retry: true retries",
    fn: async () => {
      const bucket = {
        file: () => ({
          delete: async () => {
            throw Object.assign(new Error("backend unavailable"), { code: 503 });
          },
        }),
      };
      await assert.rejects(
        handleFeedbackDeleted(bucket, "fb-503", {
          userId: UID,
          screenshotUrl: downloadUrl(`feedback/${UID}/1.png`),
        }),
        /backend unavailable/,
      );
    },
  },
  {
    name: "onFeedbackDeleted no-ops cleanly when screenshotUrl or userId is absent",
    fn: async () => {
      const bucket = { file: () => ({ delete: async () => { throw new Error("must not call"); } }) };
      assert.strictEqual(await handleFeedbackDeleted(bucket, "fb-0", undefined), "no-data");
      assert.strictEqual(
        await handleFeedbackDeleted(bucket, "fb-n", { userId: UID, screenshotUrl: null }),
        "no-screenshot",
      );
      assert.strictEqual(
        await handleFeedbackDeleted(bucket, "fb-u", {
          screenshotUrl: downloadUrl(`feedback/${UID}/1.png`),
        }),
        "missing-owner",
      );
    },
  },

  // ── 2. Account deletion Storage cleanup (main cascade + onUserDeleted) ──
  {
    name: "feedbackStoragePrefix and userStoragePrefixes guard invalid uids and include feedback/{uid}/",
    fn: () => {
      assert.strictEqual(feedbackStoragePrefix(UID), `feedback/${UID}/`);
      assert.throws(() => feedbackStoragePrefix(""));
      assert.throws(() => feedbackStoragePrefix("a/b"));
      assert.deepStrictEqual(userStoragePrefixes(UID), [
        `users/${UID}/`,
        `quarantine/users/${UID}/`,
        `feedback/${UID}/`,
      ]);
    },
  },
  {
    name: "deleteUserStorageFiles wipes users/, quarantine/users/, and feedback/ prefixes",
    fn: async () => {
      const prefixes: string[] = [];
      const storage = {
        bucket: () => ({
          deleteFiles: async (opts: { prefix: string }) => {
            prefixes.push(opts.prefix);
          },
        }),
      } as unknown as Storage;
      const ok = await deleteUserStorageFiles(storage, UID);
      assert.strictEqual(ok, true);
      assert.deepStrictEqual(prefixes, [
        `users/${UID}/`,
        `quarantine/users/${UID}/`,
        `feedback/${UID}/`,
      ]);
    },
  },
  {
    name: "cleanupFeedbackWithDeps wipes feedback/{uid}/ Storage even when Firestore feedback docs already expired",
    fn: async () => {
      const store = new FakeFirestore();
      const deletedPrefixes: string[] = [];
      const bucket: FeedbackStorageBucket = {
        deleteFiles: async (opts) => {
          deletedPrefixes.push(opts.prefix);
        },
      };
      const count = await cleanupFeedbackWithDeps(asDb(store), bucket, UID);
      assert.strictEqual(count, 0);
      assert.deepStrictEqual(deletedPrefixes, [`feedback/${UID}/`]);
      const storageAudit = store
        .idsIn("audit_logs")
        .map((id) => store.get(`audit_logs/${id}`))
        .find((r) => r?.resourceType === "storage:feedback");
      assert.ok(storageAudit, "expected standalone storage:feedback audit row");
    },
  },
  {
    name: "cleanupFeedbackWithDeps throws when Storage delete fails instead of silently swallowing it",
    fn: async () => {
      const store = new FakeFirestore();
      store.set("feedback/f1", { userId: UID, description: "bug" });
      const bucket: FeedbackStorageBucket = {
        deleteFiles: async () => {
          throw Object.assign(new Error("storage unavailable"), { code: 503 });
        },
      };
      await assert.rejects(
        cleanupFeedbackWithDeps(asDb(store), bucket, UID),
        /storage unavailable/,
      );
      // Firestore doc was still deleted before Storage failed.
      assert.strictEqual(store.has("feedback/f1"), false);
    },
  },

  // ── 3. onUserDeleted fault isolation + rethrow + hashUid logging ────────
  {
    name: "cleanupUserSocialData runs remaining independent steps after one fails, then throws for retry",
    fn: async () => {
      const store = new FakeFirestore();
      store.set(`public_profiles/${UID}`, { displayName: "Victim" });
      store.set(`recipe_cook_events/${UID}/events/e1`, { recipeId: "r1" });
      store.set(`users/${UID}/recentContentHashes/rolling`, { hashes: [] });
      store.set("scheduled_notifications/sn1", { userId: UID, payload: { title: "hi" } });

      // Force feedback Storage step (step 5) to fail transiently.
      const failingBucket = () => ({
        deleteFiles: async () => {
          throw Object.assign(new Error("transient GCS 503"), { code: 503 });
        },
      });

      const logged: string[] = [];
      const streams = [process.stdout, process.stderr];
      const origWrites = streams.map((s) => s.write);
      for (const s of streams) {
        s.write = ((chunk: unknown) => {
          logged.push(String(chunk));
          return true;
        }) as typeof s.write;
      }

      let threw: unknown = null;
      try {
        await cleanupUserSocialData(UID, {
          db: asDb(store),
          bucket: failingBucket,
        });
      } catch (err) {
        threw = err;
      } finally {
        streams.forEach((s, i) => {
          s.write = origWrites[i];
        });
      }

      assert.ok(threw instanceof Error, "expected first failure to be rethrown for failurePolicy retry");
      assert.strictEqual(
        store.has(`public_profiles/${UID}`),
        false,
        "step 7 (public_profiles) must still have run after step 5 failed",
      );
      assert.strictEqual(
        store.has("scheduled_notifications/sn1"),
        false,
        "step 9 (scheduled_notifications) must still have run",
      );
      assert.strictEqual(
        store.has(`users/${UID}/recentContentHashes/rolling`),
        false,
        "step 11 (content guard subcollections) must still have run",
      );
      assert.strictEqual(
        store.has(`recipe_cook_events/${UID}/events/e1`),
        false,
        "step 14 (recipe_cook_events) must still have run",
      );
      const output = logged.join("\n");
      assert.strictEqual(
        output.includes(UID),
        false,
        `raw uid leaked into onUserDeleted logs: ${output}`,
      );
      assert.strictEqual(
        output.includes(hashUid(UID)),
        true,
        "expected hashed uid in onUserDeleted logs",
      );
    },
  },

  // ── 4. Main-cascade synchronous steps & 1:1 residual-probe parity ───────
  {
    name: "public_profiles: probe catches residue, deletePublicProfile clears it, other users untouched",
    fn: async () => {
      const store = new FakeFirestore();
      store.set(`public_profiles/${UID}`, { displayName: "Me" });
      store.set(`public_profiles/${OTHER}`, { displayName: "Other" });

      const before = emptyResult();
      await probeResidualData(asDb(store), UID, before);
      assert.strictEqual(sawResidual(before), true);

      assert.strictEqual(await deletePublicProfile(asDb(store), UID), true);
      assert.strictEqual(store.has(`public_profiles/${UID}`), false);
      assert.strictEqual(store.has(`public_profiles/${OTHER}`), true);

      const after = emptyResult();
      await probeResidualData(asDb(store), UID, after);
      assert.strictEqual(sawResidual(after), false);
    },
  },
  {
    name: "feedback: probe catches residue, deleteFeedback clears it, other users untouched",
    fn: async () => {
      const store = new FakeFirestore();
      store.set("feedback/f-own", { userId: UID, description: "mine" });
      store.set("feedback/f-other", { userId: OTHER, description: "theirs" });

      const before = emptyResult();
      await probeResidualData(asDb(store), UID, before);
      assert.strictEqual(sawResidual(before), true);

      assert.strictEqual(await deleteFeedback(asDb(store), UID), true);
      assert.strictEqual(store.has("feedback/f-own"), false);
      assert.strictEqual(store.has("feedback/f-other"), true);

      const after = emptyResult();
      await probeResidualData(asDb(store), UID, after);
      assert.strictEqual(sawResidual(after), false);
    },
  },
  {
    name: "social_requests & legacy friend_requests: probe catches both directions & spellings, deleter clears them",
    fn: async () => {
      const scenarios: Array<[string, Record<string, unknown>]> = [
        ["social_requests/sent", { fromUserId: UID, toUserId: OTHER }],
        ["social_requests/recv", { fromUserId: OTHER, toUserId: UID }],
        [`${LEGACY_FRIEND_REQUESTS}/leg-sent`, { fromUserId: UID, toUserId: OTHER }],
        [`${LEGACY_FRIEND_REQUESTS}/leg-recv`, { fromUserId: OTHER, toUserId: UID }],
      ];
      for (const [docPath, data] of scenarios) {
        const store = new FakeFirestore();
        store.set(docPath, data);
        store.set("social_requests/stranger", { fromUserId: OTHER, toUserId: "third" });

        const before = emptyResult();
        await probeResidualData(asDb(store), UID, before);
        assert.strictEqual(sawResidual(before), true, `probe missed ${docPath}`);

        assert.strictEqual(await deleteSocialRequests(asDb(store), UID), true);
        assert.strictEqual(store.has(docPath), false, `deleter missed ${docPath}`);
        assert.strictEqual(store.has("social_requests/stranger"), true);

        const audits = store
          .idsIn("audit_logs")
          .map((id) => store.get(`audit_logs/${id}`))
          .filter((r) => r?.operation === "cascade_delete");
        assert.strictEqual(audits.length, 1, `expected 1 audit row for ${docPath}`);
        assert.strictEqual(
          (audits[0]?.metadata as { targetUid?: unknown })?.targetUid,
          OTHER,
          `expected audit targetUid=OTHER for ${docPath}`,
        );

        const after = emptyResult();
        await probeResidualData(asDb(store), UID, after);
        assert.strictEqual(sawResidual(after), false, `probe still dirty after deleting ${docPath}`);
      }

      // Malformed request without counterparty string sets targetUid=null in audit row.
      const malformed = new FakeFirestore();
      malformed.set("social_requests/no-counterparty", { fromUserId: UID, toUserId: 123 });
      assert.strictEqual(await deleteSocialRequests(asDb(malformed), UID), true);
      const malformedAudit = malformed
        .idsIn("audit_logs")
        .map((id) => malformed.get(`audit_logs/${id}`))
        .find((r) => r?.operation === "cascade_delete");
      assert.strictEqual(
        (malformedAudit?.metadata as { targetUid?: unknown })?.targetUid,
        null,
        "non-string counterparty must audit as targetUid=null",
      );
    },
  },
  {
    name: "recipe_cook_events: probe catches events subcollection and root doc, deleter clears both",
    fn: async () => {
      // Subcollection under ghost parent (no root doc)
      const ghost = new FakeFirestore();
      ghost.set(`recipe_cook_events/${UID}/events/e1`, { recipeId: "r1" });
      ghost.set(`recipe_cook_events/${OTHER}/events/e2`, { recipeId: "r2" });

      const ghostBefore = emptyResult();
      await probeResidualData(asDb(ghost), UID, ghostBefore);
      assert.strictEqual(sawResidual(ghostBefore), true);

      assert.strictEqual(await deleteRecipeCookEvents(asDb(ghost), UID), true);
      assert.strictEqual(ghost.has(`recipe_cook_events/${UID}/events/e1`), false);
      assert.strictEqual(ghost.has(`recipe_cook_events/${OTHER}/events/e2`), true);

      const ghostAfter = emptyResult();
      await probeResidualData(asDb(ghost), UID, ghostAfter);
      assert.strictEqual(sawResidual(ghostAfter), false);

      // Root doc standing alone
      const rootOnly = new FakeFirestore();
      rootOnly.set(`recipe_cook_events/${UID}`, { totalCooks: 4 });
      const rootBefore = emptyResult();
      await probeResidualData(asDb(rootOnly), UID, rootBefore);
      assert.strictEqual(sawResidual(rootBefore), true);

      assert.strictEqual(await deleteRecipeCookEvents(asDb(rootOnly), UID), true);
      assert.strictEqual(rootOnly.has(`recipe_cook_events/${UID}`), false);

      const rootAfter = emptyResult();
      await probeResidualData(asDb(rootOnly), UID, rootAfter);
      assert.strictEqual(sawResidual(rootAfter), false);

      // Direct probe functions verify clean vs dirty and fail-closed on read errors.
      assert.strictEqual(await probeRecipeCookEvents(asDb(rootOnly), UID), 0);
      assert.strictEqual(await probeUidKeyedAccountDocs(asDb(rootOnly), UID), 0);

      // Empty subcollection (count === 0) must return 0 and emit no residual warning.
      const emptySubDb = {
        collection: () => ({
          doc: () => ({
            listCollections: async () => [
              { id: "events", count: () => ({ get: async () => ({ data: () => ({ count: 0 }) }) }) },
            ],
            get: async () => ({ exists: false }),
          }),
        }),
      };
      const warnLines: string[] = [];
      const origErrWrite = process.stderr.write;
      process.stderr.write = ((chunk: unknown) => {
        warnLines.push(String(chunk));
        return true;
      }) as typeof process.stderr.write;
      try {
        assert.strictEqual(await probeRecipeCookEvents(emptySubDb as never, UID), 0);
      } finally {
        process.stderr.write = origErrWrite;
      }
      assert.strictEqual(
        warnLines.some((l) => l.includes("residual in recipe_cook_events")),
        false,
        `empty subcollection must not warn: ${warnLines.join("")}`,
      );

      const failingDb = {
        collection: () => ({
          doc: () => ({
            listCollections: async () => {
              throw new Error("unavailable");
            },
            get: async () => {
              throw new Error("unavailable");
            },
          }),
        }),
      };
      assert.strictEqual(
        (await probeRecipeCookEvents(failingDb as never, UID)) >= 2,
        true,
      );
    },
  },
  {
    name: "scheduled_notifications: probe catches both userId and senderId legs, deleter clears both",
    fn: async () => {
      for (const [docPath, data] of [
        ["scheduled_notifications/recv", { userId: UID, senderId: OTHER }],
        ["scheduled_notifications/sent", { userId: OTHER, senderId: UID }],
      ] as const) {
        const store = new FakeFirestore();
        store.set(docPath, data);
        store.set("scheduled_notifications/other", { userId: OTHER, senderId: "third" });

        const before = emptyResult();
        await probeResidualData(asDb(store), UID, before);
        assert.strictEqual(sawResidual(before), true, `probe missed ${docPath}`);

        assert.strictEqual(await deleteScheduledNotifications(asDb(store), UID), true);
        assert.strictEqual(store.has(docPath), false);
        assert.strictEqual(store.has("scheduled_notifications/other"), true);

        const audit = store
          .idsIn("audit_logs")
          .map((id) => store.get(`audit_logs/${id}`))
          .find((r) => r?.operation === "cascade_delete");
        assert.strictEqual(
          (audit?.metadata as { targetUid?: unknown })?.targetUid,
          docPath.endsWith("/sent") ? OTHER : null,
          `unexpected targetUid for ${docPath}`,
        );

        const after = emptyResult();
        await probeResidualData(asDb(store), UID, after);
        assert.strictEqual(sawResidual(after), false);
      }

      // Malformed sent notification without string userId audits as targetUid=null.
      const badSent = new FakeFirestore();
      badSent.set("scheduled_notifications/bad", { userId: 42, senderId: UID });
      assert.strictEqual(await deleteScheduledNotifications(asDb(badSent), UID), true);
      const badAudit = badSent
        .idsIn("audit_logs")
        .map((id) => badSent.get(`audit_logs/${id}`))
        .find((r) => r?.operation === "cascade_delete");
      assert.strictEqual(
        (badAudit?.metadata as { targetUid?: unknown })?.targetUid,
        null,
        "non-string recipient must audit as targetUid=null",
      );
    },
  },
  {
    name: "reports contentOwnerId: anonymized & probed when unheld, skipped by probe when legal hold stands",
    fn: async () => {
      const store = new FakeFirestore();
      store.set("reports/rep-own", {
        reporterId: OTHER,
        contentOwnerId: UID,
        status: "closed",
      });
      store.set("reports/rep-other", {
        reporterId: "third",
        contentOwnerId: OTHER,
        status: "closed",
      });

      // Unheld: probe catches un-anonymized report.
      const unheldBefore = emptyResult();
      await probeResidualData(asDb(store), UID, unheldBefore);
      assert.strictEqual(sawResidual(unheldBefore), true);

      // Held: probe deliberately skips contentOwnerId while hold stands.
      const heldResult = emptyResult();
      heldResult.retained.push({
        resourceType: USER_MODERATION,
        legalBasis: "GDPR Art. 17(3)(e)",
        holdUntil: Timestamp.fromDate(new Date("2027-03-08")),
        provisional: false,
      });
      await probeResidualData(asDb(store), UID, heldResult);
      assert.strictEqual(sawResidual(heldResult), false);

      // Unheld: anonymizer nulls contentOwnerId and probe reads clean.
      assert.strictEqual(await anonymizeReportedContentOwner(asDb(store), UID), true);
      assert.strictEqual(store.get("reports/rep-own")?.contentOwnerId, null);
      assert.strictEqual(store.get("reports/rep-other")?.contentOwnerId, OTHER);

      const unheldAfter = emptyResult();
      await probeResidualData(asDb(store), UID, unheldAfter);
      assert.strictEqual(sawResidual(unheldAfter), false);
    },
  },
];

void runTests("BUT-2788 GDPR Art. 17 feedback & erasure closure", cases);
