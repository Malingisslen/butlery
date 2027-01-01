/**
 * Firestore rules tests for the BUT-458 + BUT-459 hardenings of
 * `recipe_comments` and the related blocking gates on `recipe_ratings`
 * and `user_notifications`.
 *
 * Before BUT-458: any authenticated user could read every comment in
 * the global `recipe_comments` collection — recipe ownership was not
 * server-verifiable from the comment doc. BUT-458 adds denormalised
 * `recipeOwnerId` + `sharedWithUserIds` onto every new comment so the
 * read rule can restrict access to owner / shared recipients / author /
 * admin. Legacy comments without these fields fall back to author-only
 * read.
 *
 * BUT-459 layers the blocking gate on top — comment / rating /
 * notification creates targeting a user that has blocked the actor
 * are denied via `isNotBlockedBy(...)`. Notifications use the
 * existing recipient-uid field; comments + ratings use the
 * denormalised `recipeOwnerId`.
 *
 * Each test name states the behavior it proves. If a test fails, either
 * the rules regressed or the design intent changed — decide which.
 *
 * Prerequisite: Firestore emulator must be running locally
 * (`firebase emulators:start --only firestore --project demo-test`).
 *
 * Run with: npx ts-node src/__tests__/recipe-comments-rules.test.ts
 */

import * as fs from "fs";
import * as path from "path";
import {
  initializeTestEnvironment,
  RulesTestEnvironment,
  assertFails,
  assertSucceeds,
} from "@firebase/rules-unit-testing";
import { arrayRemove, arrayUnion, deleteField, increment, serverTimestamp } from "firebase/firestore";

const PROJECT_ID = "butlery-rules-recipe-comments";
const RULES_PATH =
  process.env.PROBE_RULES_PATH ??
  path.resolve(__dirname, "../../../firestore.rules");

const OWNER_UID = "recipe-owner-uid";
const AUTHOR_UID = "comment-author-uid";
const SHARED_UID = "shared-recipient-uid";
const STRANGER_UID = "stranger-uid";
const BLOCKED_UID = "blocked-uid";
const ADMIN_UID = "admin-uid";

let env: RulesTestEnvironment;

async function setup(): Promise<void> {
  const rules = fs.readFileSync(RULES_PATH, "utf8");
  env = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: { rules, host: "127.0.0.1", port: 8080 },
  });
  // Suites share one long-lived emulator; leftovers from an earlier run
  // turn a create-only write into a denied update.
  await env.clearFirestore();

  await env.withSecurityRulesDisabled(async (ctx) => {
    // Admin record (rules-locked collection).
    await ctx.firestore().doc(`admins/${ADMIN_UID}`).set({
      addedAt: new Date(),
    });

    // Friendship records used by user_notification create rule.
    // friend pairs: AUTHOR<->OWNER and BLOCKED<->OWNER (so BUT-459 blocking
    // gate is the discriminator, not the friendship gate).
    for (const a of [AUTHOR_UID, BLOCKED_UID, OWNER_UID]) {
      for (const b of [AUTHOR_UID, BLOCKED_UID, OWNER_UID]) {
        if (a === b) continue;
        await ctx
          .firestore()
          .doc(`users/${a}/friends/${b}`)
          .set({ addedAt: new Date() });
      }
    }

    // Block record: OWNER has blocked BLOCKED_UID.
    // Block doc id format is `${blockerUid}_${blockedUid}` per the
    // rule helper `isNotBlockedBy(target)` (returns false when
    // /blocks/${target}_${request.auth.uid} exists).
    await ctx
      .firestore()
      .doc(`blocks/${OWNER_UID}_${BLOCKED_UID}`)
      // BUT-2025: the shape `BlockRecord.toFirestore` actually writes — the two
      // id fields plus an ISO STRING stamp. `isNotBlockedBy` is a bare
      // `exists()` and reads no field.
      .set({
        blockerId: OWNER_UID,
        blockedId: BLOCKED_UID,
        blockedAt: new Date().toISOString(),
      });

  });
}

// Test isolation: the Firestore emulator persists documents across separate
// `npm run` invocations (env.cleanup() only closes clients, it does NOT wipe
// stored data). An `assertSucceeds(set(...))` against a FIXED doc id that
// already exists from a prior run is evaluated as an UPDATE, not a CREATE —
// and the recipe_comments update rule only permits text/counter changes, so a
// full-body re-set is denied and the create-allow test fails on the 2nd+ run.
// A per-run suffix keeps every create-allow target a brand-new doc id.
// (See firestore-rules-tester knowledge file, 2026-06-03 entry.)
const RUN = Date.now().toString(36);

// BUT-1386 (ADR-0002): recipe_comments + recipe_ratings create require
// `isAgeCompliant()` (custom claim `ageCompliant == true`).
// BUT-1419: recipe_comments create ADDITIONALLY requires `isAccountMatured()`
// (email_verified OR user-doc createdAt >= 60min). Every authed context that performs a create on a
// gated path therefore carries BOTH `ageCompliant:true` and `email_verified:true`
// so each test keeps isolating its intended gate (blocking / imageUrls /
// impersonation), not the age or maturity gate. Without maturity every comment
// create-allow fails closed — that is the BUT-1419 regression this file proves.
// (user_notifications creates are NOT age- or maturity-gated and stay claimless.)
const AGE_OK_MATURED = { ageCompliant: true, email_verified: true };

async function teardown(): Promise<void> {
  if (env) await env.cleanup();
}

type TestFn = () => Promise<void>;
const tests: { name: string; fn: TestFn }[] = [];
function test(name: string, fn: TestFn): void {
  tests.push({ name, fn });
}

// ----------------------------------------------------------------------------
// Body builders
// ----------------------------------------------------------------------------

/** Comment body that satisfies all required fields including the new denorm. */
function validCommentBody(
  authorUid: string,
  extra: Record<string, unknown> = {}
): Record<string, unknown> {
  return {
    recipeId: "recipe-1",
    authorId: authorUid,
    text: "ser gott ut!",
    createdAt: serverTimestamp(),
    recipeOwnerId: OWNER_UID,
    sharedWithUserIds: [SHARED_UID],
    likesCount: 0,
    replyCount: 0,
    isDeleted: false,
    ...extra,
  };
}

/** Rating body with the new optional recipeOwnerId field. */
function validRatingBody(
  raterUid: string,
  extra: Record<string, unknown> = {}
): Record<string, unknown> {
  return {
    recipeId: "recipe-1",
    userId: raterUid,
    rating: 5,
    createdAt: serverTimestamp(),
    recipeOwnerId: OWNER_UID,
    ...extra,
  };
}

/** Notification body — recipient is the second arg. */
function validNotificationBody(
  senderUid: string,
  recipientUid: string,
  extra: Record<string, unknown> = {}
): Record<string, unknown> {
  return {
    userId: recipientUid,
    senderId: senderUid,
    type: "comment",
    title: "ny kommentar",
    body: "någon har kommenterat ditt recept",
    createdAt: serverTimestamp(),
    ...extra,
  };
}

// ----------------------------------------------------------------------------
// A2: recipe_comments read access (4 deny + 3 allow)
// ----------------------------------------------------------------------------

async function seedComment(
  id: string,
  body: Record<string, unknown>
): Promise<void> {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await ctx.firestore().doc(`recipe_comments/${id}`).set(body);
  });
}

// ALLOW: comment author can always read their own comment (covers also
// the legacy fallback path — author-only read for rows lacking
// recipeOwnerId).
test("recipe_comments: comment author can read own comment", async () => {
  await seedComment("c-author-read", validCommentBody(AUTHOR_UID));
  const ctx = env.authenticatedContext(AUTHOR_UID);
  await assertSucceeds(ctx.firestore().doc(`recipe_comments/c-author-read`).get());
});

// ALLOW: recipe owner can read comments on their own recipe (the BUT-458
// denormalised access path).
test("recipe_comments: recipe owner can read comments on their recipe", async () => {
  await seedComment("c-owner-read", validCommentBody(AUTHOR_UID));
  const ctx = env.authenticatedContext(OWNER_UID);
  await assertSucceeds(ctx.firestore().doc(`recipe_comments/c-owner-read`).get());
});

// ALLOW: a user the recipe was shared with can read its comments.
test("recipe_comments: shared recipient can read comments", async () => {
  await seedComment("c-shared-read", validCommentBody(AUTHOR_UID));
  const ctx = env.authenticatedContext(SHARED_UID);
  await assertSucceeds(ctx.firestore().doc(`recipe_comments/c-shared-read`).get());
});

// DENY: a random authenticated stranger cannot read a comment on a
// recipe they don't own and weren't shared.
test("recipe_comments: random user cannot read other people's comments", async () => {
  await seedComment("c-stranger-read", validCommentBody(AUTHOR_UID));
  const ctx = env.authenticatedContext(STRANGER_UID);
  await assertFails(ctx.firestore().doc(`recipe_comments/c-stranger-read`).get());
});

// BUT-2054: the deny is the STRANGER deny, not a blocking deny. Measured with
// a fixture mutant (the block document repointed to an unused uid): this case
// still passes with no block in existence, while the four cases that do turn
// on blocking go red. The read limb carries no blocking conjunct — it is
// author OR recipeOwnerId OR sharedWithUserIds, plus the admin path — and
// BLOCKED_UID is none of those, exactly like STRANGER_UID above.
//
// Malin's explicit call, 2026-09-09: a blocked person MAY read comments on the
// blocker's recipe, and that is the decision rather than a gap. Hiding them
// would tell the blocked person they are blocked, which is the same reasoning
// that keeps the poll tally visible (BUT-1917). See
// `.claude/rules/accepted-deviations.md`.
test("recipe_comments: blocked user is neither author, owner nor shared — stranger deny", async () => {
  await seedComment("c-blocked-read", validCommentBody(AUTHOR_UID));
  const ctx = env.authenticatedContext(BLOCKED_UID);
  await assertFails(ctx.firestore().doc(`recipe_comments/c-blocked-read`).get());
});

// DENY: an unauthenticated client cannot read.
test("recipe_comments: unauthenticated client cannot read", async () => {
  await seedComment("c-anon-read", validCommentBody(AUTHOR_UID));
  const ctx = env.unauthenticatedContext();
  await assertFails(ctx.firestore().doc(`recipe_comments/c-anon-read`).get());
});

// DENY: a user not in sharedWithUserIds (i.e. the recipe was shared but
// not with them) cannot read.
test("recipe_comments: non-shared user cannot read despite recipe being shared", async () => {
  await seedComment(
    "c-not-shared-read",
    validCommentBody(AUTHOR_UID, { sharedWithUserIds: ["someone-else-uid"] })
  );
  const ctx = env.authenticatedContext(SHARED_UID);
  await assertFails(ctx.firestore().doc(`recipe_comments/c-not-shared-read`).get());
});

// ALLOW (admin override): admins can read any comment for moderation.
test("recipe_comments: admin can read any comment (moderation)", async () => {
  await seedComment("c-mod-read", validCommentBody(AUTHOR_UID));
  const ctx = env.authenticatedContext(ADMIN_UID);
  await assertSucceeds(ctx.firestore().doc(`recipe_comments/c-mod-read`).get());
});

// ----------------------------------------------------------------------------
// Create helpers
//
// A recipe_comments or recipe_ratings create is refused unless the same batch
// stamps `users/{uid}/rate_limits/{comments|recipe_ratings}` keyed on the new
// document's id (`rateLimitStamped`). A blocked actor gets its own block record from `blockedActor`.
// ----------------------------------------------------------------------------

const DAY_MS = 24 * 60 * 60 * 1000;

function actor(tag: string): string {
  return `rc-${tag}-${RUN}`;
}

/** A per-run actor that OWNER_UID has blocked. */
async function blockedActor(tag: string): Promise<string> {
  const uid = `rc-blocked-${tag}-${RUN}`;
  await env.withSecurityRulesDisabled(async (ctx) => {
    await ctx.firestore().doc(`blocks/${OWNER_UID}_${uid}`).set({
      blockerId: OWNER_UID,
      blockedId: uid,
      blockedAt: new Date().toISOString(),
    });
  });
  return uid;
}

function createStamped(
  uid: string,
  type: "comments" | "recipe_ratings",
  docPath: string,
  body: Record<string, unknown>,
  claims: Record<string, unknown> = AGE_OK_MATURED
): Promise<void> {
  const db = env.authenticatedContext(uid, claims).firestore();
  const batch = db.batch();
  batch.set(db.doc(docPath), body);
  batch.set(
    db.doc(`users/${uid}/rate_limits/${type}`),
    {
      lastWrite: serverTimestamp(),
      expireAt: new Date(Date.now() + 2 * DAY_MS),
      lastDocId: docPath.split("/").pop() as string,
    },
    { merge: true }
  );
  return batch.commit();
}

// ----------------------------------------------------------------------------
// A3: recipe_comments create — blocking gate (BUT-459)
// ----------------------------------------------------------------------------

// ALLOW: a non-blocked, matured, age-compliant user can comment on the recipe
// owner's recipe.
test("recipe_comments: non-blocked user can create a comment", async () => {
  const uid = actor("create-allow");
  await assertSucceeds(
    createStamped(uid, "comments", `recipe_comments/c-create-allow-${RUN}`, validCommentBody(uid))
  );
});

// BUT-1419 DENY: a fresh, unverified account (email_verified false, no matured
// user doc) cannot create a comment even when age-compliant. This is the
// load-bearing deny for the new maturity gate — proves a "register → blast →
// abandon" bot is blocked from comments the same way it is from DMs. The actor
// has NO seeded users/{uid} doc, so isAccountMatured()'s second branch (createdAt
// >= 60min) is also false; the write fails closed.
test("recipe_comments: fresh unverified account cannot create a comment", async () => {
  const uid = actor("fresh");
  await assertFails(
    createStamped(
      uid,
      "comments",
      `recipe_comments/c-fresh-${RUN}`,
      validCommentBody(uid, { recipeOwnerId: uid }),
      { ageCompliant: true, email_verified: false }
    )
  );
});

// BUT-1419 ALLOW: an age-compliant author whose email is verified is matured
// immediately (verified-email bypasses the 60min wait) and can create a comment.
// The allow-with-maturity companion to the fresh-account deny above; without it a
// blanket-deny regression of the maturity gate would pass the deny test silently.
test("recipe_comments: verified-email account can create a comment immediately", async () => {
  const uid = actor("verified");
  await assertSucceeds(
    createStamped(uid, "comments", `recipe_comments/c-verified-${RUN}`, validCommentBody(uid))
  );
});

// DENY: a user who has been blocked by the recipe owner cannot create a
// comment on that recipe (blocking-gate kicks in via recipeOwnerId).
test("recipe_comments: blocked user cannot create a comment on blocker's recipe", async () => {
  const uid = await blockedActor("create");
  await assertFails(
    createStamped(uid, "comments", `recipe_comments/c-create-blocked-${RUN}`, validCommentBody(uid))
  );
});

// C3 (BUT-2057) ALLOW: the blocking gate is keyed on the PRESENCE of
// recipeOwnerId, so a payload that omits it is not gated at all — a blocked
// actor writes successfully. This is knowingly open: a hand-rolled client can
// bypass the gate by omitting the field, and the app's own comment writer
// omits it too whenever its ownership resolver yields nothing (absent resolver,
// resolver throw, or a recipe whose owner it cannot read). Closing it needs the
// rule to get() the recipe document.
test("recipe_comments: blocked user CAN create a comment when recipeOwnerId is absent (gate skipped)", async () => {
  const uid = await blockedActor("create-noowner");
  const body = validCommentBody(uid);
  delete body.recipeOwnerId;
  await assertSucceeds(
    createStamped(uid, "comments", `recipe_comments/c-create-noowner-${RUN}`, body)
  );
});

// ----------------------------------------------------------------------------
// A4: recipe_comments create — imageUrls validator (BUT-1049)
//
// BUT-1049 adds a conditional validator: when present, imageUrls must be a list of size <= 3.
// The author identity check (auth.uid == authorId) is unchanged and must
// still gate every create.
// ----------------------------------------------------------------------------

// ALLOW: author creates a comment with a valid imageUrls list (<= 3 strings).
test("recipe_comments: author can create a comment with <=3 image URLs", async () => {
  const uid = actor("img-ok");
  await assertSucceeds(
    createStamped(
      uid,
      "comments",
      `recipe_comments/c-img-ok-${RUN}`,
      validCommentBody(uid, {
        imageUrls: [
          "https://example.com/a.jpg",
          "https://example.com/b.jpg",
          "https://example.com/c.jpg",
        ],
      })
    )
  );
});

// ALLOW (back-compat): a comment with no imageUrls field still creates — the
// validator only fires when the field is present.
test("recipe_comments: author can create a comment with no imageUrls (back-compat)", async () => {
  const uid = actor("img-absent");
  await assertSucceeds(
    createStamped(uid, "comments", `recipe_comments/c-img-absent-${RUN}`, validCommentBody(uid))
  );
});

// ALLOW: an empty imageUrls list is a valid list of size 0.
test("recipe_comments: author can create a comment with an empty imageUrls list", async () => {
  const uid = actor("img-empty");
  await assertSucceeds(
    createStamped(
      uid,
      "comments",
      `recipe_comments/c-img-empty-${RUN}`,
      validCommentBody(uid, { imageUrls: [] })
    )
  );
});

// DENY: more than 3 image URLs exceeds the size cap.
test("recipe_comments: create with >3 image URLs is denied", async () => {
  const uid = actor("img-toomany");
  await assertFails(
    createStamped(
      uid,
      "comments",
      `recipe_comments/c-img-toomany-${RUN}`,
      validCommentBody(uid, {
        imageUrls: [
          "https://example.com/a.jpg",
          "https://example.com/b.jpg",
          "https://example.com/c.jpg",
          "https://example.com/d.jpg",
        ],
      })
    )
  );
});

// DENY: imageUrls of the wrong type (a string, not a list) is rejected by the
// `is list` guard.
test("recipe_comments: create with non-list imageUrls is denied", async () => {
  const uid = actor("img-wrongtype");
  await assertFails(
    createStamped(
      uid,
      "comments",
      `recipe_comments/c-img-wrongtype-${RUN}`,
      validCommentBody(uid, {
        imageUrls: "https://example.com/a.jpg",
      })
    )
  );
});

// DENY (existing author check still holds): a stranger setting authorId to
// themselves but writing a valid imageUrls list onto another user's recipe
// comment must still be gated by the unchanged auth.uid == authorId check.
// Here the blocked user (who the owner blocked) tries to create a comment with
// images — the impersonation/blocking gate is unaffected by the new validator.
test("recipe_comments: blocked user cannot create an image comment on blocker's recipe", async () => {
  const uid = await blockedActor("img");
  await assertFails(
    createStamped(
      uid,
      "comments",
      `recipe_comments/c-img-blocked-${RUN}`,
      validCommentBody(uid, {
        imageUrls: ["https://example.com/a.jpg"],
      })
    )
  );
});

// DENY (author check): a user cannot create a comment whose authorId is
// someone else's, regardless of a valid imageUrls list.
test("recipe_comments: cannot create an image comment impersonating another author", async () => {
  const uid = actor("img-impersonate");
  await assertFails(
    createStamped(
      uid,
      "comments",
      `recipe_comments/c-img-impersonate-${RUN}`,
      validCommentBody(AUTHOR_UID, {
        imageUrls: ["https://example.com/a.jpg"],
      })
    )
  );
});

// ----------------------------------------------------------------------------
// BUT-2079: recipe_comments create — keys().hasOnly
// ----------------------------------------------------------------------------

/** The map `FirebaseCommentsRepository.addComment` builds, every key present. */
function appCommentBody(authorUid: string): Record<string, unknown> {
  return {
    recipeId: "recipe-1",
    authorId: authorUid,
    authorDisplayName: "Testperson",
    text: "ser gott ut!",
    parentCommentId: null,
    createdAt: serverTimestamp(),
    updatedAt: serverTimestamp(),
    isDeleted: false,
    likesCount: 0,
    replyCount: 0,
    sharedWithUserIds: [SHARED_UID],
    recipeOwnerId: OWNER_UID,
    imageUrls: ["https://example.com/a.jpg"],
  };
}

// ALLOW: the real write — the comment plus the rate_limits stamp keyed on the
// comment id, in one batch, as addComment commits it. A per-run author,
// because the stamp arms the 5-second limit for whoever wrote it.
test("recipe_comments: the app's full create batch (comment + rate_limits) is allowed", async () => {
  const uid = `batch-author-${RUN}`;
  const commentId = `c-app-batch-${RUN}`;
  const ctx = env.authenticatedContext(uid, AGE_OK_MATURED);
  const db = ctx.firestore();
  const batch = db.batch();
  batch.set(db.doc(`recipe_comments/${commentId}`), appCommentBody(uid));
  batch.set(
    db.doc(`users/${uid}/rate_limits/comments`),
    {
      lastWrite: serverTimestamp(),
      expireAt: new Date(Date.now() + 2 * 24 * 60 * 60 * 1000),
      lastDocId: commentId,
    },
    { merge: true }
  );
  await assertSucceeds(batch.commit());
});

// DENY: the same body plus one key the writer never sends.
test("recipe_comments: create carrying an undeclared field is denied", async () => {
  const uid = actor("extra");
  await assertFails(
    createStamped(uid, "comments", `recipe_comments/c-extra-${RUN}`, {
      ...appCommentBody(uid),
      featured: true,
    })
  );
});

// ALLOW twin of the deny above: the same stamped create and body, without the
// extra key.
test("recipe_comments: the app's comment body without the undeclared key is allowed", async () => {
  const uid = actor("app-body");
  await assertSucceeds(
    createStamped(uid, "comments", `recipe_comments/c-app-body-${RUN}`, appCommentBody(uid))
  );
});

// ----------------------------------------------------------------------------
// A3: recipe_ratings create — blocking gate (BUT-459)
// ----------------------------------------------------------------------------

test("recipe_ratings: non-blocked user can rate a recipe", async () => {
  const uid = actor("rate-allow");
  await assertSucceeds(
    createStamped(uid, "recipe_ratings", `recipe_ratings/recipe-1_${uid}`, validRatingBody(uid))
  );
});

test("recipe_ratings: blocked user cannot rate the blocker's recipe", async () => {
  const uid = await blockedActor("rate");
  await assertFails(
    createStamped(uid, "recipe_ratings", `recipe_ratings/recipe-1_${uid}`, validRatingBody(uid))
  );
});

// R3 (BUT-2057) ALLOW: same field-presence property as C3 on the ratings
// create limb — omit recipeOwnerId and the gate does not run, so a blocked
// rater succeeds. Knowingly open against a hand-rolled client.
test("recipe_ratings: blocked user CAN rate when recipeOwnerId is absent (gate skipped)", async () => {
  const uid = await blockedActor("rate-noowner");
  const body = validRatingBody(uid);
  delete body.recipeOwnerId;
  await assertSucceeds(
    createStamped(uid, "recipe_ratings", `recipe_ratings/recipe-1_${uid}`, body)
  );
});

// ----------------------------------------------------------------------------
// A3: user_notifications create — blocking gate (BUT-459)
// ----------------------------------------------------------------------------

test("user_notifications: non-blocked friend can send a cross-user notification", async () => {
  const ctx = env.authenticatedContext(AUTHOR_UID);
  await assertSucceeds(
    ctx
      .firestore()
      .doc(`user_notifications/n-allow-${RUN}`)
      .set(validNotificationBody(AUTHOR_UID, OWNER_UID))
  );
});

test("user_notifications: blocked friend cannot notify the blocker", async () => {
  const ctx = env.authenticatedContext(BLOCKED_UID);
  await assertFails(
    ctx
      .firestore()
      .doc(`user_notifications/n-blocked`)
      .set(validNotificationBody(BLOCKED_UID, OWNER_UID))
  );
});

// regression: self-notifications still work (system events). Self-notify
// is an explicit branch in the rule that bypasses both the friendship
// gate and the new blocking gate.
test("user_notifications: self-notification still allowed", async () => {
  const ctx = env.authenticatedContext(AUTHOR_UID);
  await assertSucceeds(
    ctx
      .firestore()
      .doc(`user_notifications/n-self-${RUN}`)
      .set(validNotificationBody(AUTHOR_UID, AUTHOR_UID))
  );
});

// ----------------------------------------------------------------------------
// BUT-2799: user_notifications inverted friendship check, guest gate, bounds
// ----------------------------------------------------------------------------

test("BUT-2799 EXPLOIT CLOSED: stranger who self-inserted victim into OWN friends list cannot notify victim", async () => {
  const attacker = `un-attacker-${RUN}`;
  const victim = `un-victim-${RUN}`;
  // Attacker writes their own friends subcollection (allowed by owner rule).
  await assertSucceeds(
    env
      .authenticatedContext(attacker)
      .firestore()
      .doc(`users/${attacker}/friends/${victim}`)
      .set({ addedAt: new Date() })
  );
  // Without users/{victim}/friends/{attacker}, notification create must DENY.
  await assertFails(
    env
      .authenticatedContext(attacker)
      .firestore()
      .doc(`user_notifications/n-spoof-${RUN}`)
      .set(validNotificationBody(attacker, victim))
  );
});

test("BUT-2799: notification allowed once recipient holds sender in recipient's friends list", async () => {
  const sender = `un-sender-${RUN}`;
  const recipient = `un-recip-${RUN}`;
  await env.withSecurityRulesDisabled(async (ctx) => {
    await ctx
      .firestore()
      .doc(`users/${recipient}/friends/${sender}`)
      .set({ addedAt: new Date() });
  });
  await assertSucceeds(
    env
      .authenticatedContext(sender)
      .firestore()
      .doc(`user_notifications/n-legit-${RUN}`)
      .set(validNotificationBody(sender, recipient, { isRead: false, data: { recipeId: "r1" } }))
  );
});

test("BUT-2799: anonymous guest cannot create notifications (even to self or friend)", async () => {
  const guest = `un-guest-${RUN}`;
  await env.withSecurityRulesDisabled(async (ctx) => {
    await ctx
      .firestore()
      .doc(`users/${OWNER_UID}/friends/${guest}`)
      .set({ addedAt: new Date() });
  });
  const guestCtx = env.authenticatedContext(guest, {
    firebase: { sign_in_provider: "anonymous", identities: {} },
  });
  await assertFails(
    guestCtx
      .firestore()
      .doc(`user_notifications/n-guest-friend-${RUN}`)
      .set(validNotificationBody(guest, OWNER_UID))
  );
  await assertFails(
    guestCtx
      .firestore()
      .doc(`user_notifications/n-guest-self-${RUN}`)
      .set(validNotificationBody(guest, guest))
  );
});

test("BUT-2799: notification field validation denies oversized text, extra keys, and pre-read state", async () => {
  const ctx = env.authenticatedContext(AUTHOR_UID);
  const db = ctx.firestore();
  await assertFails(
    db
      .doc(`user_notifications/n-long-title-${RUN}`)
      .set(validNotificationBody(AUTHOR_UID, OWNER_UID, { title: "a".repeat(201) }))
  );
  await assertFails(
    db
      .doc(`user_notifications/n-long-body-${RUN}`)
      .set(validNotificationBody(AUTHOR_UID, OWNER_UID, { body: "b".repeat(1001) }))
  );
  await assertFails(
    db
      .doc(`user_notifications/n-extra-key-${RUN}`)
      .set(validNotificationBody(AUTHOR_UID, OWNER_UID, { injected: true }))
  );
  await assertFails(
    db
      .doc(`user_notifications/n-preread-${RUN}`)
      .set(validNotificationBody(AUTHOR_UID, OWNER_UID, { isRead: true }))
  );
});

test("BUT-2799: recipient can mark own notification read, but cannot reassign userId or senderId", async () => {
  const id = `n-upd-${RUN}`;
  await env.withSecurityRulesDisabled(async (ctx) => {
    await ctx.firestore().doc(`user_notifications/${id}`).set({
      userId: OWNER_UID,
      senderId: AUTHOR_UID,
      type: "comment",
      title: "Ny kommentar",
      body: "Hej",
      isRead: false,
      createdAt: new Date(),
    });
  });
  const ownerDb = env.authenticatedContext(OWNER_UID).firestore();
  await assertSucceeds(
    ownerDb.doc(`user_notifications/${id}`).update({ isRead: true, readAt: serverTimestamp() })
  );
  await assertFails(
    ownerDb.doc(`user_notifications/${id}`).update({ userId: STRANGER_UID })
  );
  await assertFails(
    ownerDb.doc(`user_notifications/${id}`).update({ senderId: STRANGER_UID })
  );
});

// ----------------------------------------------------------------------------
// BUT-2799: recipe_comments counter locking (likesCount and replyCount)
// ----------------------------------------------------------------------------

test("BUT-2799: likesCount +1/-1 allowed only atomically with caller's likes/{uid} doc", async () => {
  const id = `c-likes-atomic-${RUN}`;
  await seedComment(id, validCommentBody(AUTHOR_UID, { likesCount: 0 }));

  const sharedDb = env.authenticatedContext(SHARED_UID).firestore();
  // Standalone increment without creating likes/{uid} is DENIED.
  await assertFails(sharedDb.doc(`recipe_comments/${id}`).update({ likesCount: increment(1) }));
  // Arbitrary jump is DENIED.
  await assertFails(sharedDb.doc(`recipe_comments/${id}`).update({ likesCount: 99 }));
  // Updating both counters at once is DENIED.
  await assertFails(
    sharedDb.doc(`recipe_comments/${id}`).update({ likesCount: 1, replyCount: 1 })
  );

  // Atomic like batch (create likes/{uid} + likesCount +1) is ALLOWED.
  const likeBatch = sharedDb.batch();
  likeBatch.set(sharedDb.doc(`recipe_comments/${id}/likes/${SHARED_UID}`), {
    userId: SHARED_UID,
    likedAt: serverTimestamp(),
  });
  likeBatch.update(sharedDb.doc(`recipe_comments/${id}`), { likesCount: increment(1) });
  await assertSucceeds(likeBatch.commit());

  // Standalone decrement without deleting likes/{uid} is DENIED.
  await assertFails(sharedDb.doc(`recipe_comments/${id}`).update({ likesCount: increment(-1) }));

  // Atomic unlike batch (delete likes/{uid} + likesCount -1) is ALLOWED.
  const unlikeBatch = sharedDb.batch();
  unlikeBatch.delete(sharedDb.doc(`recipe_comments/${id}/likes/${SHARED_UID}`));
  unlikeBatch.update(sharedDb.doc(`recipe_comments/${id}`), { likesCount: increment(-1) });
  await assertSucceeds(unlikeBatch.commit());
});

test("BUT-2799: stranger, guest, and blocked user cannot inflate likesCount", async () => {
  const id = `c-likes-deny-${RUN}`;
  await seedComment(id, validCommentBody(AUTHOR_UID, {
    likesCount: 0,
    sharedWithUserIds: [SHARED_UID, BLOCKED_UID, `guest-liker-${RUN}`],
  }));

  // Stranger (cannot read comment) is DENIED even with atomic likes doc.
  const strangerDb = env.authenticatedContext(STRANGER_UID).firestore();
  const b1 = strangerDb.batch();
  b1.set(strangerDb.doc(`recipe_comments/${id}/likes/${STRANGER_UID}`), {
    userId: STRANGER_UID,
    likedAt: serverTimestamp(),
  });
  b1.update(strangerDb.doc(`recipe_comments/${id}`), { likesCount: increment(1) });
  await assertFails(b1.commit());

  // Guest is DENIED even when listed in sharedWithUserIds.
  const guestUid = `guest-liker-${RUN}`;
  const guestDb = env
    .authenticatedContext(guestUid, {
      firebase: { sign_in_provider: "anonymous", identities: {} },
    })
    .firestore();
  const b2 = guestDb.batch();
  b2.set(guestDb.doc(`recipe_comments/${id}/likes/${guestUid}`), {
    userId: guestUid,
    likedAt: serverTimestamp(),
  });
  b2.update(guestDb.doc(`recipe_comments/${id}`), { likesCount: increment(1) });
  await assertFails(b2.commit());

  // Blocked user (blocked by OWNER_UID) is DENIED from liking (+1).
  const blockedDb = env.authenticatedContext(BLOCKED_UID).firestore();
  const b3 = blockedDb.batch();
  b3.set(blockedDb.doc(`recipe_comments/${id}/likes/${BLOCKED_UID}`), {
    userId: BLOCKED_UID,
    likedAt: serverTimestamp(),
  });
  b3.update(blockedDb.doc(`recipe_comments/${id}`), { likesCount: increment(1) });
  await assertFails(b3.commit());
});

test("BUT-2799: replyCount +1 requires stamped reply batch, maturity, age and non-blocked; -1 allowed for readable non-guest", async () => {
  const parentId = `c-reply-parent-${RUN}`;
  const replyAuthor = actor("reply-ok");
  await seedComment(parentId, validCommentBody(AUTHOR_UID, {
    replyCount: 0,
    sharedWithUserIds: [replyAuthor, BLOCKED_UID],
  }));

  const db = env.authenticatedContext(replyAuthor, AGE_OK_MATURED).firestore();
  // Unstamped standalone replyCount +1 is DENIED.
  await assertFails(db.doc(`recipe_comments/${parentId}`).update({ replyCount: increment(1) }));
  // Arbitrary jump (+5) is DENIED.
  await assertFails(db.doc(`recipe_comments/${parentId}`).update({ replyCount: 5 }));

  // Full reply batch (reply doc + comments rate_limits stamp + parent replyCount +1) is ALLOWED.
  const replyId = `c-reply-child-${RUN}`;
  const batch = db.batch();
  batch.set(
    db.doc(`recipe_comments/${replyId}`),
    validCommentBody(replyAuthor, { parentCommentId: parentId })
  );
  batch.set(
    db.doc(`users/${replyAuthor}/rate_limits/comments`),
    {
      lastWrite: serverTimestamp(),
      expireAt: new Date(Date.now() + 2 * DAY_MS),
      lastDocId: replyId,
    },
    { merge: true }
  );
  batch.update(db.doc(`recipe_comments/${parentId}`), { replyCount: increment(1) });
  await assertSucceeds(batch.commit());

  // Decrement by 1 when deleting a reply is ALLOWED.
  const delBatch = db.batch();
  delBatch.delete(db.doc(`recipe_comments/${replyId}`));
  delBatch.update(db.doc(`recipe_comments/${parentId}`), { replyCount: increment(-1) });
  await assertSucceeds(delBatch.commit());

  // Stranger cannot decrement or increment replyCount.
  const strangerDb = env.authenticatedContext(STRANGER_UID, AGE_OK_MATURED).firestore();
  await assertFails(strangerDb.doc(`recipe_comments/${parentId}`).update({ replyCount: 1 }));
});

// ----------------------------------------------------------------------------
// BUT-2115: recipe_comments update — emoji reactions
//
// The client toggles one key per tap with a dotted
// `reactions.<key>: arrayUnion/arrayRemove([uid])` inside a transaction
// (comment_reactions_system.dart). Each deny below has an allow twin that
// differs in the one fact named in its title.
// ----------------------------------------------------------------------------

const AGE_OK = { ageCompliant: true };
const NO_AGE_CLAIM = { email_verified: true };

function rid(tag: string): string {
  return `c-react-${tag}-${RUN}`;
}

async function seedReactionComment(
  tag: string,
  extra: Record<string, unknown> = {}
): Promise<string> {
  const id = rid(tag);
  await seedComment(id, validCommentBody(AUTHOR_UID, extra));
  return id;
}

async function blockedBy(blocker: string, tag: string): Promise<string> {
  const uid = `rc-react-blocked-${tag}-${RUN}`;
  await env.withSecurityRulesDisabled(async (ctx) => {
    await ctx.firestore().doc(`blocks/${blocker}_${uid}`).set({
      blockerId: blocker,
      blockedId: uid,
      blockedAt: new Date().toISOString(),
    });
  });
  return uid;
}

function react(
  uid: string,
  commentId: string,
  data: Record<string, unknown>,
  claims: Record<string, unknown> = AGE_OK
): Promise<void> {
  return env
    .authenticatedContext(uid, claims)
    .firestore()
    .doc(`recipe_comments/${commentId}`)
    .update(data);
}

function others(prefix: string, n: number): string[] {
  return Array.from({ length: n }, (_, i) => `${prefix}-${i}`);
}

// RED on main before BUT-2115: the app's own write was refused.
test("reactions: recipe owner adds a heart (the app's dotted arrayUnion)", async () => {
  const id = await seedReactionComment("owner");
  await assertSucceeds(react(OWNER_UID, id, { "reactions.heart": arrayUnion(OWNER_UID) }));
});

test("reactions: shared recipient adds a heart", async () => {
  const id = await seedReactionComment("shared");
  await assertSucceeds(react(SHARED_UID, id, { "reactions.heart": arrayUnion(SHARED_UID) }));
});

test("reactions: comment author adds a heart", async () => {
  const id = await seedReactionComment("author");
  await assertSucceeds(react(AUTHOR_UID, id, { "reactions.heart": arrayUnion(AUTHOR_UID) }));
});

test("reactions: a stranger who cannot read the comment cannot add", async () => {
  const id = await seedReactionComment("stranger");
  await assertFails(react(STRANGER_UID, id, { "reactions.heart": arrayUnion(STRANGER_UID) }));
});

test("reactions: a stranger cannot remove even their own uid", async () => {
  const id = await seedReactionComment("stranger-rm", { reactions: { heart: [STRANGER_UID] } });
  await assertFails(react(STRANGER_UID, id, { "reactions.heart": arrayRemove(STRANGER_UID) }));
});

test("reactions: removing your own uid is allowed", async () => {
  const id = await seedReactionComment("rm-own", { reactions: { heart: [OWNER_UID, SHARED_UID] } });
  await assertSucceeds(react(OWNER_UID, id, { "reactions.heart": arrayRemove(OWNER_UID) }));
});

test("reactions: adding someone else's uid is denied", async () => {
  const id = await seedReactionComment("add-other");
  await assertFails(react(OWNER_UID, id, { "reactions.heart": arrayUnion(SHARED_UID) }));
});

test("reactions: removing someone else's uid is denied", async () => {
  const id = await seedReactionComment("rm-other", { reactions: { heart: [OWNER_UID, SHARED_UID] } });
  await assertFails(react(OWNER_UID, id, { "reactions.heart": arrayRemove(SHARED_UID) }));
});

// Each key's check is written out by hand in the rules, so each key gets its
// own deny and its single-variable allow twin.
for (const key of ["thumbs_up", "heart", "fire", "laughing", "yum", "thinking"]) {
  test(`reactions: adding someone else's uid on ${key} is denied`, async () => {
    const id = await seedReactionComment(`add-other-${key}`);
    await assertFails(react(OWNER_UID, id, { [`reactions.${key}`]: arrayUnion(SHARED_UID) }));
  });

  test(`reactions: adding your own uid on ${key} is allowed (control)`, async () => {
    const id = await seedReactionComment(`add-own-${key}`);
    await assertSucceeds(react(OWNER_UID, id, { [`reactions.${key}`]: arrayUnion(OWNER_UID) }));
  });
}

// Duplicates: the app shows a list's length as the count.
test("reactions: duplicating someone else's uid is denied", async () => {
  const id = await seedReactionComment("dup-other", { reactions: { heart: [SHARED_UID] } });
  await assertFails(react(OWNER_UID, id, { "reactions.heart": [SHARED_UID, SHARED_UID] }));
});

test("reactions: adding your own uid several times is denied", async () => {
  const id = await seedReactionComment("dup-own", { reactions: { heart: [SHARED_UID] } });
  await assertFails(
    react(OWNER_UID, id, { "reactions.heart": [SHARED_UID, OWNER_UID, OWNER_UID] })
  );
});

test("reactions: adding your own uid once as a whole list is allowed (control)", async () => {
  const id = await seedReactionComment("dup-ctl", { reactions: { heart: [SHARED_UID] } });
  await assertSucceeds(react(OWNER_UID, id, { "reactions.heart": [SHARED_UID, OWNER_UID] }));
});

test("reactions: removing yourself while duplicating another uid is denied", async () => {
  const id = await seedReactionComment("dup-rm", { reactions: { heart: [OWNER_UID, SHARED_UID] } });
  await assertFails(react(OWNER_UID, id, { "reactions.heart": [SHARED_UID, SHARED_UID] }));
});

test("reactions: a key outside the six is denied", async () => {
  const id = await seedReactionComment("unknown-key");
  await assertFails(react(OWNER_UID, id, { "reactions.clap": arrayUnion(OWNER_UID) }));
});

test("reactions: a write mixing reactions and text is denied", async () => {
  const id = await seedReactionComment("mixed");
  await assertFails(
    react(AUTHOR_UID, id, { "reactions.heart": arrayUnion(AUTHOR_UID), text: "ändrad" })
  );
});

test("reactions: deleting a key list that holds others' uids is denied", async () => {
  const id = await seedReactionComment("del-key-others", { reactions: { heart: [OWNER_UID, SHARED_UID] } });
  await assertFails(react(OWNER_UID, id, { "reactions.heart": deleteField() }));
});

test("reactions: deleting a key list that holds only your uid is allowed", async () => {
  const id = await seedReactionComment("del-key-own", { reactions: { heart: [OWNER_UID] } });
  await assertSucceeds(react(OWNER_UID, id, { "reactions.heart": deleteField() }));
});

// The allow twin also fills the other five keys to 499, the largest map a
// request evaluates, so it doubles as the expression-budget check.
test("reactions: an add that reaches 500 in one list is allowed", async () => {
  const full: Record<string, string[]> = {};
  for (const k of ["thumbs_up", "heart", "fire", "laughing", "yum", "thinking"]) {
    full[k] = others(`u-${k}`, 499);
  }
  const id = await seedReactionComment("at-cap", { reactions: full });
  await assertSucceeds(react(OWNER_UID, id, { "reactions.heart": arrayUnion(OWNER_UID) }));
});

test("reactions: an add that makes a list 501 is denied", async () => {
  const id = await seedReactionComment("over-cap", { reactions: { heart: others("u-heart", 500) } });
  await assertFails(react(OWNER_UID, id, { "reactions.heart": arrayUnion(OWNER_UID) }));
});

test("reactions: blocked by the recipe owner — add denied", async () => {
  const uid = await blockedBy(OWNER_UID, "owner-add");
  const id = await seedReactionComment("blk-owner-add", { sharedWithUserIds: [uid] });
  await assertFails(react(uid, id, { "reactions.heart": arrayUnion(uid) }));
});

test("reactions: blocked by the recipe owner — remove allowed", async () => {
  const uid = await blockedBy(OWNER_UID, "owner-rm");
  const id = await seedReactionComment("blk-owner-rm", {
    sharedWithUserIds: [uid],
    reactions: { heart: [uid] },
  });
  await assertSucceeds(react(uid, id, { "reactions.heart": arrayRemove(uid) }));
});

test("reactions: blocked by the recipe owner, no recipeOwnerId on the comment — add allowed", async () => {
  const uid = await blockedBy(OWNER_UID, "owner-noowner");
  const id = rid("blk-owner-noowner");
  const body = validCommentBody(AUTHOR_UID, { sharedWithUserIds: [uid] });
  delete body.recipeOwnerId;
  await seedComment(id, body);
  await assertSucceeds(react(uid, id, { "reactions.heart": arrayUnion(uid) }));
});

test("reactions: blocked by the comment author — add denied", async () => {
  const uid = await blockedBy(AUTHOR_UID, "author-add");
  const id = await seedReactionComment("blk-author-add", { sharedWithUserIds: [uid] });
  await assertFails(react(uid, id, { "reactions.heart": arrayUnion(uid) }));
});

test("reactions: no ageCompliant claim — add denied", async () => {
  const id = await seedReactionComment("noage-add");
  await assertFails(react(OWNER_UID, id, { "reactions.heart": arrayUnion(OWNER_UID) }, NO_AGE_CLAIM));
});

test("reactions: no ageCompliant claim — remove allowed", async () => {
  const id = await seedReactionComment("noage-rm", { reactions: { heart: [OWNER_UID] } });
  await assertSucceeds(react(OWNER_UID, id, { "reactions.heart": arrayRemove(OWNER_UID) }, NO_AGE_CLAIM));
});

test("reactions: soft-deleted comment — add denied", async () => {
  const id = await seedReactionComment("deleted-add", { isDeleted: true });
  await assertFails(react(OWNER_UID, id, { "reactions.heart": arrayUnion(OWNER_UID) }));
});

test("reactions: soft-deleted comment — remove allowed", async () => {
  const id = await seedReactionComment("deleted-rm", { isDeleted: true, reactions: { heart: [OWNER_UID] } });
  await assertSucceeds(react(OWNER_UID, id, { "reactions.heart": arrayRemove(OWNER_UID) }));
});

test("reactions: the first reaction on a comment with no reactions map is allowed", async () => {
  const id = await seedReactionComment("first");
  await assertSucceeds(react(SHARED_UID, id, { "reactions.yum": arrayUnion(SHARED_UID) }));
});

test("reactions: blocked by the comment author — remove allowed", async () => {
  const uid = await blockedBy(AUTHOR_UID, "author-rm");
  const id = await seedReactionComment("blk-author-rm", {
    sharedWithUserIds: [uid],
    reactions: { thinking: [uid] },
  });
  await assertSucceeds(react(uid, id, { "reactions.thinking": arrayRemove(uid) }));
});

// Expression budget: a remove is evaluated by both update limbs against one
// 1000-expression budget per request.
test("reactions: a shared recipient removes their uid from the last key", async () => {
  const id = await seedReactionComment("rm-last-key", { reactions: { thinking: [SHARED_UID] } });
  await assertSucceeds(react(SHARED_UID, id, { "reactions.thinking": arrayRemove(SHARED_UID) }));
});

// Expression budget, worst case: every key changed, every list at the cap,
// and the longest canReadComment() path. The app writes one key at a time;
// one more shape check in the remove limb turns this red.
test("reactions: removing your uid from all six full keys in one write is allowed", async () => {
  const full: Record<string, string[]> = {};
  const update: Record<string, unknown> = {};
  for (const k of ["thumbs_up", "heart", "fire", "laughing", "yum", "thinking"]) {
    full[k] = [...others(`u-${k}`, 499), SHARED_UID];
    update[`reactions.${k}`] = arrayRemove(SHARED_UID);
  }
  const id = await seedReactionComment("rm-all-six", { reactions: full });
  await assertSucceeds(react(SHARED_UID, id, update));
});

// The write toggleCommentReaction commits: read inside the transaction, then
// arrayUnion if the uid is absent and arrayRemove if present.
async function appToggle(uid: string, commentId: string, key: string): Promise<void> {
  const db = env.authenticatedContext(uid, AGE_OK).firestore();
  const ref = db.doc(`recipe_comments/${commentId}`);
  await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    const list = ((snap.data()?.reactions ?? {})[key] ?? []) as string[];
    tx.update(ref, {
      [`reactions.${key}`]: list.includes(uid) ? arrayRemove(uid) : arrayUnion(uid),
    });
  });
}

test("reactions: the app's transaction toggles a reaction on and off", async () => {
  const id = await seedReactionComment("txn", { reactions: { fire: [AUTHOR_UID] } });
  await assertSucceeds(appToggle(SHARED_UID, id, "fire"));
  await assertSucceeds(appToggle(SHARED_UID, id, "fire"));
  await env.withSecurityRulesDisabled(async (ctx) => {
    const snap = await ctx.firestore().doc(`recipe_comments/${id}`).get();
    if (JSON.stringify(snap.data()?.reactions) !== JSON.stringify({ fire: [AUTHOR_UID] })) {
      throw new Error(`toggle did not round-trip: ${JSON.stringify(snap.data()?.reactions)}`);
    }
  });
});

async function run(): Promise<void> {
  console.log("recipe_comments + ratings + notifications rules tests");
  console.log("(BUT-458 / BUT-459)");
  console.log("=====================================================\n");
  await setup();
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
  await teardown();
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

