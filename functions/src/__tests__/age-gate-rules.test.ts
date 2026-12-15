/**
 * Firestore rules tests for the BUT-1386 (ADR-0002) server-authoritative
 * age gate.
 *
 * WHAT CHANGED vs the old self-declared birthYear contract:
 *   1. NEW helper `isAgeCompliant()` = authed AND custom claim
 *      `request.auth.token.ageCompliant == true`. Fails CLOSED — a missing
 *      or false claim (or a stale token issued before the claim was set)
 *      denies. The `verifySignupAge` Cloud Function is the sole writer of
 *      the claim and of `birthYear`.
 *   2. `birthYear` is now CF-ONLY-written. Clients may no longer create or
 *      mutate it on either of its two homes:
 *        - users/{uid}/settings/{settingId}: create requires birthYear ABSENT;
 *          update requires birthYear UNCHANGED vs existing.
 *        - users/{uid} profile doc: same create-absent / update-unchanged split;
 *          delete stays owner-only.
 *      (The old "create REQUIRES a valid birthYear" contract is GONE.)
 *   3. The four UGC create paths now also require `&& isAgeCompliant()`:
 *      recipe_comments, messages, social_requests, recipe_ratings.
 *
 * recipe_comments, social_requests and recipe_ratings creates are also refused
 * unless the same batch stamps `users/{uid}/rate_limits/{type}` keyed on the
 * created document's id (`rateLimitStamped`); messages carry no such guard.
 *
 * The rules-unit-testing lib seeds custom claims via the second arg of
 * `env.authenticatedContext(uid, { ageCompliant: true })`.
 *
 * Prerequisite: Firestore emulator must be running locally
 *   (`firebase emulators:start --only firestore`).
 *
 * Run with: npx ts-node src/__tests__/age-gate-rules.test.ts
 */

import * as fs from "fs";
import * as http from "http";
import * as path from "path";
import {
  initializeTestEnvironment,
  RulesTestEnvironment,
  assertFails,
  assertSucceeds,
} from "@firebase/rules-unit-testing";
import { deleteField, serverTimestamp } from "firebase/firestore";

const PROJECT_ID = "butlery-age-gate-test";
const RULES_PATH = path.resolve(__dirname, "../../../firestore.rules");

const USER_UID = "user-a";
const OTHER_UID = "user-b";

// Per-run path suffix. The emulator persists documents across separate
// `npm run` invocations (env.cleanup() only closes clients), so a create-allow
// against a FIXED doc id becomes an UPDATE on the 2nd+ run and can fail for the
// wrong reason. A fixed literal (NOT Date.now()) keeps the run reproducible; the
// namespace is also DELETEd in setup() so re-runs start clean either way.
// (See firestore-rules-tester knowledge file, 2026-06-03 + 2026-06-27 entries.)
const RUN = "but1386";

// Custom-claim presets. `ageCompliant:true` is the gate; `email_verified:true`
// additionally satisfies isAccountMatured() (anti-spam cooldown) for the
// messages + social_requests paths, isolating isAgeCompliant() as the variable.
const AGE_OK = { ageCompliant: true };
const AGE_OK_MATURED = { ageCompliant: true, email_verified: true };
const AGE_FALSE_MATURED = { ageCompliant: false, email_verified: true };
const MATURED_ONLY = { email_verified: true };

let env: RulesTestEnvironment;

function clearFirestore(): Promise<void> {
  return new Promise((resolve, reject) => {
    const req = http.request(
      {
        host: "127.0.0.1",
        port: 8080,
        method: "DELETE",
        path: `/emulator/v1/projects/${PROJECT_ID}/databases/(default)/documents`,
      },
      (res) => {
        res.on("data", () => undefined);
        res.on("end", resolve);
      }
    );
    req.on("error", reject);
    req.end();
  });
}

async function setup(): Promise<void> {
  const rules = fs.readFileSync(RULES_PATH, "utf8");
  env = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: { rules, host: "127.0.0.1", port: 8080 },
  });
  await clearFirestore();
}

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

function commentBody(authorUid: string): Record<string, unknown> {
  return {
    recipeId: "recipe-1",
    authorId: authorUid,
    text: "ser gott ut!",
    createdAt: serverTimestamp(),
  };
}

function messageBody(senderUid: string): Record<string, unknown> {
  return {
    senderId: senderUid,
    conversationId: "conv-1",
    content: "Hej!",
    sentAt: serverTimestamp(),
  };
}

function socialRequestBody(
  fromUid: string,
  toUid: string
): Record<string, unknown> {
  return {
    type: "friend_request",
    fromUserId: fromUid,
    toUserId: toUid,
    status: "pending",
    sentAt: serverTimestamp(),
  };
}

function ratingBody(raterUid: string): Record<string, unknown> {
  return {
    recipeId: "recipe-1",
    userId: raterUid,
    rating: 5,
    createdAt: serverTimestamp(),
  };
}

async function seedDoc(
  docPath: string,
  body: Record<string, unknown>
): Promise<void> {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await ctx.firestore().doc(docPath).set(body);
  });
}

const DAY_MS = 24 * 60 * 60 * 1000;

/**
 * Creates [docPath] as [uid] together with the `users/{uid}/rate_limits/{type}`
 * stamp keyed on the document's id, in one batch, the way the app writes it.
 */
function createStamped(
  uid: string,
  claims: Record<string, unknown> | undefined,
  type: string,
  docPath: string,
  body: Record<string, unknown>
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

// ============================================================================
// SETTINGS — users/{uid}/settings/{settingId} birthYear immutability
// (7 assertions across 7 tests)
//
// birthYear is CF-only-written. Client CREATE must omit it; client UPDATE must
// leave it exactly as-is (add/change/remove all denied). All OTHER settings
// edits remain freely writable by the owner.
// ============================================================================

// S1: create WITHOUT birthYear -> allowed (owner).
test(
  "settings: owner can create preferences WITHOUT birthYear",
  async () => {
    const ctx = env.authenticatedContext(USER_UID);
    await assertSucceeds(
      ctx
        .firestore()
        .doc(`users/${USER_UID}/settings/s-create-ok-${RUN}`)
        .set({ notificationsEnabled: true, hasCompletedOnboarding: true })
    );
  }
);

// S2: create WITH birthYear from the client -> DENIED (CF-only field).
test(
  "settings: owner CANNOT create preferences carrying birthYear",
  async () => {
    const ctx = env.authenticatedContext(USER_UID);
    await assertFails(
      ctx
        .firestore()
        .doc(`users/${USER_UID}/settings/s-create-bday-${RUN}`)
        .set({
          notificationsEnabled: true,
          birthYear: new Date().getFullYear() - 30,
        })
    );
  }
);

// S3: update OTHER fields while birthYear stays ABSENT -> allowed.
test(
  "settings: owner can edit other fields while birthYear stays absent",
  async () => {
    const docPath = `users/${USER_UID}/settings/s-upd-nobday-${RUN}`;
    await seedDoc(docPath, {
      notificationsEnabled: true,
      hasCompletedOnboarding: false,
    });
    const ctx = env.authenticatedContext(USER_UID);
    await assertSucceeds(
      ctx
        .firestore()
        .doc(docPath)
        .set({ notificationsEnabled: false }, { merge: true })
    );
  }
);

// S4: update that ADDS birthYear (absent -> present) -> DENIED.
test(
  "settings: owner CANNOT add birthYear via update",
  async () => {
    const docPath = `users/${USER_UID}/settings/s-upd-addbday-${RUN}`;
    await seedDoc(docPath, { notificationsEnabled: true });
    const ctx = env.authenticatedContext(USER_UID);
    await assertFails(
      ctx
        .firestore()
        .doc(docPath)
        .set(
          { birthYear: new Date().getFullYear() - 20 },
          { merge: true }
        )
    );
  }
);

// S5: update that CHANGES an existing (CF-set) birthYear -> DENIED.
test(
  "settings: owner CANNOT change an existing CF-set birthYear",
  async () => {
    const docPath = `users/${USER_UID}/settings/s-upd-chgbday-${RUN}`;
    await seedDoc(docPath, {
      notificationsEnabled: true,
      birthYear: 1990,
    });
    const ctx = env.authenticatedContext(USER_UID);
    await assertFails(
      ctx.firestore().doc(docPath).set({ birthYear: 1991 }, { merge: true })
    );
  }
);

// S6: update OTHER fields while a CF-set birthYear is PRESERVED -> allowed.
//     Proves the immutability clause permits unrelated edits when the field is
//     present and unchanged (not just when it is absent).
test(
  "settings: owner can edit other fields while CF-set birthYear is preserved",
  async () => {
    const docPath = `users/${USER_UID}/settings/s-upd-keepbday-${RUN}`;
    await seedDoc(docPath, {
      notificationsEnabled: true,
      birthYear: 1990,
    });
    const ctx = env.authenticatedContext(USER_UID);
    await assertSucceeds(
      ctx
        .firestore()
        .doc(docPath)
        .set({ notificationsEnabled: false }, { merge: true })
    );
  }
);

// S7: a different user cannot write your settings at all (isOwner gate).
test(
  "settings: cross-user write to another user's settings is denied",
  async () => {
    const ctx = env.authenticatedContext(OTHER_UID);
    await assertFails(
      ctx
        .firestore()
        .doc(`users/${USER_UID}/settings/s-cross-${RUN}`)
        .set({ notificationsEnabled: true })
    );
  }
);

// ============================================================================
// SETTINGS — saved weekly rules, `recurringDayRules` (BUT-2490)
//
// A list of at most 14 rows.
// ============================================================================

function dayRule(weekday: number, meal: string): Record<string, unknown> {
  return {
    id: `${weekday}-${meal}`,
    weekday,
    meal,
    kind: "quick",
    value: "",
    quick: true,
    paused: false,
  };
}

function dayRules(count: number): Record<string, unknown>[] {
  const rows: Record<string, unknown>[] = [];
  for (let i = 0; i < count; i++) {
    rows.push(dayRule((i % 7) + 1, i < 7 ? "middag" : "lunch"));
  }
  return rows;
}

test(
  "settings: owner can save 14 recurring day rules (the app's write)",
  async () => {
    const docPath = `users/${USER_UID}/settings/s-rules-14-${RUN}`;
    await seedDoc(docPath, { notificationsEnabled: true });
    const ctx = env.authenticatedContext(USER_UID);
    await assertSucceeds(
      ctx
        .firestore()
        .doc(docPath)
        .set({ recurringDayRules: dayRules(14) }, { merge: true })
    );
  }
);

test(
  "settings: owner can clear recurring day rules to an empty list",
  async () => {
    const docPath = `users/${USER_UID}/settings/preferences`;
    await seedDoc(docPath, { notificationsEnabled: true });
    const ctx = env.authenticatedContext(USER_UID);
    await assertSucceeds(
      ctx
        .firestore()
        .doc(docPath)
        .set({ recurringDayRules: [] }, { merge: true })
    );
  }
);

test(
  "settings: a 15th recurring day rule is refused on update",
  async () => {
    const docPath = `users/${USER_UID}/settings/s-rules-15-${RUN}`;
    await seedDoc(docPath, { notificationsEnabled: true });
    const ctx = env.authenticatedContext(USER_UID);
    await assertFails(
      ctx
        .firestore()
        .doc(docPath)
        .set({ recurringDayRules: dayRules(15) }, { merge: true })
    );
  }
);

test(
  "settings: a 15th recurring day rule is refused on create",
  async () => {
    const ctx = env.authenticatedContext(USER_UID);
    await assertFails(
      ctx
        .firestore()
        .doc(`users/${USER_UID}/settings/s-rules-create15-${RUN}`)
        .set({ recurringDayRules: dayRules(15) })
    );
    await assertSucceeds(
      ctx
        .firestore()
        .doc(`users/${USER_UID}/settings/s-rules-create14-${RUN}`)
        .set({ recurringDayRules: dayRules(14) })
    );
  }
);

test(
  "settings: recurring day rules that are not a list are refused",
  async () => {
    const docPath = `users/${USER_UID}/settings/s-rules-map-${RUN}`;
    await seedDoc(docPath, { notificationsEnabled: true });
    const ctx = env.authenticatedContext(USER_UID);
    await assertFails(
      ctx
        .firestore()
        .doc(docPath)
        .set({ recurringDayRules: { a: dayRule(1, "middag") } }, { merge: true })
    );
  }
);

test(
  "settings: another user cannot write your recurring day rules",
  async () => {
    const docPath = `users/${USER_UID}/settings/s-rules-cross-${RUN}`;
    await seedDoc(docPath, { notificationsEnabled: true });
    const ctx = env.authenticatedContext(OTHER_UID);
    await assertFails(
      ctx
        .firestore()
        .doc(docPath)
        .set({ recurringDayRules: dayRules(1) }, { merge: true })
    );
  }
);

// ============================================================================
// SETTINGS — fixed days, `fixedDays` (BUT-2490 v2)
//
// A map of at most 21 cells keyed `<isoWeekday>-<meal>`, each exactly
// {text, paused}: text 1-80 characters from the app's set, no dotted word.
// Every DENY below has an ALLOW beside it that differs in that one value.
// ============================================================================

const FIXED_DAY_KEYS: string[] = [];
for (let day = 1; day <= 7; day++) {
  for (const meal of ["lunch", "middag", "ovrigt"]) {
    FIXED_DAY_KEYS.push(`${day}-${meal}`);
  }
}

function fixedDay(text: string, paused = false): Record<string, unknown> {
  return { text, paused };
}

function fixedDays(count: number, text = "fisk"): Record<string, unknown> {
  return Object.fromEntries(
    FIXED_DAY_KEYS.slice(0, count).map((k) => [k, fixedDay(text)])
  );
}

async function daysWrite(
  label: string,
  data: Record<string, unknown>,
  uid = USER_UID
) {
  const docPath = `users/${USER_UID}/settings/s-days-${label}-${RUN}`;
  await seedDoc(docPath, { notificationsEnabled: true });
  return env.authenticatedContext(uid).firestore().doc(docPath).set(data, {
    merge: true,
  });
}

/** One cell on 1-middag, as an update of an existing settings doc. */
function oneCell(label: string, value: unknown) {
  return daysWrite(label, { fixedDays: { "1-middag": value } });
}

// `FirebaseUserRepository.setRecurringDayRules`: the map and a delete of the
// v1 list in one `mergeFields` set.
function productionWrite(docPath: string) {
  return env
    .authenticatedContext(USER_UID)
    .firestore()
    .doc(docPath)
    .set(
      {
        fixedDays: { "1-middag": { text: "fisk", paused: false } },
        recurringDayRules: deleteField(),
      },
      { mergeFields: ["fixedDays", "recurringDayRules"] }
    );
}

test(
  "settings: the app's fixed-days write is allowed and removes the v1 list",
  async () => {
    const docPath = `users/${USER_UID}/settings/s-days-prod-${RUN}`;
    await seedDoc(docPath, {
      notificationsEnabled: true,
      recurringDayRules: dayRules(2),
    });
    await assertSucceeds(productionWrite(docPath));
    let after: Record<string, unknown> | undefined;
    await env.withSecurityRulesDisabled(async (ctx) => {
      after = (await ctx.firestore().doc(docPath).get()).data();
    });
    if (after === undefined) throw new Error("settings doc is gone");
    if ("recurringDayRules" in after) {
      throw new Error("the v1 list survived the mergeFields delete");
    }
    if (after.notificationsEnabled !== true) {
      throw new Error("a field outside mergeFields was touched");
    }
    if (
      JSON.stringify(after.fixedDays) !==
      JSON.stringify({ "1-middag": { text: "fisk", paused: false } })
    ) {
      throw new Error(`stored fixedDays: ${JSON.stringify(after.fixedDays)}`);
    }
  }
);

test(
  "settings: the app's fixed-days write creates a missing settings doc",
  async () => {
    const docPath = `users/${USER_UID}/settings/s-days-prod-create-${RUN}`;
    await env.withSecurityRulesDisabled(async (ctx) => {
      await ctx.firestore().doc(docPath).delete();
    });
    await assertSucceeds(productionWrite(docPath));
  }
);

test("settings: an empty fixed-days map is allowed", async () => {
  await assertSucceeds(daysWrite("empty", { fixedDays: {} }));
});

test("settings: 21 fixed days are allowed and a 22nd key is refused", async () => {
  await assertSucceeds(daysWrite("21", { fixedDays: fixedDays(21) }));
  await assertFails(
    daysWrite("22", {
      fixedDays: { ...fixedDays(21), "8-middag": fixedDay("fisk") },
    })
  );
});

test("settings: a fixed-day key outside day x meal is refused", async () => {
  await assertSucceeds(oneCell("key-ok", fixedDay("fisk")));
  for (const key of ["8-middag", "1-frukost", "middag"]) {
    await assertFails(
      daysWrite(`key-${key}`, { fixedDays: { [key]: fixedDay("fisk") } })
    );
  }
});

test("settings: a fixed-day text of 80 characters is allowed and 81 refused", async () => {
  await assertSucceeds(oneCell("80", fixedDay("a".repeat(80))));
  await assertFails(oneCell("81", fixedDay("a".repeat(81))));
});

test("settings: the last fixed-day key is checked too", async () => {
  await assertSucceeds(
    daysWrite("last-ok", { fixedDays: { "7-ovrigt": fixedDay("fisk") } })
  );
  await assertFails(
    daysWrite("last-bad", { fixedDays: { "7-ovrigt": fixedDay("www.x.se") } })
  );
});

test("settings: every one of the 21 fixed-day keys checks its own text", async () => {
  for (let day = 1; day <= 7; day++) {
    for (const meal of ["lunch", "middag", "ovrigt"]) {
      const key = `${day}-${meal}`;
      await assertSucceeds(
        daysWrite(`each-ok-${key}`, { fixedDays: { [key]: fixedDay("fisk") } })
      );
      await assertFails(
        daysWrite(`each-bad-${key}`, {
          fixedDays: { [key]: fixedDay("www.x.se") },
        })
      );
    }
  }
});

// The app counts UTF-16 units, so 80 "å" (160 UTF-8 bytes) must pass.
test("settings: a fixed-day text of 80 å is allowed", async () => {
  await assertSucceeds(oneCell("aring80", fixedDay("å".repeat(80))));
});

test("settings: a fixed-day cell with an unknown key is refused", async () => {
  await assertSucceeds(oneCell("cell-keys-ok", { text: "fisk", paused: true }));
  await assertFails(
    oneCell("cell-key-need", { text: "fisk", paused: false, need: ["gluten"] })
  );
  await assertFails(
    oneCell("cell-key-by", { text: "fisk", paused: false, createdBy: USER_UID })
  );
});

test("settings: a fixed-day text with a decomposed å is refused", async () => {
  await assertSucceeds(oneCell("nfc", fixedDay("ärtsoppa på måndag")));
  await assertFails(oneCell("nfd", fixedDay("årtsoppa")));
});

test("settings: a fixed-day text dotted like an address is refused", async () => {
  await assertSucceeds(oneCell("undotted", fixedDay("www x se")));
  await assertSucceeds(oneCell("decimal", fixedDay("pasta 1.5 dl")));
  await assertFails(oneCell("dotted", fixedDay("www.x.se")));
});

test("settings: a fixed-day text with a right-to-left override is refused", async () => {
  await assertSucceeds(oneCell("no-rlo", fixedDay("fisk")));
  await assertFails(oneCell("rlo", fixedDay("fisk\u202e")));
});

test("settings: a fixed-day text with : or @ is refused", async () => {
  await assertFails(oneCell("colon", fixedDay("fisk: lax")));
  await assertFails(oneCell("at", fixedDay("a@b")));
});

test("settings: an empty or missing fixed-day text is refused", async () => {
  await assertFails(oneCell("text-empty", fixedDay("")));
  await assertFails(oneCell("text-missing", { paused: false }));
  await assertFails(oneCell("text-number", { text: 3, paused: false }));
});

test("settings: a fixed-day paused that is not a bool is refused", async () => {
  await assertSucceeds(oneCell("paused-bool", fixedDay("fisk", true)));
  await assertSucceeds(oneCell("paused-absent", { text: "fisk" }));
  await assertFails(oneCell("paused-x", { text: "fisk", paused: "x" }));
});

test("settings: fixed days that are not a map, or a cell that is not one, are refused", async () => {
  await assertFails(daysWrite("list", { fixedDays: [fixedDay("fisk")] }));
  await assertFails(daysWrite("null", { fixedDays: null }));
  await assertFails(oneCell("cell-string", "fisk"));
});

test("settings: fixed days are bounded when the settings doc is created", async () => {
  const docPath = `users/${USER_UID}/settings/s-days-create-${RUN}`;
  const ref = () => env.authenticatedContext(USER_UID).firestore().doc(docPath);
  const wipe = () =>
    env.withSecurityRulesDisabled(async (ctx) => {
      await ctx.firestore().doc(docPath).delete();
    });
  await wipe();
  await assertFails(
    ref().set({ fixedDays: { "1-middag": fixedDay("a".repeat(81)) } })
  );
  await wipe();
  await assertSucceeds(ref().set({ fixedDays: fixedDays(21, "a".repeat(80)) }));
});

// A write re-checks only the field group it changes, so the fullest legal
// fixed days and the fullest legal wishes each fit the expression budget
// beside the other.
const FULL_WISHES = () =>
  menuWishes(12).map((w, i) => ({
    ...w,
    id: `w${i}`.padEnd(64, "x"),
    name: "n".repeat(40),
    text: "t".repeat(300),
  }));

test("settings: 21 full fixed days are saved beside 12 full menu wishes", async () => {
  const docPath = `users/${USER_UID}/settings/s-days-beside-wishes-${RUN}`;
  await seedDoc(docPath, {
    notificationsEnabled: true,
    savedMenuWishes: FULL_WISHES(),
    lastMenuWish: { text: "t".repeat(300), pantryFocus: true },
  });
  await assertSucceeds(
    env
      .authenticatedContext(USER_UID)
      .firestore()
      .doc(docPath)
      .set({ fixedDays: fixedDays(21, "a".repeat(80)) }, { merge: true })
  );
});

test("settings: 12 full menu wishes are saved beside 21 full fixed days", async () => {
  const docPath = `users/${USER_UID}/settings/s-wishes-beside-days-${RUN}`;
  await seedDoc(docPath, {
    notificationsEnabled: true,
    fixedDays: fixedDays(21, "a".repeat(80)),
  });
  await assertSucceeds(
    env
      .authenticatedContext(USER_UID)
      .firestore()
      .doc(docPath)
      .set({ savedMenuWishes: FULL_WISHES() }, { merge: true })
  );
});

// Scoping the re-check to changed fields must not let a changed field skip
// it: a bad cell beside a full, unchanged wish list is still refused.
test("settings: a bad fixed day beside stored wishes is still refused", async () => {
  const docPath = `users/${USER_UID}/settings/s-days-bad-beside-${RUN}`;
  await seedDoc(docPath, {
    notificationsEnabled: true,
    savedMenuWishes: FULL_WISHES(),
  });
  await assertFails(
    env
      .authenticatedContext(USER_UID)
      .firestore()
      .doc(docPath)
      .set({ fixedDays: { "1-middag": fixedDay("a".repeat(81)) } }, { merge: true })
  );
});

test(
  "settings: a full settings doc (21 fixed days, 14 rules, 12 wishes) still takes other writes",
  async () => {
    const docPath = `users/${USER_UID}/settings/s-days-full-${RUN}`;
    await seedDoc(docPath, {
      notificationsEnabled: true,
      fixedDays: fixedDays(21, "a".repeat(80)),
      recurringDayRules: dayRules(14),
      savedMenuWishes: FULL_WISHES(),
      lastMenuWish: { text: "t".repeat(300), pantryFocus: true },
    });
    await assertSucceeds(
      env
        .authenticatedContext(USER_UID)
        .firestore()
        .doc(docPath)
        .set({ showNutritionStrip: true }, { merge: true })
    );
  }
);

test("settings: another user cannot write your fixed days", async () => {
  await assertFails(daysWrite("cross", { fixedDays: fixedDays(1) }, OTHER_UID));
  await assertSucceeds(daysWrite("own", { fixedDays: fixedDays(1) }));
});

// ============================================================================
// SETTINGS — the week menu's saved wishes and last wish (BUT-2529)
//
// `savedMenuWishes`: at most 12 rows of {id, name, text}, id 1..64, name
// <= 40, text <= 300. `lastMenuWish`: {text <= 300, pantryFocus bool}.
// ============================================================================

function menuWish(i: number, text = "Barnvänliga middagar, inget starkt") {
  return { id: `w${i}`, name: "Barnvänligt", text };
}

function menuWishes(count: number): Record<string, unknown>[] {
  return Array.from({ length: count }, (_, i) => menuWish(i));
}

async function wishWrite(
  label: string,
  data: Record<string, unknown>,
  uid = USER_UID
) {
  const docPath = `users/${USER_UID}/settings/s-wish-${label}-${RUN}`;
  await seedDoc(docPath, { notificationsEnabled: true });
  return env.authenticatedContext(uid).firestore().doc(docPath).set(data, {
    merge: true,
  });
}

test("settings: owner can save 12 menu wishes (the app's write)", async () => {
  await assertSucceeds(wishWrite("12", { savedMenuWishes: menuWishes(12) }));
});

test(
  "settings: a full settings doc (14 rules, 12 wishes, last wish) still takes other writes",
  async () => {
    const docPath = `users/${USER_UID}/settings/s-wish-full-${RUN}`;
    await seedDoc(docPath, {
      notificationsEnabled: true,
      recurringDayRules: dayRules(14),
      savedMenuWishes: menuWishes(12).map((w, i) => ({
        ...w,
        id: `w${i}`.padEnd(64, "x"),
        name: "n".repeat(40),
        text: "t".repeat(300),
      })),
      lastMenuWish: { text: "t".repeat(300), pantryFocus: true },
    });
    const ctx = env.authenticatedContext(USER_UID);
    await assertSucceeds(
      ctx.firestore().doc(docPath).set({ showNutritionStrip: true }, { merge: true })
    );
  }
);

test("settings: a 13th menu wish is refused", async () => {
  await assertFails(wishWrite("13", { savedMenuWishes: menuWishes(13) }));
});

test("settings: a menu wish over 300 characters is refused", async () => {
  await assertSucceeds(
    wishWrite("300", { savedMenuWishes: [menuWish(0, "a".repeat(300))] })
  );
  await assertFails(
    wishWrite("301", { savedMenuWishes: [menuWish(0, "a".repeat(301))] })
  );
});

test("settings: a menu wish in the last allowed row is checked too", async () => {
  const rows = menuWishes(12);
  rows[11] = menuWish(11, "a".repeat(301));
  await assertFails(wishWrite("row12", { savedMenuWishes: rows }));
});

test("settings: a menu wish with an extra key is refused", async () => {
  await assertFails(
    wishWrite("extra", {
      savedMenuWishes: [{ ...menuWish(0), pantryFocus: true }],
    })
  );
});

test("settings: a menu wish name over 40 characters is refused", async () => {
  await assertFails(
    wishWrite("name41", {
      savedMenuWishes: [{ ...menuWish(0), name: "n".repeat(41) }],
    })
  );
});

test("settings: menu wishes that are not a list are refused", async () => {
  await assertFails(wishWrite("map", { savedMenuWishes: { a: menuWish(0) } }));
});

test("settings: owner can store the last menu wish (the app's write)", async () => {
  await assertSucceeds(
    wishWrite("last", {
      lastMenuWish: { text: "7 middagar", pantryFocus: true },
    })
  );
});

test("settings: a last menu wish with other keys or long text is refused", async () => {
  await assertFails(
    wishWrite("last-key", {
      lastMenuWish: { text: "7 middagar", pantryFocus: false, by: "x" },
    })
  );
  await assertFails(
    wishWrite("last-long", {
      lastMenuWish: { text: "a".repeat(301), pantryFocus: false },
    })
  );
  await assertFails(
    wishWrite("last-flag", {
      lastMenuWish: { text: "7 middagar", pantryFocus: "yes" },
    })
  );
});

// The app clamps text by UTF-16 code units, so a 300-unit non-ASCII text
// must pass: 300 "å" is 600 UTF-8 bytes, and the emoji is two units.
const NON_ASCII_300 = "å".repeat(300);
const EMOJI_END_300 = "a".repeat(298) + "😀";

test("settings: a 300-unit menu wish text of å is allowed", async () => {
  await assertSucceeds(
    wishWrite("aring300", { savedMenuWishes: [menuWish(0, NON_ASCII_300)] })
  );
});

test("settings: a 300-unit menu wish text ending in an emoji is allowed", async () => {
  await assertSucceeds(
    wishWrite("emoji300", { savedMenuWishes: [menuWish(0, EMOJI_END_300)] })
  );
});

test("settings: a 300-unit last wish text of å is allowed", async () => {
  await assertSucceeds(
    wishWrite("last-aring300", {
      lastMenuWish: { text: NON_ASCII_300, pantryFocus: false },
    })
  );
});

test("settings: a 300-unit last wish text ending in an emoji is allowed", async () => {
  await assertSucceeds(
    wishWrite("last-emoji300", {
      lastMenuWish: { text: EMOJI_END_300, pantryFocus: false },
    })
  );
});

// The app's merge-set creates the settings doc when it is absent, so the
// create limb carries its own copy of the bound.
async function wishCreate(label: string, data: Record<string, unknown>) {
  const docPath = `users/${USER_UID}/settings/s-wish-create-${label}-${RUN}`;
  await env.withSecurityRulesDisabled(async (ctx) => {
    await ctx.firestore().doc(docPath).delete();
  });
  return env.authenticatedContext(USER_UID).firestore().doc(docPath).set(data, {
    merge: true,
  });
}

test("settings: menu wishes are bounded when the settings doc is created", async () => {
  await assertFails(wishCreate("13", { savedMenuWishes: menuWishes(13) }));
  await assertFails(
    wishCreate("last-long", {
      lastMenuWish: { text: "a".repeat(301), pantryFocus: false },
    })
  );
  await assertSucceeds(wishCreate("12", { savedMenuWishes: menuWishes(12) }));
  await assertSucceeds(
    wishCreate("last", { lastMenuWish: { text: "7 middagar", pantryFocus: false } })
  );
});

test("settings: a menu wish id over 64 characters is refused", async () => {
  await assertSucceeds(
    wishWrite("id64", { savedMenuWishes: [{ ...menuWish(0), id: "i".repeat(64) }] })
  );
  await assertFails(
    wishWrite("id65", { savedMenuWishes: [{ ...menuWish(0), id: "i".repeat(65) }] })
  );
});

// `.size()` also answers on a map, so only a non-string text with few keys
// reaches the `is string` checks.
test("settings: a menu wish or last wish whose text is not a string is refused", async () => {
  await assertFails(
    wishWrite("text-map", { savedMenuWishes: [{ ...menuWish(0), text: { a: 1 } }] })
  );
  await assertFails(
    wishWrite("last-text-map", {
      lastMenuWish: { text: { a: 1 }, pantryFocus: false },
    })
  );
});

// An empty map skips every per-row check, so it reaches `is list` alone.
test("settings: an empty map in place of the menu wishes list is refused", async () => {
  await assertFails(wishWrite("empty-map", { savedMenuWishes: {} }));
});

test("settings: another user cannot write your menu wishes", async () => {
  await assertFails(
    wishWrite("cross", { savedMenuWishes: menuWishes(1) }, OTHER_UID)
  );
  await assertSucceeds(wishWrite("own", { savedMenuWishes: menuWishes(1) }));
});

// ============================================================================
// SETTINGS — users/{uid}/settings/{settingId} isMinor immutability (BUT-674)
// (4 assertions across 4 tests)
//
// `isMinor` is CF-only-written here too — the CF mirrors it into
// users/{uid}/settings/preferences so the client can read it for analytics
// minimization. A client that could forge isMinor:false there would defeat that
// minimization, so the client CREATE must omit it and client UPDATE must leave
// it exactly as-is. Mirrors S1/S2/S5/S6. The last test proves the protection is
// isMinor-SPECIFIC: unrelated settings edits still succeed while isMinor holds.
// ============================================================================

// SM1: create settings WITH isMinor from the client -> DENIED (CF-only field).
test(
  "settings: owner CANNOT create preferences carrying isMinor",
  async () => {
    const ctx = env.authenticatedContext(USER_UID);
    await assertFails(
      ctx
        .firestore()
        .doc(`users/${USER_UID}/settings/s-create-minor-${RUN}`)
        .set({ notificationsEnabled: true, isMinor: false })
    );
  }
);

// SM2: create settings WITHOUT isMinor (normal settings write) -> allowed.
//      Proves the isMinor clause does not block a legitimate settings create.
test(
  "settings: owner can create preferences WITHOUT isMinor",
  async () => {
    const ctx = env.authenticatedContext(USER_UID);
    await assertSucceeds(
      ctx
        .firestore()
        .doc(`users/${USER_UID}/settings/s-create-nominor-${RUN}`)
        .set({ notificationsEnabled: true, hasCompletedOnboarding: true })
    );
  }
);

// SM3: update that CHANGES an existing (CF-set) isMinor -> DENIED.
//      Seed isMinor:true via withSecurityRulesDisabled, then the client tries to
//      flip it to false (the exact un-gating attack the rule blocks).
test(
  "settings: owner CANNOT change a seeded isMinor via update",
  async () => {
    const docPath = `users/${USER_UID}/settings/s-upd-minor-chg-${RUN}`;
    await seedDoc(docPath, {
      notificationsEnabled: true,
      isMinor: true,
    });
    const ctx = env.authenticatedContext(USER_UID);
    await assertFails(
      ctx.firestore().doc(docPath).set({ isMinor: false }, { merge: true })
    );
  }
);

// SM4: update OTHER fields while a CF-set isMinor is PRESERVED -> allowed.
//      Load-bearing: proves the immutability clause permits unrelated settings
//      edits when isMinor is present and unchanged (not a blanket update block).
test(
  "settings: owner can edit other fields while CF-set isMinor is preserved",
  async () => {
    const docPath = `users/${USER_UID}/settings/s-upd-minor-keep-${RUN}`;
    await seedDoc(docPath, {
      notificationsEnabled: true,
      isMinor: true,
    });
    const ctx = env.authenticatedContext(USER_UID);
    await assertSucceeds(
      ctx
        .firestore()
        .doc(docPath)
        .set({ notificationsEnabled: false }, { merge: true })
    );
  }
);

// ============================================================================
// PROFILE DOC — the save after a new Google/Apple account's terms step
// (BUT-2502). The terms record lands first, so the profile save is an UPDATE
// of a doc with no isMinor yet; the client must leave isMinor out.
// ============================================================================

test(
  "profile: after the terms record, a save carrying isMinor:false is DENIED",
  async () => {
    const uid = `prof-terms-minor-${RUN}`;
    await seedDoc(`users/${uid}`, { termsVersion: "1" });
    const ctx = env.authenticatedContext(uid);
    await assertFails(
      ctx
        .firestore()
        .doc(`users/${uid}`)
        .set({ displayName: "Anna", isMinor: false }, { merge: true })
    );
  }
);

test(
  "profile: after the terms record, a save without isMinor is allowed",
  async () => {
    const uid = `prof-terms-ok-${RUN}`;
    await seedDoc(`users/${uid}`, { termsVersion: "1" });
    const ctx = env.authenticatedContext(uid);
    await assertSucceeds(
      ctx
        .firestore()
        .doc(`users/${uid}`)
        .set({ displayName: "Anna" }, { merge: true })
    );
  }
);

// ============================================================================
// ============================================================================
// PROFILE DOC — users/{uid} birthYear immutability
//
// Same CF-only-birthYear split as settings, on the profile doc itself.
// delete stays owner-only.
// ============================================================================

// P1: create profile WITHOUT birthYear -> allowed (owner).
test(
  "profile: owner can create their profile doc WITHOUT birthYear",
  async () => {
    const uid = `prof-create-ok-${RUN}`;
    const ctx = env.authenticatedContext(uid);
    await assertSucceeds(
      ctx
        .firestore()
        .doc(`users/${uid}`)
        .set({ uid, displayName: "Anna" })
    );
  }
);

// P2: create profile WITH birthYear from the client -> DENIED.
test(
  "profile: owner CANNOT create their profile doc carrying birthYear",
  async () => {
    const uid = `prof-create-bday-${RUN}`;
    const ctx = env.authenticatedContext(uid);
    await assertFails(
      ctx
        .firestore()
        .doc(`users/${uid}`)
        .set({ uid, displayName: "Anna", birthYear: 1990 })
    );
  }
);

// P3: update that CHANGES an existing (CF-set) birthYear -> DENIED.
test(
  "profile: owner CANNOT change birthYear on their profile doc",
  async () => {
    const uid = `prof-upd-chg-${RUN}`;
    await seedDoc(`users/${uid}`, {
      uid,
      displayName: "Anna",
      birthYear: 1990,
    });
    const ctx = env.authenticatedContext(uid);
    await assertFails(
      ctx
        .firestore()
        .doc(`users/${uid}`)
        .set({ birthYear: 1991 }, { merge: true })
    );
  }
);

// P4: update OTHER fields while a CF-set birthYear is PRESERVED -> allowed.
test(
  "profile: owner can edit other profile fields while birthYear is preserved",
  async () => {
    const uid = `prof-upd-keep-${RUN}`;
    await seedDoc(`users/${uid}`, {
      uid,
      displayName: "Anna",
      birthYear: 1990,
    });
    const ctx = env.authenticatedContext(uid);
    await assertSucceeds(
      ctx
        .firestore()
        .doc(`users/${uid}`)
        .set({ displayName: "Anna B" }, { merge: true })
    );
  }
);

// P5: owner can delete their own profile doc when it stores no birthYear.
test(
  "profile: owner can delete their own profile doc without a birthYear",
  async () => {
    const uid = `prof-del-${RUN}`;
    await seedDoc(`users/${uid}`, { uid, displayName: "Anna" });
    const ctx = env.authenticatedContext(uid);
    await assertSucceeds(ctx.firestore().doc(`users/${uid}`).delete());
  }
);

// P5b: the same delete is denied once the doc stores a birthYear, so the
// stored year cannot be cleared and declared again (hushållet del 1).
test(
  "profile: owner cannot delete their own profile doc that stores a birthYear",
  async () => {
    const uid = `prof-del-year-${RUN}`;
    await seedDoc(`users/${uid}`, { uid, displayName: "Anna", birthYear: 1990 });
    const ctx = env.authenticatedContext(uid);
    await assertFails(ctx.firestore().doc(`users/${uid}`).delete());
  }
);

// P5c: another user cannot delete the profile doc P5's owner may delete.
test(
  "profile: another user cannot delete a profile doc without a birthYear",
  async () => {
    const uid = `prof-del-other-${RUN}`;
    await seedDoc(`users/${uid}`, { uid, displayName: "Anna" });
    const ctx = env.authenticatedContext(OTHER_UID);
    await assertFails(ctx.firestore().doc(`users/${uid}`).delete());
  }
);

// P6: a different user cannot create another user's profile doc (isOwner gate).
test(
  "profile: cross-user create of another user's profile doc is denied",
  async () => {
    const targetUid = `prof-victim-${RUN}`;
    const ctx = env.authenticatedContext(OTHER_UID);
    await assertFails(
      ctx
        .firestore()
        .doc(`users/${targetUid}`)
        .set({ uid: targetUid, displayName: "Mallory" })
    );
  }
);

// ============================================================================
// PROFILE DOC — users/{uid} isMinor immutability (BUT-674)
// (4 assertions across 4 tests)
//
// `isMinor` is server-authoritative — set ONLY by the verifySignupAge Cloud
// Function (Admin SDK bypasses rules). It gates DMs to a minor, so a client that
// could write `isMinor:false` would un-gate itself. Mirrors birthYear's
// create-absent + update-immutable split. The last test proves the protection is
// isMinor-SPECIFIC: a minor may still flip `isSearchable` (the Q1 discovery
// opt-in) while isMinor stays unchanged.
// ============================================================================

// IM1: create profile WITH isMinor from the client -> DENIED (CF-only field).
test(
  "profile: owner CANNOT create their profile doc carrying isMinor",
  async () => {
    const uid = `prof-create-minor-${RUN}`;
    const ctx = env.authenticatedContext(uid);
    await assertFails(
      ctx
        .firestore()
        .doc(`users/${uid}`)
        .set({ uid, displayName: "Anna", isMinor: false })
    );
  }
);

// IM2: create profile WITHOUT isMinor -> allowed (owner).
//      Same birthYear-absent condition as P1; proves the isMinor clause does not
//      block a legitimate client-created profile doc.
test(
  "profile: owner can create their profile doc WITHOUT isMinor",
  async () => {
    const uid = `prof-create-nominor-${RUN}`;
    const ctx = env.authenticatedContext(uid);
    await assertSucceeds(
      ctx
        .firestore()
        .doc(`users/${uid}`)
        .set({ uid, displayName: "Anna" })
    );
  }
);

// IM3: update that CHANGES an existing (CF-set) isMinor -> DENIED.
//      Seed isMinor:true via withSecurityRulesDisabled, then the client tries to
//      flip it to false (the exact un-gating attack the rule blocks).
test(
  "profile: owner CANNOT change isMinor on their profile doc",
  async () => {
    const uid = `prof-upd-minor-chg-${RUN}`;
    await seedDoc(`users/${uid}`, {
      uid,
      displayName: "Anna",
      isMinor: true,
    });
    const ctx = env.authenticatedContext(uid);
    await assertFails(
      ctx
        .firestore()
        .doc(`users/${uid}`)
        .set({ isMinor: false }, { merge: true })
    );
  }
);

// IM4: update OTHER fields (isSearchable) while a CF-set isMinor is PRESERVED
//      -> allowed. Load-bearing: proves the protection is isMinor-specific and
//      does NOT block a minor opting into discovery (Q1 searchable opt-in).
test(
  "profile: minor can toggle isSearchable while isMinor is preserved",
  async () => {
    const uid = `prof-upd-minor-keep-${RUN}`;
    await seedDoc(`users/${uid}`, {
      uid,
      displayName: "Anna",
      isMinor: true,
      isSearchable: false,
    });
    const ctx = env.authenticatedContext(uid);
    await assertSucceeds(
      ctx
        .firestore()
        .doc(`users/${uid}`)
        .set({ isSearchable: true }, { merge: true })
    );
  }
);

// ============================================================================
// PUBLIC_PROFILES — BUT-1626 minor searchability hard-deny
// (5 assertions across 5 tests)
//
// A compliant 15–17-year-old (users/{uid}.isMinor:true) must never write a
// searchable public profile from the client. The rule reads users/{uid}.isMinor
// via get() and denies any client create/update that SETS isSearchable:true for
// a minor. Adults are unaffected; a minor's non-searchable writes still pass.
// ============================================================================

function publicProfileBody(
  extra: Record<string, unknown> = {}
): Record<string, unknown> {
  return {
    displayName: "Anna",
    isSearchable: false,
    ...extra,
  };
}

// PP1: an ADULT can create a searchable public profile.
test("public_profiles: adult can create isSearchable:true", async () => {
  const uid = `pp-adult-${RUN}`;
  const ctx = env.authenticatedContext(uid);
  await assertSucceeds(
    ctx
      .firestore()
      .doc(`public_profiles/${uid}`)
      .set(publicProfileBody({ isSearchable: true }))
  );
});

// PP2: a MINOR cannot create a searchable public profile (hard-deny).
test("public_profiles: minor CANNOT create isSearchable:true", async () => {
  const uid = `pp-minor-create-${RUN}`;
  await seedDoc(`users/${uid}`, { uid, isMinor: true });
  const ctx = env.authenticatedContext(uid);
  await assertFails(
    ctx
      .firestore()
      .doc(`public_profiles/${uid}`)
      .set(publicProfileBody({ isSearchable: true }))
  );
});

// PP3: a MINOR CAN create a non-searchable public profile (default-private).
test("public_profiles: minor can create isSearchable:false", async () => {
  const uid = `pp-minor-create-false-${RUN}`;
  await seedDoc(`users/${uid}`, { uid, isMinor: true });
  const ctx = env.authenticatedContext(uid);
  await assertSucceeds(
    ctx
      .firestore()
      .doc(`public_profiles/${uid}`)
      .set(publicProfileBody({ isSearchable: false }))
  );
});

// PP4: a MINOR cannot flip an existing profile to searchable via update.
test("public_profiles: minor CANNOT update to isSearchable:true", async () => {
  const uid = `pp-minor-update-${RUN}`;
  await seedDoc(`users/${uid}`, { uid, isMinor: true });
  await seedDoc(`public_profiles/${uid}`, publicProfileBody());
  const ctx = env.authenticatedContext(uid);
  await assertFails(
    ctx
      .firestore()
      .doc(`public_profiles/${uid}`)
      .set({ isSearchable: true }, { merge: true })
  );
});

// PP5: a MINOR can still edit other fields (isSearchable untouched, stays false).
test("public_profiles: minor can edit displayName while non-searchable", async () => {
  const uid = `pp-minor-edit-${RUN}`;
  await seedDoc(`users/${uid}`, { uid, isMinor: true });
  await seedDoc(`public_profiles/${uid}`, publicProfileBody());
  const ctx = env.authenticatedContext(uid);
  await assertSucceeds(
    ctx
      .firestore()
      .doc(`public_profiles/${uid}`)
      .set({ displayName: "Anna B" }, { merge: true })
  );
});

// BUT-2509: "Om mig" (bio) is read by every signed-in account. It is absent,
// null or a string of at most 160 characters written by a verified adult.
test("public_profiles: adult can create with a 160-character bio", async () => {
  const uid = `pp-bio-160-${RUN}`;
  await seedDoc(`users/${uid}`, { uid, isMinor: false });
  const ctx = env.authenticatedContext(uid, AGE_OK);
  await assertSucceeds(
    ctx
      .firestore()
      .doc(`public_profiles/${uid}`)
      .set(publicProfileBody({ bio: "å".repeat(160) }))
  );
});

test("public_profiles: a 161-character bio is denied on create and update", async () => {
  const uid = `pp-bio-161-${RUN}`;
  await seedDoc(`users/${uid}`, { uid, isMinor: false });
  const ctx = env.authenticatedContext(uid, AGE_OK);
  await assertFails(
    ctx
      .firestore()
      .doc(`public_profiles/${uid}`)
      .set(publicProfileBody({ bio: "a".repeat(161) }))
  );
  await seedDoc(`public_profiles/${uid}`, publicProfileBody());
  await assertFails(
    ctx
      .firestore()
      .doc(`public_profiles/${uid}`)
      .set({ bio: "a".repeat(161) }, { merge: true })
  );
});

test("public_profiles: a bio that is not a string is denied", async () => {
  const uid = `pp-bio-type-${RUN}`;
  await seedDoc(`users/${uid}`, { uid, isMinor: false });
  await seedDoc(`public_profiles/${uid}`, publicProfileBody());
  const ctx = env.authenticatedContext(uid, AGE_OK);
  await assertFails(
    ctx
      .firestore()
      .doc(`public_profiles/${uid}`)
      .set({ bio: { text: "Hej" } }, { merge: true })
  );
});

test("public_profiles: owner can change and clear a bio", async () => {
  const uid = `pp-bio-edit-${RUN}`;
  await seedDoc(`users/${uid}`, { uid, isMinor: false });
  await seedDoc(`public_profiles/${uid}`, publicProfileBody({ bio: "Hej" }));
  const ref = env
    .authenticatedContext(uid, AGE_OK)
    .firestore()
    .doc(`public_profiles/${uid}`);
  await assertSucceeds(ref.set({ bio: "Jag bakar surdeg" }, { merge: true }));
  await assertSucceeds(ref.set({ bio: null }, { merge: true }));
  await assertSucceeds(ref.set({ bio: deleteField() }, { merge: true }));
});

test("public_profiles: a stored over-long bio does not block a name change", async () => {
  const uid = `pp-bio-legacy-${RUN}`;
  await seedDoc(
    `public_profiles/${uid}`,
    publicProfileBody({ bio: "a".repeat(200) })
  );
  await assertSucceeds(
    env
      .authenticatedContext(uid)
      .firestore()
      .doc(`public_profiles/${uid}`)
      .set({ displayName: "Anna B" }, { merge: true })
  );
});

test("public_profiles: a minor cannot create or set a bio", async () => {
  const uid = `pp-bio-minor-${RUN}`;
  await seedDoc(`users/${uid}`, { uid, isMinor: true });
  const ref = env
    .authenticatedContext(uid, AGE_OK)
    .firestore()
    .doc(`public_profiles/${uid}`);
  await assertFails(ref.set(publicProfileBody({ bio: "Hej" })));
  await assertSucceeds(ref.set(publicProfileBody({ bio: null })));
  await assertFails(ref.set({ bio: "Hej" }, { merge: true }));
});

test("public_profiles: an account without a verified age cannot set a bio", async () => {
  const noClaim = `pp-bio-noclaim-${RUN}`;
  await seedDoc(`users/${noClaim}`, { uid: noClaim, isMinor: false });
  const noClaimRef = env
    .authenticatedContext(noClaim)
    .firestore()
    .doc(`public_profiles/${noClaim}`);
  await assertFails(noClaimRef.set(publicProfileBody({ bio: "Hej" })));
  await assertSucceeds(noClaimRef.set(publicProfileBody({ bio: null })));

  const noUserDoc = `pp-bio-nodoc-${RUN}`;
  await assertFails(
    env
      .authenticatedContext(noUserDoc, AGE_OK)
      .firestore()
      .doc(`public_profiles/${noUserDoc}`)
      .set(publicProfileBody({ bio: "Hej" }))
  );
});

test("public_profiles: a minor can clear a bio and edit other fields", async () => {
  const uid = `pp-bio-minor-clear-${RUN}`;
  await seedDoc(`users/${uid}`, { uid, isMinor: true });
  await seedDoc(`public_profiles/${uid}`, publicProfileBody({ bio: "Hej" }));
  const ref = env.authenticatedContext(uid).firestore().doc(`public_profiles/${uid}`);
  await assertSucceeds(ref.set({ displayName: "Anna B" }, { merge: true }));
  await assertSucceeds(ref.set({ bio: null }, { merge: true }));
});

// PP6 (BUT-1629): the deliberate opt-in path. A privileged (Admin-SDK) write
// of isSearchable:true for a minor SURVIVES — that is exactly what the
// `setProfileSearchability` callable does — while the minor's own CLIENT can
// only ever move the flag back to false. This is the pair that proves the
// hard-deny constrains clients only, not the audited server path.
test("public_profiles: server write of minor isSearchable:true survives; client may opt out but not back in", async () => {
  const uid = `pp-minor-optin-${RUN}`;
  await seedDoc(`users/${uid}`, { uid, isMinor: true });
  await seedDoc(`public_profiles/${uid}`, publicProfileBody());

  // The callable's write, modelled by a rules-bypassing (Admin-SDK) context.
  await env.withSecurityRulesDisabled(async (ctx) => {
    await ctx
      .firestore()
      .doc(`public_profiles/${uid}`)
      .set({ isSearchable: true }, { merge: true });
  });

  // It stuck.
  await env.withSecurityRulesDisabled(async (ctx) => {
    const snap = await ctx.firestore().doc(`public_profiles/${uid}`).get();
    if (snap.data()?.isSearchable !== true) {
      throw new Error(
        "server-written isSearchable:true did not persist for the minor"
      );
    }
  });

  // The client can still opt back OUT — that is the safe direction, and the
  // rule only constrains writes that CHANGE isSearchable to true.
  const clientCtx = env.authenticatedContext(uid);
  await assertSucceeds(
    clientCtx
      .firestore()
      .doc(`public_profiles/${uid}`)
      .set({ isSearchable: false }, { merge: true })
  );

  // But the minor cannot opt themselves back IN from the client — only the
  // callable can. Note the rule is DIFF-gated: it fires on the false->true
  // transition, so a no-op re-write of an already-true value would not be
  // denied (nothing lands in affectedKeys). That is why this assertion has to
  // follow the opt-out above rather than re-writing true on top of true.
  await assertFails(
    clientCtx
      .firestore()
      .doc(`public_profiles/${uid}`)
      .set({ isSearchable: true }, { merge: true })
  );
});

// ============================================================================
// PUBLIC_PROFILES — BUT-2264 the address is never published
//
// Every signed-in account can read public_profiles, so the owner may not write
// `email` there. A document written before the change may keep it until the
// owner removes it, and removing it is allowed.
// ============================================================================

// PE1: a create carrying an address is refused; the same body without it passes.
test("public_profiles: create with email is refused, without it allowed", async () => {
  const uid = `pp-email-create-${RUN}`;
  const ctx = env.authenticatedContext(uid);
  const ref = ctx.firestore().doc(`public_profiles/${uid}`);
  await assertFails(ref.set(publicProfileBody({ email: "anna@example.com" })));
  await assertSucceeds(ref.set(publicProfileBody()));
});

// PE2: the owner cannot add an address to a document that has none.
test("public_profiles: owner cannot add email by update", async () => {
  const uid = `pp-email-add-${RUN}`;
  await seedDoc(`public_profiles/${uid}`, publicProfileBody());
  const ref = env.authenticatedContext(uid).firestore()
    .doc(`public_profiles/${uid}`);
  await assertFails(ref.set({ email: "anna@example.com" }, { merge: true }));
  await assertSucceeds(ref.set({ displayName: "Anna B" }, { merge: true }));
});

// PE3: on a document that still carries one, the owner cannot change it, may
// make an unrelated edit, and may remove it.
test("public_profiles: an old address can be removed, not changed", async () => {
  const uid = `pp-email-old-${RUN}`;
  await seedDoc(`public_profiles/${uid}`,
    publicProfileBody({ email: "anna@example.com" }));
  const ref = env.authenticatedContext(uid).firestore()
    .doc(`public_profiles/${uid}`);
  await assertFails(ref.set({ email: "ny@example.com" }, { merge: true }));
  await assertSucceeds(ref.set({ displayName: "Anna B" }, { merge: true }));
  await assertSucceeds(
    ref.update({ email: deleteField() }));
});

// ============================================================================
// PUBLIC_PROFILES — BUT-2221 name on shared dishes
//
// The opt-in and its change time travel together, the time is the server's
// own, and only a verified adult (ageCompliant claim, users doc present, not a
// minor) may turn it on.
// ============================================================================

async function seedDishCreditProfile(
  uid: string,
  user: Record<string, unknown> | null,
  profile: Record<string, unknown> = {}
): Promise<void> {
  if (user) await seedDoc(`users/${uid}`, { uid, ...user });
  await seedDoc(`public_profiles/${uid}`, publicProfileBody(profile));
}

function dishCreditRef(uid: string, claims?: Record<string, unknown>) {
  return env
    .authenticatedContext(uid, claims)
    .firestore()
    .doc(`public_profiles/${uid}`);
}

// DC1: the ALLOW control.
test("public_profiles: verified adult can turn on name on shared dishes", async () => {
  const uid = `dc-adult-${RUN}`;
  await seedDishCreditProfile(uid, { isMinor: false });
  await assertSucceeds(
    dishCreditRef(uid, AGE_OK).update({
      showNameOnSharedDishes: true,
      showNameOnSharedDishesChangedAt: serverTimestamp(),
    })
  );
});

test("public_profiles: minor CANNOT turn on name on shared dishes", async () => {
  const uid = `dc-minor-${RUN}`;
  await seedDishCreditProfile(uid, { isMinor: true });
  await assertFails(
    dishCreditRef(uid, AGE_OK).update({
      showNameOnSharedDishes: true,
      showNameOnSharedDishesChangedAt: serverTimestamp(),
    })
  );
});

test("public_profiles: adult without the ageCompliant claim CANNOT turn it on", async () => {
  const uid = `dc-noclaim-${RUN}`;
  await seedDishCreditProfile(uid, { isMinor: false });
  await assertFails(
    dishCreditRef(uid).update({
      showNameOnSharedDishes: true,
      showNameOnSharedDishesChangedAt: serverTimestamp(),
    })
  );
});

test("public_profiles: account without a users doc CANNOT turn it on", async () => {
  const uid = `dc-nouser-${RUN}`;
  await seedDishCreditProfile(uid, null);
  await assertFails(
    dishCreditRef(uid, AGE_OK).update({
      showNameOnSharedDishes: true,
      showNameOnSharedDishesChangedAt: serverTimestamp(),
    })
  );
});

test("public_profiles: a client-chosen change time is refused", async () => {
  const uid = `dc-clienttime-${RUN}`;
  await seedDishCreditProfile(uid, { isMinor: false });
  await assertFails(
    dishCreditRef(uid, AGE_OK).update({
      showNameOnSharedDishes: true,
      showNameOnSharedDishesChangedAt: new Date(),
    })
  );
});

test("public_profiles: the flag cannot change without a new change time", async () => {
  const uid = `dc-notime-${RUN}`;
  await seedDishCreditProfile(uid, { isMinor: false });
  await assertFails(
    dishCreditRef(uid, AGE_OK).update({ showNameOnSharedDishes: true })
  );
});

test("public_profiles: a non-bool flag is refused", async () => {
  const uid = `dc-nonbool-${RUN}`;
  await seedDishCreditProfile(uid, { isMinor: false });
  await assertFails(
    dishCreditRef(uid, AGE_OK).update({
      showNameOnSharedDishes: "true",
      showNameOnSharedDishesChangedAt: serverTimestamp(),
    })
  );
});

test("public_profiles: a minor can always turn it OFF and still rename", async () => {
  const uid = `dc-minor-off-${RUN}`;
  await seedDishCreditProfile(
    uid,
    { isMinor: true },
    { showNameOnSharedDishes: true }
  );
  const ref = dishCreditRef(uid, AGE_OK);
  await assertSucceeds(ref.set({ displayName: "Anna B" }, { merge: true }));
  await assertSucceeds(
    ref.update({
      showNameOnSharedDishes: false,
      showNameOnSharedDishesChangedAt: serverTimestamp(),
    })
  );
});

test("public_profiles: another account cannot set someone's flag", async () => {
  const uid = `dc-target-${RUN}`;
  await seedDishCreditProfile(uid, { isMinor: false }, { friendsCount: 0 });
  const other = env
    .authenticatedContext(OTHER_UID, AGE_OK)
    .firestore()
    .doc(`public_profiles/${uid}`);
  await assertFails(
    other.update({
      showNameOnSharedDishes: true,
      showNameOnSharedDishesChangedAt: serverTimestamp(),
    })
  );
  await assertFails(
    other.update({ friendsCount: 1, showNameOnSharedDishes: true })
  );
});

test("public_profiles: a new profile cannot carry the flag", async () => {
  const uid = `dc-create-${RUN}`;
  await seedDoc(`users/${uid}`, { uid, isMinor: false });
  const ref = dishCreditRef(uid, AGE_OK);
  await assertFails(ref.set(publicProfileBody({ showNameOnSharedDishes: true })));
  await assertSucceeds(ref.set(publicProfileBody()));
});

test("public_profiles: a new profile cannot carry the change time", async () => {
  const uid = `dc-create-time-${RUN}`;
  await seedDoc(`users/${uid}`, { uid, isMinor: false });
  const ref = dishCreditRef(uid, AGE_OK);
  await assertFails(
    ref.set(
      publicProfileBody({ showNameOnSharedDishesChangedAt: serverTimestamp() })
    )
  );
  await assertSucceeds(ref.set(publicProfileBody()));
});

test("public_profiles: the change time cannot be rewritten on its own", async () => {
  const uid = `dc-timeonly-${RUN}`;
  await seedDishCreditProfile(
    uid,
    { isMinor: false },
    { showNameOnSharedDishes: false }
  );
  await assertFails(
    dishCreditRef(uid, AGE_OK).update({
      showNameOnSharedDishesChangedAt: new Date(0),
    })
  );
});

test("public_profiles: turning it off with a client-chosen time is refused", async () => {
  const uid = `dc-off-clienttime-${RUN}`;
  await seedDishCreditProfile(
    uid,
    { isMinor: false },
    { showNameOnSharedDishes: true }
  );
  await assertFails(
    dishCreditRef(uid, AGE_OK).update({
      showNameOnSharedDishes: false,
      showNameOnSharedDishesChangedAt: new Date(0),
    })
  );
});

test("public_profiles: turning it off needs no ageCompliant claim", async () => {
  const uid = `dc-noclaim-off-${RUN}`;
  await seedDishCreditProfile(
    uid,
    { isMinor: false },
    { showNameOnSharedDishes: true }
  );
  await assertSucceeds(
    dishCreditRef(uid).update({
      showNameOnSharedDishes: false,
      showNameOnSharedDishesChangedAt: serverTimestamp(),
    })
  );
});

// ============================================================================
// isAgeCompliant() MATRIX on the four UGC create paths
// (12 assertions across 12 tests)
//
// For each collection: ageCompliant:true -> create ALLOWED; no claim -> DENIED;
// ageCompliant:false -> DENIED. messages + social_requests also require
// isAccountMatured(), satisfied with email_verified:true so the age claim is
// the sole variable.
//
// The comment, request and rating arms each create through `createStamped`
// with an actor of their own: a stamp written by the ALLOW arm would otherwise
// put the DENY arms inside its window, and an unstamped DENY would fail on the
// missing stamp whatever the age claim said.
// ============================================================================

// --- recipe_comments ---

// C1: age-compliant AND matured author can create a comment. BUT-1419 added
// isAccountMatured() to the recipe_comments create rule, so the age-only AGE_OK
// context no longer suffices — the happy path needs email_verified (or a
// ≥60-min-old account doc), same as messages/social_requests.
test(
  "recipe_comments: age-compliant matured author can create a comment",
  async () => {
    const uid = `rc-allow-uid-${RUN}`;
    await assertSucceeds(
      createStamped(
        uid,
        AGE_OK_MATURED,
        "comments",
        `recipe_comments/rc-allow-${RUN}`,
        commentBody(uid)
      )
    );
  }
);

// C2/C3 carry the MATURED presets on purpose. `recipe_comments` create gates on
// `isAgeCompliant()` and, since BUT-1419, `isAccountMatured()`. Neither test used to
// carry a MATURITY claim — C2 passed no claims at all, C3 passed only
// `ageCompliant: false` — so the deny was OVER-DETERMINED. Not an ordering
// story: `isAgeCompliant()` is the EARLIER conjunct here and did fire. But
// `isAccountMatured()` failed as well, so deleting the age gate left the deny
// standing. Measured: with `isAgeCompliant()` removed from that rule, both
// still passed, and the suite reported green over a removed age gate on public
// comments. Satisfying `email_verified` leaves the age claim as the only
// variable, which is the whole point of a deny test. Re-measured after the fix:
// the same deletion now reddens both.
//
// Do not carry this paragraph's wording to the messages block below. These two
// collections gate on the same two helpers in OPPOSITE order — comments read
// age then maturity, messages read membership, then maturity, then age — so a
// sentence about which of THOSE conjuncts denied first is true for one and
// false for the other. That substitution is what an earlier draft of this
// comment got wrong.
//
// C2: NO ageCompliant claim -> comment create DENIED (fails closed).
test(
  "recipe_comments: author without ageCompliant claim cannot create a comment",
  async () => {
    const uid = `rc-noclaim-uid-${RUN}`;
    await assertFails(
      createStamped(
        uid,
        MATURED_ONLY,
        "comments",
        `recipe_comments/rc-noclaim-${RUN}`,
        commentBody(uid)
      )
    );
  }
);

// C3: ageCompliant:false -> comment create DENIED.
test(
  "recipe_comments: author with ageCompliant=false cannot create a comment",
  async () => {
    const uid = `rc-false-uid-${RUN}`;
    await assertFails(
      createStamped(
        uid,
        AGE_FALSE_MATURED,
        "comments",
        `recipe_comments/rc-false-${RUN}`,
        commentBody(uid)
      )
    );
  }
);

// --- messages ---

// Seat the sender in the conversation `messageBody` posts into.
//
// Not optional scaffolding, and not only for the ALLOW case. BUT-1838
// (d627daf25) added
// `request.auth.uid in convOf(conversationId).data.participantIds` to message
// create. Before it, `conversations/conv-1` never had to exist and this suite
// never seeded it; afterwards the rule `get()`s a document that is not there,
// so M1 flipped to DENY. That commit predates the first RED rules run, which is
// 2026-08-15, with no rules run in between — so the commit date and the date
// the suite went red are two different facts, and the commit's own date moves
// by a day between local time and UTC. Cite the sha, not the arithmetic.
//
// M2 and M3 call it too, so each test states its own precondition instead of
// inheriting one. Measured, because the emulator makes this easy to get wrong:
// the seed PERSISTS across tests in a run, so deleting M2's call alone changes
// nothing while M1 runs first and seeds it.
//
// What the seed buys them is non-vacuity, and that was measured too. With the
// seed removed EVERYWHERE and M2 handed a valid `ageCompliant` claim, M2 still
// PASSES — it was being denied on membership before the age gate was ever
// consulted, so it proved nothing about the thing it is named for. With the
// seed in place the same mutation reddens it. M3 behaves the same way.
// The three calls are what keeps that true under REORDERING. M1 seeds first
// today, so M2 and M3 would inherit it — but a reorder, or M1 being deleted,
// would hollow them out silently. Their own calls remove that dependency.
// (Taking the seed out of all three does not hide anything: M1 fails, which
// is the red this commit repairs.)
//
// If you re-run that probe: deleting the three CALLS does not work. tsconfig
// sets `noUnusedLocals`, so ts-node aborts on TS6133 before a single test
// runs, and an exit code read on its own looks exactly like a red assertion.
// Delete the declaration too, or mutate the seeded `participantIds`.
async function seatSenderInConversation(): Promise<void> {
  await seedDoc("conversations/conv-1", { participantIds: [USER_UID] });
}

// M1: age-compliant (and matured) sender can create a message.
test(
  "messages: age-compliant matured sender can create a message",
  async () => {
    await seatSenderInConversation();
    const ctx = env.authenticatedContext(USER_UID, AGE_OK_MATURED);
    await assertSucceeds(
      ctx
        .firestore()
        .doc(`messages/msg-allow-${RUN}`)
        .set(messageBody(USER_UID))
    );
  }
);

// M2: matured but NO ageCompliant claim -> message create DENIED.
test(
  "messages: matured sender without ageCompliant claim cannot create a message",
  async () => {
    await seatSenderInConversation();
    const ctx = env.authenticatedContext(USER_UID, MATURED_ONLY);
    await assertFails(
      ctx
        .firestore()
        .doc(`messages/msg-noclaim-${RUN}`)
        .set(messageBody(USER_UID))
    );
  }
);

// M3: matured with ageCompliant:false -> message create DENIED.
test(
  "messages: matured sender with ageCompliant=false cannot create a message",
  async () => {
    await seatSenderInConversation();
    const ctx = env.authenticatedContext(USER_UID, AGE_FALSE_MATURED);
    await assertFails(
      ctx
        .firestore()
        .doc(`messages/msg-false-${RUN}`)
        .set(messageBody(USER_UID))
    );
  }
);

// --- social_requests ---

// SR1: age-compliant (and matured) user can create a friend request.
test(
  "social_requests: age-compliant matured user can create a friend request",
  async () => {
    const uid = `sr-allow-uid-${RUN}`;
    await assertSucceeds(
      createStamped(
        uid,
        AGE_OK_MATURED,
        "social_requests",
        `social_requests/sr-allow-${RUN}`,
        socialRequestBody(uid, OTHER_UID)
      )
    );
  }
);

// SR2: matured but NO ageCompliant claim -> friend request DENIED.
test(
  "social_requests: matured user without ageCompliant claim cannot create a request",
  async () => {
    const uid = `sr-noclaim-uid-${RUN}`;
    await assertFails(
      createStamped(
        uid,
        MATURED_ONLY,
        "social_requests",
        `social_requests/sr-noclaim-${RUN}`,
        socialRequestBody(uid, OTHER_UID)
      )
    );
  }
);

// SR3: matured with ageCompliant:false -> friend request DENIED.
test(
  "social_requests: matured user with ageCompliant=false cannot create a request",
  async () => {
    const uid = `sr-false-uid-${RUN}`;
    await assertFails(
      createStamped(
        uid,
        AGE_FALSE_MATURED,
        "social_requests",
        `social_requests/sr-false-${RUN}`,
        socialRequestBody(uid, OTHER_UID)
      )
    );
  }
);

// --- social_requests to a minor (BUT-2251) ---
//
// A request to a minor is accepted only from their friend, or when the minor
// is findable (public_profiles.isSearchable == true). SR4 is the deny; SR5
// and SR6 each change ONE variable from it and must allow, so SR4 cannot be
// denied by some other conjunct.

async function seedRequestTarget(
  toUid: string,
  opts: { minor: boolean; searchable?: boolean; friendOf?: string }
): Promise<void> {
  await seedDoc(`users/${toUid}`, { isMinor: opts.minor });
  if (opts.searchable !== undefined) {
    await seedDoc(`public_profiles/${toUid}`, {
      displayName: "Mottagare",
      isSearchable: opts.searchable,
    });
  }
  if (opts.friendOf) {
    await seedDoc(`users/${toUid}/friends/${opts.friendOf}`, {
      friendId: opts.friendOf,
    });
  }
}

function requestTo(fromUid: string, toUid: string, id: string): Promise<void> {
  return createStamped(
    fromUid,
    AGE_OK_MATURED,
    "social_requests",
    `social_requests/${id}-${RUN}`,
    socialRequestBody(fromUid, toUid)
  );
}

// SR4: a stranger cannot send a request to a minor who is not findable.
test(
  "social_requests: a stranger cannot send a request to a minor who is not searchable",
  async () => {
    const from = `sr4-from-${RUN}`;
    const to = `sr4-minor-${RUN}`;
    await seedRequestTarget(to, { minor: true, searchable: false });
    await assertFails(requestTo(from, to, "sr4"));
  }
);

// SR5: control for SR4 — the same minor made findable allows it.
test(
  "social_requests: a stranger can send a request to a minor who chose to be searchable",
  async () => {
    const from = `sr5-from-${RUN}`;
    const to = `sr5-minor-${RUN}`;
    await seedRequestTarget(to, { minor: true, searchable: true });
    await assertSucceeds(requestTo(from, to, "sr5"));
  }
);

// SR6: control for SR4 — a friend of the minor may send (a group invitation
// rides the same create).
test(
  "social_requests: a friend can send a request to a minor who is not searchable",
  async () => {
    const from = `sr6-from-${RUN}`;
    const to = `sr6-minor-${RUN}`;
    await seedRequestTarget(to, { minor: true, searchable: false, friendOf: from });
    await assertSucceeds(requestTo(from, to, "sr6"));
  }
);

// SR7: a minor with no public profile at all is not findable either.
test(
  "social_requests: a stranger cannot send a request to a minor with no public profile",
  async () => {
    const from = `sr7-from-${RUN}`;
    const to = `sr7-minor-${RUN}`;
    await seedRequestTarget(to, { minor: true });
    await assertFails(requestTo(from, to, "sr7"));
  }
);

// SR8: adults are unaffected, findable or not.
test(
  "social_requests: a stranger can send a request to an adult who is not searchable",
  async () => {
    const from = `sr8-from-${RUN}`;
    const to = `sr8-adult-${RUN}`;
    await seedRequestTarget(to, { minor: false, searchable: false });
    await assertSucceeds(requestTo(from, to, "sr8"));
  }
);

// SR9: a minor may still send a request to anyone.
test(
  "social_requests: a minor can send a request to an adult",
  async () => {
    const from = `sr9-minor-${RUN}`;
    const to = `sr9-adult-${RUN}`;
    await seedDoc(`users/${from}`, { isMinor: true });
    await seedRequestTarget(to, { minor: false, searchable: false });
    await assertSucceeds(requestTo(from, to, "sr9"));
  }
);

// --- recipe_ratings ---

// RR1: age-compliant rater can create a rating.
test(
  "recipe_ratings: age-compliant rater can create a rating",
  async () => {
    const uid = `rr-allow-uid-${RUN}`;
    await assertSucceeds(
      createStamped(
        uid,
        AGE_OK,
        "recipe_ratings",
        `recipe_ratings/recipe-1_${uid}`,
        ratingBody(uid)
      )
    );
  }
);

// RR2: NO ageCompliant claim -> rating create DENIED.
test(
  "recipe_ratings: rater without ageCompliant claim cannot create a rating",
  async () => {
    const uid = `rr-noclaim-uid-${RUN}`;
    await assertFails(
      createStamped(
        uid,
        undefined,
        "recipe_ratings",
        `recipe_ratings/recipe-1_${uid}`,
        ratingBody(uid)
      )
    );
  }
);

// RR3: ageCompliant:false -> rating create DENIED.
test(
  "recipe_ratings: rater with ageCompliant=false cannot create a rating",
  async () => {
    const uid = `rr-false-uid-${RUN}`;
    await assertFails(
      createStamped(
        uid,
        { ageCompliant: false },
        "recipe_ratings",
        `recipe_ratings/recipe-1_${uid}`,
        ratingBody(uid)
      )
    );
  }
);

async function run(): Promise<void> {
  console.log("BUT-1386 (ADR-0002): age-gate rules tests\n");
  console.log("=============================\n");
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
