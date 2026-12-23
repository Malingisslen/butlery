/**
 * What follows a suggestion to a recipe, against the Firestore emulator:
 * who is told, and which of its photos are deleted.
 *
 * Prerequisite: Firestore emulator running locally
 * (`bash .claude/hooks/ensure-firestore-emulator.sh`).
 * Run: npx ts-node src/__tests__/recipe-suggestion-written.integration.test.ts
 */
const PROJECT_ID = "butlery-recipe-suggestion-written-integration";
const BUCKET = "butlery-test.appspot.com";
process.env.FIRESTORE_EMULATOR_HOST = "127.0.0.1:8080";
process.env.GCLOUD_PROJECT = PROJECT_ID;

import { Timestamp, getFirestore } from "firebase-admin/firestore";
import { getApps, initializeApp } from "firebase-admin/app";
if (getApps().length === 0) initializeApp({ projectId: PROJECT_ID, storageBucket: BUCKET });

import {
  MAX_SUGGESTION_ROWS,
  SuggestionPhotosLeftError,
  deleteDroppedSuggestionPhotos,
} from "../cleanup/suggestion-photos";
import { InboxRow } from "../notifications/recipient-inbox";
import { endSeat } from "../recipes/end-invited-seat";
import {
  SuggestionWrite,
  handleSuggestionWritten,
  onRecipeSuggestionWritten,
  tellAboutSuggestion,
} from "../recipes/on-recipe-suggestion-written";

const db = getFirestore();
const RUN = Date.now().toString(36);
type Data = Record<string, unknown>;

let passed = 0;
let failed = 0;
function check(name: string, ok: boolean, detail?: unknown): void {
  if (ok) passed++;
  else failed++;
  console.log(`  ${ok ? "PASS" : "FAIL"}  ${name}`);
  if (!ok && detail !== undefined) console.log(`        ${JSON.stringify(detail)}`);
}

interface Scene {
  owner: string;
  guest: string;
  id: string;
  copy: string;
  row: Data;
}

const ACCEPTED_AT = Timestamp.fromMillis(Date.now() - 3_600_000);

/** An owner, someone invited who said yes, and that person's pending suggestion. */
async function scene(tag: string): Promise<Scene> {
  const [owner, guest] = [`owner${tag}${RUN}`, `guest${tag}${RUN}`];
  const id = `sug${tag}${RUN}`;
  const copy = `users/${guest}/invited_recipes/${owner}_r1`;
  const row = {
    recipeId: "r1", ownerId: owner, suggesterId: guest, status: "pending",
    suggestion: { recipe: { core: { title: "Köp mina kakor" } } },
    createdAt: Timestamp.now(), expiresAt: Timestamp.fromMillis(Date.now() + 7 * 86_400_000),
  };
  await Promise.all([
    db.doc(`public_profiles/${owner}`).set({ displayName: "Malin" }),
    db.doc(`public_profiles/${guest}`).set({ displayName: "Anna" }),
    db.doc(copy).set({
      ownerId: owner, recipeId: "r1", state: "active", core: { title: "Lasagne" }, acceptedAt: ACCEPTED_AT,
    }),
    db.doc(`recipe_suggestions/${id}`).set(row),
  ]);
  return { owner, guest, id, copy, row };
}

let events = 0;
const event = (s: Scene, before: Data | null, after: Data | null): SuggestionWrite =>
  ({ suggestionId: s.id, before, after, eventId: `e${++events}${RUN}`, atMs: Date.now() });

/** Stores [change] on the row, and tells of it. */
async function change(s: Scene, extra: Data, pushes: InboxRow[] = []) {
  const after = { ...s.row, ...extra };
  await db.doc(`recipe_suggestions/${s.id}`).set(after);
  const write = event(s, s.row, after);
  return { write, outcome: await tellAboutSuggestion(db, write, async (r) => void pushes.push(r)) };
}

async function told(uid: string): Promise<Data[]> {
  const rows = await db.collection("notification_history").where("userId", "==", uid).get();
  return rows.docs.map((d) => d.data());
}
const text = (row: Data | undefined) => (row?.data as Data | undefined) ?? {};

async function notices(): Promise<void> {
  const s = await scene("new");
  const pushes: InboxRow[] = [];
  const made = event(s, null, s.row);
  const push = async (r: InboxRow) => void pushes.push(r);
  await tellAboutSuggestion(db, made, push);
  const again = await tellAboutSuggestion(db, made, push);
  const rows = await told(s.owner);
  check("a new suggestion tells the owner once, however often it is delivered",
    rows.length === 1 && pushes.length === 1 && again === "not_sent", { rows, again });
  check("in fixed words, with the owner's title and never the suggester's text",
    text(rows[0]).title === "Anna föreslår en ändring" && text(rows[0]).body === "Lasagne" &&
      !JSON.stringify(rows).includes("kakor"), rows);
  check("the notice opens the recipe and names its sender",
    text(rows[0]).route === "/recipe" && text(rows[0]).targetId === "r1" &&
      text(rows[0]).notificationType === "recipe_suggestion" && rows[0].senderId === s.guest &&
      rows[0].category === "collaboration", rows);
  const both = event(s, null, s.row);
  await Promise.all([tellAboutSuggestion(db, both, push), tellAboutSuggestion(db, both, push)]);
  check("two deliveries at once give one row and one push",
    (await told(s.owner)).length === 2 && pushes.length === 2, pushes.length);

  const r = await scene("replaced");
  await change(r, { replacedAt: Timestamp.now() });
  check("a newer version tells the owner", text((await told(r.owner))[0]).title === "Anna har uppdaterat sitt förslag");
  check("a write that changes nothing of note tells nobody",
    (await change(await scene("same"), { expiresAt: Timestamp.now() })).outcome === "none");

  for (const [status, title] of [
    ["accepted", "Malin har använt ditt förslag"], ["dismissed", "Malin har avvisat ditt förslag"],
  ]) {
    const d = await scene(status);
    await change(d, { status, decidedAt: Timestamp.now() });
    const [mine] = await told(d.guest);
    check(`${status}: the suggester is told, the owner is not`,
      text(mine).title === title && text(mine).body === "Lasagne" && mine.senderId === d.owner &&
        text(mine).notificationType === "recipe_suggestion_decided" &&
        (await told(d.owner)).length === 0, mine);
  }

  const en = await scene("english");
  await db.doc(`users/${en.owner}/settings/preferences`).set({ preferredLocale: "en" });
  await tellAboutSuggestion(db, event(en, null, en.row), push);
  check("in the reader's language", text((await told(en.owner))[0]).title === "Anna suggests a change");
}

/** Each differs from the notice that is sent in one thing. */
async function silent(): Promise<void> {
  const cases: [string, string, (s: Scene) => Promise<unknown>][] = [
    ["an ordinary member with no copy", "no_live_copy", (s) => db.doc(s.copy).delete()],
    ["a copy of a recipe in the trash", "no_live_copy", (s) => db.doc(s.copy).update({ state: "trashed" })],
    ["a copy from an invitation accepted since", "no_live_copy",
      (s) => db.doc(s.copy).update({ acceptedAt: Timestamp.fromMillis(Date.now() + 60_000) })],
    ["the owner has blocked the suggester", "not_sent", (s) => db.doc(`blocks/${s.owner}_${s.guest}`).set({})],
    ["the suggester has blocked the owner", "not_sent", (s) => db.doc(`blocks/${s.guest}_${s.owner}`).set({})],
    ["the owner is being erased", "not_sent",
      (s) => db.doc(`erasures_in_progress/${s.owner}`).set({ startedAtMs: Date.now() })],
    ["the suggester is being erased", "not_sent",
      (s) => db.doc(`erasures_in_progress/${s.guest}`).set({ startedAtMs: Date.now() })],
    ["the suggestion is gone", "not_sent", (s) => db.doc(`recipe_suggestions/${s.id}`).delete()],
    ["the suggestion is decided already", "not_sent",
      (s) => db.doc(`recipe_suggestions/${s.id}`).update({ status: "dismissed" })],
  ];
  for (const [i, [name, outcome, prepare]] of cases.entries()) {
    const s = await scene(`silent${i}`);
    await prepare(s);
    const pushes: InboxRow[] = [];
    const got = await tellAboutSuggestion(db, event(s, null, s.row), async (r) => void pushes.push(r));
    check(`nobody is told: ${name}`,
      got === outcome && pushes.length === 0 && (await told(s.owner)).length === 0, got);
  }

  const m = await scene("memberdecided");
  await db.doc(m.copy).delete();
  check("an ordinary member is not told of the decision either",
    (await change(m, { status: "accepted" })).outcome === "no_live_copy" && (await told(m.guest)).length === 0);
  const g = await scene("deleted");
  check("a deleted suggestion tells nobody", (await tellAboutSuggestion(db, event(g, g.row, null))) === "none");

  // The rest of the day's twenty are of any type.
  const c = await scene("cap");
  await Promise.all(Array.from({ length: 19 }, (_, i) => db.doc(`notification_history/cap${i}${RUN}`).set({
    userId: c.owner, senderId: c.guest, sentAt: Timestamp.now(),
  })));
  const first = (await change(c, { replacedAt: Timestamp.fromMillis(1) })).outcome;
  const next = (await change(c, { replacedAt: Timestamp.fromMillis(2) })).outcome;
  check("the twentieth of a day is sent and the next is not", first === "sent" && next === "over_daily_cap", [first, next]);

  // The real ending: the seat, the copy and the suggestion go together.
  const e = await scene("ends");
  await Promise.all([
    db.doc(`users/${e.owner}/recipes/r1`).set({ core: { title: "Lasagne" } }),
    db.doc(`recipe_invite_members/${e.owner}_r1`).set({
      ownerId: e.owner, recipeId: "r1", memberIds: [e.guest], groupInvites: {},
      seats: { [e.guest]: { since: ACCEPTED_AT, viaGroupId: null } },
    }),
  ]);
  await endSeat(db, { ownerId: e.owner, recipeId: "r1", userId: e.guest }, "withdrawn", {
    accountExists: async () => true,
    push: async () => undefined,
    photos: { copy: async () => ({ url: null, path: null }), remove: async () => undefined },
  });
  const after = (await db.doc(`recipe_suggestions/${e.id}`).get()).data() as Data;
  const outcome = await tellAboutSuggestion(db, event(e, e.row, after));
  const rows = await told(e.guest);
  check("an invitation that ends sends its own notice and nothing about the suggestion",
    after.status === "dismissed" && outcome === "no_live_copy" && rows.length === 1 &&
      text(rows[0]).notificationType === "recipe_invitation_ended", { after: after.status, outcome, rows });
}

const link = (path: string, bucket = BUCKET, host = "https://firebasestorage.googleapis.com") =>
  `${host}/v0/b/${bucket}/o/${encodeURIComponent(path)}?alt=media&token=t`;

/** A bucket that has every file it is asked for. */
function storage(fail = false) {
  const deleted: string[] = [];
  return {
    deleted,
    bucket: {
      name: BUCKET,
      file: (path: string) => ({
        delete: async () => {
          if (fail) throw Object.assign(new Error("down"), { code: 503 });
          deleted.push(path);
        },
        getMetadata: async () => [{ metadata: { firebaseStorageDownloadTokens: "t" } }],
      }),
    },
  };
}

/** A row by [uid] showing [urls], as the app nests it. */
const showing = (uid: string, urls: string[], extra: Data = {}): Data => ({
  recipeId: "r1", ownerId: "o", suggesterId: uid, status: "pending",
  suggestion: { recipe: { core: { title: "x", imageUrls: urls, ...extra } } },
});

async function photos(): Promise<void> {
  let n = 0;
  /** Runs one write; [stored] is what else is in the database when it does. */
  const run = async (
    before: (uid: string) => Data | null, after: (uid: string) => Data | null,
    stored: (uid: string, id: string) => Promise<unknown> = async () => undefined, fail = false,
  ) => {
    const uid = `photo${++n}${RUN}`;
    const id = `psug${n}${RUN}`;
    const now = after(uid);
    if (now) await db.doc(`recipe_suggestions/${id}`).set(now);
    await stored(uid, id);
    const s = storage(fail);
    let outcome: unknown;
    try {
      outcome = await deleteDroppedSuggestionPhotos({ db, bucket: s.bucket }, id, before(uid), now);
    } catch (err) {
      outcome = err;
    }
    return { uid, outcome, files: s.deleted.filter((p) => !p.includes("/thumbnails/")), all: s.deleted };
  };
  const own = (uid: string, name: string) => `users/${uid}/recipes/${name}`;
  const a = (uid: string) => link(own(uid, "suggestion_a.jpg"));
  const b = (uid: string) => link(own(uid, "suggestion_b.jpg"));
  const same = (files: string[], ...want: string[]) => JSON.stringify([...files].sort()) === JSON.stringify(want.sort());

  const gone = await run((u) => showing(u, [a(u), b(u)]), () => null);
  check("a deleted suggestion takes its photos and their thumbnails",
    same(gone.files, own(gone.uid, "suggestion_a.jpg"), own(gone.uid, "suggestion_b.jpg")) &&
      gone.all.includes(`users/${gone.uid}/recipes/thumbnails/suggestion_a_thumb.jpg`), gone);
  const flat = await run((u) => ({ suggesterId: u, suggestion: { thumbnailUrl: a(u) } }), () => null);
  check("also when the recipe lies flat in the suggestion", flat.files.length === 1, flat);
  const swapped = await run((u) => showing(u, [a(u), b(u)]), (u) => showing(u, [b(u)]));
  check("a newer version takes only what it leaves out", same(swapped.files, own(swapped.uid, "suggestion_a.jpg")), swapped);
  for (const status of ["accepted", "dismissed"]) {
    const d = await run((u) => showing(u, [a(u)]), (u) => ({ ...showing(u, [a(u)]), status }));
    check(`${status}: the row still shows its photo, so it stays`, d.outcome === "none" && d.all.length === 0, d);
  }
  check("a new suggestion deletes nothing",
    (await run(() => null, (u) => showing(u, [a(u)]))).all.length === 0);

  const forged: [string, (uid: string) => string][] = [
    ["the owner's photo", () => link("users/o/recipes/suggestion_a.jpg")],
    ["the suggester's own recipe photo", (u) => link(own(u, "a.jpg"))],
    ["a name that only holds the word", (u) => link(own(u, "my_suggestion_a.jpg"))],
    ["a folder with the name", (u) => link(own(u, "suggestion_/a.jpg"))],
    ["another folder of the suggester's", (u) => link(`users/${u}/avatars/suggestion_a.jpg`)],
    ["a path that climbs", (u) => link(`users/${u}/recipes/../../o/recipes/suggestion_a.jpg`)],
    ["another bucket", (u) => link(own(u, "suggestion_a.jpg"), "else.appspot.com")],
    ["another host", (u) => link(own(u, "suggestion_a.jpg"), BUCKET, "https://example.com")],
    ["no link at all", () => "suggestion_a.jpg"],
  ];
  for (const [name, url] of forged) {
    const f = await run((u) => showing(u, [url(u), a(u).replace("suggestion_a", "suggestion_ok")]), () => null);
    check(`refused: ${name}, while the real one beside it goes`,
      same(f.files, own(f.uid, "suggestion_ok.jpg")), f);
  }

  const report = (status: string, type = "recipe_suggestion") => (_u: string, id: string) =>
    db.collection("reports").add({ contentType: type, contentId: id, status });
  for (const status of ["new", "in_review", "actioned"]) {
    const r = await run((u) => showing(u, [a(u)]), () => null, report(status));
    check(`nothing goes while a report is ${status}`, r.outcome === "reported" && r.all.length === 0, r);
  }
  for (const [name, by] of [["closed", report("closed")], ["on something else", report("new", "recipe")]] as const) {
    check(`a report ${name} holds nothing`, (await run((u) => showing(u, [a(u)]), () => null, by)).files.length === 1);
  }

  const elsewhere: [string, (uid: string) => Promise<unknown>][] = [
    ["another of their suggestions", (u) => db.collection("recipe_suggestions").add(showing(u, [a(u)]))],
    ["a recipe of their own", (u) => db.doc(`users/${u}/recipes/mine`).set({ core: { imageUrls: [a(u)] } })],
  ];
  for (const [name, store] of elsewhere) {
    const e = await run((u) => showing(u, [a(u), b(u)]), () => null, store);
    check(`a photo ${name} shows stays, the other goes`, same(e.files, own(e.uid, "suggestion_b.jpg")), e);
  }
  const back = await run((u) => showing(u, [a(u)]), () => null,
    (u, id) => db.doc(`recipe_suggestions/${id}`).set(showing(u, [a(u)])));
  check("a late run leaves a photo that is back in the suggestion", back.all.length === 0, back);
  const many = await run((u) => showing(u, [a(u)]), () => null, (u) => Promise.all(
    Array.from({ length: MAX_SUGGESTION_ROWS }, () => db.collection("recipe_suggestions").add(showing(u, [])))));
  check("with too many rows to check, it stays", many.outcome === "too_many_rows" && many.all.length === 0, many);
  const down = await run((u) => showing(u, [a(u)]), () => null, undefined, true);
  check("a delete that fails is thrown, so the trigger runs again", down.outcome instanceof SuggestionPhotosLeftError, String(down.outcome));
}

async function trigger(): Promise<void> {
  const s = await scene("wired");
  const snap = (data?: Data) => ({ exists: data !== undefined, data: () => data });
  const deliver = (row: Scene, before?: Data, after?: Data) =>
    (onRecipeSuggestionWritten.run as (e: unknown) => Promise<void>)({
      id: `wired${++events}${RUN}`, time: new Date().toISOString(), params: { suggestionId: row.id },
      data: { before: snap(before), after: snap(after) },
    });
  await deliver(s, undefined, s.row);
  check("the trigger tells the owner", (await told(s.owner)).length === 1);
  await db.doc(`recipe_suggestions/${s.id}`).delete();
  await deliver(s, s.row, undefined);
  check("and takes a delete without a word", (await told(s.owner)).length === 1);

  const write = event(s, null, s.row);
  for (const broken of ["tell", "dropPhotos"] as const) {
    const ran: string[] = [];
    const step = (name: string) => async () => {
      ran.push(name);
      if (name === broken) throw new Error(name);
      return "none" as const;
    };
    const err = await handleSuggestionWritten({ tell: step("tell"), dropPhotos: step("dropPhotos") }, write)
      .then(() => null, (e: Error) => e.message);
    check(`a failing ${broken} does not stop the other step, and is thrown`, ran.length === 2 && err === broken, [ran, err]);
  }
}

async function main(): Promise<void> {
  for (const part of [notices, silent, photos, trigger]) {
    console.log(`\n${part.name}`);
    await part();
  }
  console.log(`\n${passed} passed, ${failed} failed`);
  process.exit(failed === 0 ? 0 : 1);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
