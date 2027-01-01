/**
 * BUT-2651: what the people a recipe is shared with read of it. Pure: the
 * allowlist, what counts as a change, and the trigger's step.
 *
 * Run with: npx ts-node src/__tests__/member-recipe-copy.test.ts
 */

import * as fs from "fs";
import * as path from "path";
import { assertGuardTriggersCoverItsDartInputs } from "./_dart-guard-triggers";
import {
  MEMBER_CORE_KEYS,
  OWNER_ONLY_CORE_KEYS,
  REBUILT_CORE_KEYS,
  buildMemberCopy,
  memberCopyChanged,
} from "../recipes/member-recipe-copy";
import { InvitedCopiesFailedError, MemberCopyFailedError, SaveCountFailedError, handleRecipeChange, handleRecipeWritten } from "../recipes/sync-public-recipe";

type Data = Record<string, unknown>;

let run = 0;
let failed = 0;
function check(name: string, ok: boolean, detail?: unknown): void {
  run++;
  if (!ok) failed++;
  console.log(`  ${ok ? "PASS" : "FAIL"}  ${name}${ok || detail === undefined ? "" : ` — ${JSON.stringify(detail)}`}`);
}

const PRIVATE: Data = {
  rating: 2,
  familyAverage: 3.5,
  familyRatingCount: 2,
  familyLowest: 2,
  ownLatestStars: 1,
  personalTags: [{ id: "t", name: "Svärmors" }],
  personalTagIds: ["t"],
  personalTagVersion: 3,
  relatedRecipeIds: ["other"],
  heirloom: { note: "Mormors, hon hatade den" },
  sourceArtefact: { kind: "photo" },
  sourceText: "hela sidan",
  showOnProfile: true,
  showOnProfileChangedAt: 1,
  isFavorite: true,
  cookCount: 7,
  lastCookedAt: 2,
  undoneCookEventId: "e",
  nextWeekAt: 3,
};

function recipe(core: Data = {}, social: Data | null = {}): Data {
  return {
    type: 1,
    rev: 4,
    removedPhotoUrls: ["https://x/y.jpg"],
    realtimeData: { activeEditors: ["o"] },
    core: {
      ...PRIVATE,
      id: "r1",
      title: "Lasagne",
      ingredients: ["2 dl mjölk"],
      tagResult: { generatorVersion: "1", allergens: { milk: "contains" } },
      averageRating: 4.5,
      createdBy: "someone-else",
      updatedAt: 10,
      ...core,
    },
    socialData:
      social === null
        ? null
        : {
          ownerId: "forged",
          ownerDisplayName: "Olle",
          memberPermissions: { o: 2, m: 1 },
          grants: { m: ["group:g"] },
          ...social,
        },
  };
}

function allowlist(): void {
  const copy = buildMemberCopy("o", recipe()) as { core: Data; type: number; socialData: Data } & Data;
  const leaked = Object.keys(PRIVATE).filter((k) => k in copy.core);
  check("no field of the owner's own is in the copy", leaked.length === 0, leaked);
  check("the top level is the recipe's shape and nothing more",
    JSON.stringify(Object.keys(copy).sort()) === JSON.stringify(["core", "socialData", "type"]), Object.keys(copy));
    // BUT-2483: a household's own answers about unknown ingredients.
    const answered = {
      generatorVersion: "2",
      coverage: 0.5,
      household: { answers: { zhoug: "koriander#0" }, coverage: 1, allergenStatus: { mjölk: "free" } },
    };
    const outside = buildMemberCopy("o", recipe({ tagResult: answered }))!.core as Data;
    check("the copy leaves out what the household answered, and keeps the rest of the tags",
      JSON.stringify(outside.tagResult) === JSON.stringify({ generatorVersion: "2", coverage: 0.5 }), outside.tagResult);
    check("the recipe itself is not changed by making the copy", "household" in answered);
  check("content, allergens and the members' average stay",
    copy.core.title === "Lasagne" && copy.core.averageRating === 4.5 &&
      JSON.stringify(copy.core.tagResult) === JSON.stringify((recipe().core as Data).tagResult), copy.core);
  check("the owner is whoever's collection it lies in",
    copy.core.createdBy === "o" && copy.socialData.ownerId === "o", copy);
  check("the member's role stays and how they got in does not",
    JSON.stringify(copy.socialData.memberPermissions) === JSON.stringify({ o: 2, m: 1 }) &&
      !("grants" in copy.socialData), copy.socialData);

  const parts = (buildMemberCopy("o", recipe({
    embeddedParts: [{ heading: "Sås", sourceRecipeId: "secret", sourceTitle: "Sås", status: "gone", scale: 2 }],
  })) as { core: Data }).core.embeddedParts;
  check("a baked-in part keeps its warning and loses its link",
    JSON.stringify(parts) === JSON.stringify([{ heading: "Sås", sourceTitle: "Sås", status: "missing", scale: 2 }]), parts);

  check("not shared, or only with the owner: no copy",
    buildMemberCopy("o", recipe({}, null)) === null &&
      buildMemberCopy("o", recipe({}, { memberPermissions: { o: 2 } })) === null &&
      buildMemberCopy("o", null) === null);
}

function corrections(): void {
  const of = (tagOverrides: unknown) =>
    (buildMemberCopy("o", recipe({ tagOverrides })) as { core: Data }).core.tagOverrides as Data | null;
  const kept = of({
    allergenOverrides: { gluten: "free", milk: "contains", egg: "unknown" },
    dietaryOverrides: { vegan: "free", halal: "contains" },
    addedTags: ["snabb"],
    removedTags: ["dyr"],
    allergenEditedAt: "2026-12-01T10:00:00.000Z",
    lastEditedBy: "o",
  })!;
  check("every allergen correction is read, with its date",
    JSON.stringify(kept.allergenOverrides) ===
      JSON.stringify({ gluten: "free", milk: "contains", egg: "unknown" }) &&
      kept.allergenEditedAt === "2026-12-01T10:00:00.000Z", kept);
  check("of the diets only a CONTAINS is read, and no tag edits",
    JSON.stringify(kept.dietaryOverrides) === JSON.stringify({ halal: "contains" }) &&
      JSON.stringify([kept.addedTags, kept.removedTags]) === "[[],[]]", kept);
  check("corrections that are all the owner's own leave none",
    of({ allergenOverrides: {}, dietaryOverrides: { vegan: "free" }, addedTags: ["x"] }) === null);
}

/** A key the app starts writing must be placed before it can ship. */
function everyWrittenKeyIsPlaced(): void {
  const root = path.resolve(__dirname, "../../..");
  const model = path.join(root, "lib/models/recipe_unified.dart");
  assertGuardTriggersCoverItsDartInputs(root, [model], check);
  const src = fs.readFileSync(model, "utf8");
  const block = (start: string): string => {
    const at = src.indexOf(start);
    return at < 0 ? "" : src.slice(at, src.indexOf("\n  };", at));
  };
  const shared = block("Map<String, dynamic> _sharedContentFields() => {");
  const own = block("Map<String, dynamic> toFirestore() => {\n    'id': id");
  const written = [...(shared + own).matchAll(/'(\w+)':/g)].map((m) => m[1]);
  const placed = new Set<string>([...MEMBER_CORE_KEYS, ...REBUILT_CORE_KEYS, ...OWNER_ONLY_CORE_KEYS]);
  const missing = written.filter((k) => !placed.has(k));
  check("the serializer's keys were found", written.includes("rating") && written.includes("schemaVersion") && shared !== "", written.length);
  check("every core key the app writes is placed", missing.length === 0, missing);
  check("no key is placed twice",
    placed.size === MEMBER_CORE_KEYS.length + REBUILT_CORE_KEYS.length + OWNER_ONLY_CORE_KEYS.length);
}

function changes(): void {
  const before = recipe();
  const changed = (core: Data, social: Data = {}) => memberCopyChanged("o", before, recipe(core, social));
  check("a cook mark, a star and the save time are no change",
    !changed({ cookCount: 8, lastCookedAt: 9, rating: 5, updatedAt: 99 }));
  check("a new title, a verdict and a removed member are",
    changed({ title: "Ny" }) && changed({ tagResult: {} }) && changed({}, { memberPermissions: { o: 2 } }));
  check("the order of a map's keys is no change",
    !changed({}, { memberPermissions: { m: 1, o: 2 } }));
  check("sharing, unsharing and deleting are changes",
    memberCopyChanged("o", recipe({}, null), before) &&
      memberCopyChanged("o", before, recipe({}, null)) &&
      memberCopyChanged("o", before, null));
  check("a recipe nobody shares never is", !memberCopyChanged("o", null, recipe({}, null)));
}

async function trigger(): Promise<void> {
  const go = async (opts: { member?: boolean; public?: boolean; gone?: boolean; seats?: boolean; saves?: boolean }, before: Data | null, after: Data | null) => {
    const order: string[] = [];
    let error: unknown = null;
    try {
      await handleRecipeWritten({
        markHouseholdIndex: async () => "unchanged",
        deleteRemovedPhotos: async () => undefined,
        syncPublicCopy: async () => {
          order.push("public");
          if (opts.public) throw new Error("photos pending");
        },
        syncMemberCopy: async () => {
          order.push("member");
          if (opts.member) throw new Error("down");
        },
        syncInvitedCopies: async () => (opts.gone ? "gone" as const : "none" as const),
        endLink: async () => undefined,
        endInvitedSeats: async (_uid, _recipeId, last) => {
          order.push(`end:${String((last.core as Data).title)}`);
          if (opts.seats) throw new Error("down");
        },
        recountSaves: async (from) => {
          order.push(`saves:${from.ownerId}/${from.recipeId}`);
          if (opts.saves) throw new Error("down");
        },
      }, "o", "r1", before, after);
    } catch (e) {
      error = e;
    }
    return { order: order.join(), error };
  };
  // The profile copy runs too: the recipe asks for the profile.
  const failing = await go({ member: true }, null, recipe());
  check("a failed member copy lets the profile copy run, then rejects for a retry",
    failing.order === "member,public" && failing.error instanceof MemberCopyFailedError, failing);
  const both = await go({ public: true }, null, recipe());
  check("a throwing profile copy does not stop the member copy",
    both.order === "member,public" && (both.error as Error).message === "photos pending", both);
  const savedCopy = { ...recipe(), copiedFromUserId: "anna", copiedFromRecipeId: "r9" };
  const uncounted = await go({ saves: true }, null, savedCopy);
  check("a failed count of saves comes after the profile copy, then rejects for a retry",
    uncounted.order === "member,public,saves:anna/r9" && uncounted.error instanceof SaveCountFailedError, uncounted);
  const rated = await go({}, recipe({ showOnProfile: false }), recipe({ showOnProfile: false, rating: 5 }));
  const last = recipe({ title: "Sista", showOnProfile: false }, null);
  const deleted = await go({ gone: true }, last, null);
  check("deleting the recipe ends the invitations with the version that was deleted",
    deleted.order === "end:Sista" && deleted.error === null, deleted);
  const late = await go({ gone: true }, recipe({ title: "Först", showOnProfile: false }, null), last);
  check("a late run for an edit leaves that to the delete's own run",
    late.order === "" && late.error === null, late);
  const seats = await go({ gone: true, seats: true }, last, null);
  check("a seat that could not end asks for a retry",
    seats.error instanceof InvitedCopiesFailedError, seats);
  check("the owner's own rating starts nothing", rated.order === "" && rated.error === null, rated);
}

async function deletionDelivery(): Promise<void> {
  const last = recipe();
  let marks = 0, seats = 0, cleanups = 0;
  let failProfile = false, failCleanup = false, failSeats = false;
  const runDelivery = (after: Data | null) => handleRecipeChange({
    markHouseholdIndex: async () => { marks++; return "marked"; },
    deleteRemovedPhotos: async () => undefined,
    syncPublicCopy: async () => { if (failProfile) throw new Error("profile"); },
    syncMemberCopy: async () => undefined,
    syncInvitedCopies: async () => "gone",
    endInvitedSeats: async (owner, id, doc) => {
      if (doc !== last || owner !== "o" || id !== "r") throw new Error("wrong snapshot");
      seats++;
      if (failSeats) throw new Error("seats");
    },
    endLink: async () => undefined,
    recountSaves: async () => undefined,
  }, "o", "r", last, after, async (doc, finish) => {
    cleanups++;
    if (doc !== last) throw new Error("wrong document");
    await finish();
    if (failCleanup) throw new Error("cleanup");
  });
  await runDelivery(recipe({title: "Changed"}));
  check("edits never invoke deletion cleanup", cleanups === 0 && seats === 0);
  marks = 0;
  await runDelivery(null);
  check("a delete marks once, ends seats once and cleans once",
    marks === 1 && seats === 1 && cleanups === 1);
  const retry = async (reason: string) => {
    let rejected = false;
    try { await runDelivery(null); } catch { rejected = true; }
    check(reason + " requests redelivery", rejected);
  };
  failProfile = true;
  await retry("profile failure");
  check("cleanup still runs after a failed public copy", cleanups === 2 && seats === 2);
  failProfile = false;
  failSeats = true;
  await retry("failed copy to invitees");
  check("a failed copy attempt is shared until retry", cleanups === 3 && seats === 3);
  failSeats = false;
  failCleanup = true;
  await retry("cleanup failure");
  failCleanup = false;
  await runDelivery(null);
  check("redelivery retries each step once", cleanups === 5 && seats === 5 && marks === 5);
}

async function main(): Promise<void> {
  allowlist();
  corrections();
  everyWrittenKeyIsPlaced();
  changes();
  await trigger();
  await deletionDelivery();
  console.log(`\n${run - failed}/${run} passed`);
  if (failed > 0) process.exit(1);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
