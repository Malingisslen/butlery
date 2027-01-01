/**
 * BUT-2414: the message, realtime and legacy fixtures for
 * `erasure-residue.test.ts`, in the shape `_erasure-residue-cases.ts`
 * describes.
 */

import { FakeFirestore } from "./_fake-firestore";
import { OTHER, STRAY, SectionCase, T0, T0_ISO, THIRD, UID } from "./_erasure-residue-cases";
import { stageFile } from "./_erasure-residue-bucket";
import { hashUid } from "../shared/hash-uid";

function many(db: FakeFirestore, n: number, path: (i: number) => string, data: object): void {
  for (let i = 0; i < n; i++) db.seed(path(i), { ...data });
}

function expect(cond: boolean, msg: string): void {
  if (!cond) throw new Error(msg);
}

const ROWS = 2001;

export const CASES_2: SectionCase[] = [
  {
    section: "ingredient_change_requests",
    idKey: "id",
    rows: ["icr1", "icr2", "icr3", "icr5", "icr6"],
    seed: (db) => {
      db.seed("ingredient_change_requests/icr1", {
        ingredientId: "tomat", status: "withdrawn", createdBy: UID, withdrawnBy: OTHER,
        createdAt: T0, withdrawnAt: T0, note: "rätta allergen", ...STRAY,
        changes: {
          properties: { old: ["gluten", 3], new: [], ...STRAY },
          avg_price_sek: { old: 12.5, new: 14 },
          swedish: { old: "Tomat", new: "Tomater" },
          bogus_column: { old: "x", new: "y" },
        },
      });
      db.seed("ingredient_change_requests/icr2", {
        ingredientId: "lok", status: "withdrawn", createdBy: OTHER, withdrawnBy: UID,
        withdrawnAt: T0, note: "deras text", changes: { swedish: { old: "a", new: "b" } }, ...STRAY,
      });
      db.seed("ingredient_change_requests/icr3", {
        ingredientId: "gurka", status: "conflict", createdBy: UID, withdrawnBy: UID, ...STRAY,
        prNumber: 9, reason: "csv-mismatch",
        csvValue: { swedish: "Gurka", properties: ["plant-based", 4], verified_by: "x", ...STRAY },
      });
      db.seed("ingredient_change_requests/icr4", { ingredientId: "x", createdBy: OTHER });
      db.seed("ingredient_change_requests/icr5", {
        kind: "nutrition", rowKey: "fake-food|dl", sig: "0123456789ab", action: "edit", comment: "min text",
        edit: { foodId: "12", state: "ra", gPerDl: "140", units: "st:60", ...STRAY },
        status: "conflict", reason: "row-changed", csvValue: { "fake-food|dl": "ba9876543210", nested: { a: 1 } },
        createdBy: UID, createdAt: T0, ...STRAY,
      });
      db.seed("ingredient_change_requests/icr6", {
        kind: "nutrition", rowKey: "other-food|st", sig: "0123456789ab", action: "fel", comment: "deras text",
        status: "withdrawn", createdBy: OTHER, withdrawnBy: UID, withdrawnAt: T0, ...STRAY,
      });
    },
    check: ([own, theirs, both, nutrition, theirNutrition]) => {
      expect(own.created_by_you === true && own.withdrawn_by_you === false, "own flags");
      expect(own.note === "rätta allergen" && own.createdAt === T0_ISO, "own fields");
      expect(!("createdBy" in own) && !("withdrawnBy" in own), "no uid fields");
      const changes = own.changes as Record<string, Record<string, unknown>>;
      expect(JSON.stringify(Object.keys(changes).sort()) === '["avg_price_sek","properties","swedish"]', "rules columns only");
      expect(JSON.stringify(changes.properties) === '{"old":["gluten"],"new":[]}', "list change");
      expect(changes.avg_price_sek.old === 12.5 && changes.swedish.new === "Tomater", "scalar changes");
      expect(
        JSON.stringify(theirs) ===
          `{"id":"icr2","ingredientId":"lok","status":"withdrawn","withdrawnAt":"${T0_ISO}","created_by_you":false,"withdrawn_by_you":true}`,
        `a withdrawn-only row carries none of the other admin's proposal: ${JSON.stringify(theirs)}`,
      );
      expect(both.created_by_you === true && both.withdrawn_by_you === true, "both flags");
      expect(both.prNumber === 9 && both.reason === "csv-mismatch", "server fields exported");
      expect(
        JSON.stringify(both.csvValue) === '{"swedish":"Gurka","properties":["plant-based"]}',
        `csvValue keeps rules columns only: ${JSON.stringify(both.csvValue)}`,
      );
      expect(
        JSON.stringify(nutrition) ===
          '{"id":"icr5","kind":"nutrition","rowKey":"fake-food|dl","sig":"0123456789ab","action":"edit",' +
            `"comment":"min text","status":"conflict","createdAt":"${T0_ISO}","reason":"row-changed",` +
            '"edit":{"foodId":"12","state":"ra","gPerDl":"140","units":"st:60"},' +
            '"csvValue":{"fake-food|dl":"ba9876543210"},"created_by_you":true,"withdrawn_by_you":false}',
        `a nutrition proposal exports its verdict and the conflict's signature: ${JSON.stringify(nutrition)}`,
      );
      expect(
        JSON.stringify(theirNutrition) ===
          `{"id":"icr6","kind":"nutrition","rowKey":"other-food|st","status":"withdrawn","withdrawnAt":"${T0_ISO}",` +
            '"created_by_you":false,"withdrawn_by_you":true}',
        `a withdrawn nutrition proposal names its row, not the other admin's verdict: ${JSON.stringify(theirNutrition)}`,
      );
    },
    overCap: (db) => many(db, ROWS, (i) => `ingredient_change_requests/x${i}`, { createdBy: UID }),
  },
  {
    section: "ingredient_change_runs",
    idKey: "id",
    rows: ["run1"],
    seed: (db) => {
      db.seed("ingredient_change_runs/run1", {
        adminUidHash: hashUid(UID), ranAt: T0, prNumber: 7, ...STRAY,
        counts: { applied: 2, conflicts: 1, rejected: 0, reopened: 0, skipped: 0, ...STRAY },
        nutritionPrNumber: 11, nutritionErrorCode: null,
        nutritionCounts: { applied: 1, conflicts: 0, rejected: 0, reopened: 0, merged: 2, skipped: 0, ...STRAY },
      });
      db.seed("ingredient_change_runs/run2", { adminUidHash: hashUid(OTHER), prNumber: 8 });
    },
    check: ([run]) => {
      expect(!("adminUidHash" in run), "no hash exported");
      expect(run.prNumber === 7 && run.ranAt === T0_ISO, "run fields");
      expect(JSON.stringify(run.counts) === '{"applied":2,"conflicts":1,"rejected":0,"reopened":0,"skipped":0}', "counts");
      expect(run.nutritionPrNumber === 11 && run.nutritionErrorCode === null, "nutrition run fields");
      expect(
        JSON.stringify(run.nutritionCounts) === '{"applied":1,"conflicts":0,"rejected":0,"reopened":0,"merged":2,"skipped":0}',
        "nutrition counts",
      );
    },
    overCap: (db) => many(db, ROWS, (i) => `ingredient_change_runs/x${i}`, { adminUidHash: hashUid(UID) }),
  },
  {
    section: "messages_in_left_conversations",
    idKey: "messageId",
    rows: ["m1", "m4", "p1", "p3"],
    seed: (db) => {
      db.seed("conversations/Cleft", { participantIds: [OTHER] });
      db.seed("conversations/Cin", { participantIds: [UID, OTHER] });
      db.seed("messages/m1", {
        senderId: UID, senderDisplayName: "Me", conversationId: "Cleft", content: "hej",
        type: "text", sentAt: T0, reactions: { heart: [OTHER] }, ...STRAY,
      });
      db.seed("messages/m2", { senderId: UID, conversationId: "Cin", content: "kvar" });
      db.seed("messages/m3", { senderId: OTHER, conversationId: "Cleft", content: "deras" });
      db.seed("messages/m4", { senderId: UID, conversationId: "Cgone", content: "borta" });
      db.seed("messages/p1", {
        senderId: UID, conversationId: "Cleft", type: "poll", content: "Omröstning", ...STRAY,
        metadata: {
          poll: {
            creatorId: UID, question: "Vad äter vi?", isClosed: false, ...STRAY,
            options: [{ id: "o1", text: "Pasta", voterIds: [OTHER], ...STRAY }],
          },
        },
      });
      db.seed("messages/p2", {
        senderId: UID, conversationId: "Cin", type: "poll",
        metadata: { poll: { creatorId: UID, question: "Stannar" } },
      });
      // Planted: any sender can write the requester's uid into poll.creatorId.
      db.seed("conversations/Cx", { participantIds: [OTHER, THIRD] });
      db.seed("messages/p3", {
        senderId: OTHER, conversationId: "Cx", type: "poll", content: "deras text",
        metadata: { poll: { creatorId: UID, question: "Deras fråga" } },
      });
    },
    check: ([m1, , p1, p3]) => {
      expect(m1.content === "hej" && m1.sentAt === T0_ISO && m1.type === "text", "message fields");
      expect(m1.sent_by_you === true && !("poll" in m1), "plain message");
      expect(!("senderDisplayName" in m1) && !("reactions" in m1), "no name, no reactions");
      const poll = p1.poll as Record<string, unknown>;
      expect(poll.question === "Vad äter vi?", "poll question");
      expect(JSON.stringify(poll.options) === '[{"id":"o1","text":"Pasta"}]', "options without voters");
      expect(
        JSON.stringify(p3) ===
          '{"messageId":"p3","sent_by_you":false,"names_you_as_poll_creator":true}',
        "a planted row carries none of the planter's message",
      );
    },
    overCap: (db) => {
      db.seed("conversations/Cleft", { participantIds: [OTHER] });
      many(db, 5001, (i) => `messages/x${i}`, { senderId: UID, conversationId: "Cleft" });
    },
  },
  {
    section: "realtime_menus",
    idKey: "menuId",
    rows: ["M1", "M2", "M3"],
    seed: (db) => {
      db.seed("realtime_menus/M1", {
        ownerId: UID, ownerDisplayName: "Me", participants: { [OTHER]: "edit" },
        participantIds: [UID, OTHER], data: { dishes: ["x"] }, createdAt: T0, lastEditedBy: UID,
        ...STRAY,
      });
      db.seed("realtime_menus/M2", {
        ownerId: OTHER, ownerDisplayName: "Them", lastEditedBy: UID,
        lastEditedByDisplayName: "Me", participantIds: [OTHER], ...STRAY,
      });
      db.seed("realtime_menus/M3", {
        ownerId: OTHER, participantIds: [OTHER, UID],
        participants: { [UID]: "view", [OTHER]: "owner" }, ...STRAY,
      });
      db.seed("realtime_menus/M4", { ownerId: OTHER, participantIds: [OTHER] });
    },
    check: ([m1, m2, m3]) => {
      expect(JSON.stringify(m1.relation) === '["owner"]', "an owned menu is not also joined or edited");
      expect(m1.ownerDisplayName === "Me" && !("data" in m1) && !("participants" in m1), "owner fields");
      expect(JSON.stringify(m2.relation) === '["last_editor"]' && m2.lastEditedBy === UID, "editor");
      expect(!("ownerDisplayName" in m2), "the owner's name is not the requester's");
      expect(m3.permission === "view", "own permission");
    },
    overCap: (db) => many(db, ROWS, (i) => `realtime_menus/o${i}`, { ownerId: UID }),
  },
  {
    section: "realtime_menu_votes",
    idKey: "voteId",
    rows: ["v1"],
    seed: (db) => {
      db.seed("realtime_menus/M3", { ownerId: OTHER, participantIds: [OTHER, UID] });
      db.seed("realtime_menus/M3/votes/v1", { votes: { [UID]: "o1", [OTHER]: "o2" }, ...STRAY });
      db.seed("realtime_menus/M3/votes/v2", { votes: { [OTHER]: "o2" } });
      db.seed("realtime_menus/M1", { ownerId: UID, participantIds: [UID] });
      db.seed("realtime_menus/M1/votes/v3", { votes: { [UID]: "o9" } });
    },
    check: ([row]) => expect(row.optionId === "o1" && row.menuId === "M3", "own choice only"),
    overCap: (db) => {
      db.seed("realtime_menus/M3", { ownerId: OTHER, participantIds: [UID] });
      many(db, ROWS, (i) => `realtime_menus/M3/votes/v${i}`, { votes: { [UID]: "o" } });
    },
  },
  {
    section: "realtime_presence",
    idKey: "resourceId",
    rows: ["M1", "R1"],
    seed: (db) => {
      db.seed("realtime_resources/R1", { ownerId: OTHER, participantIds: [UID, OTHER] });
      db.seed(`realtime_resources/R1/presence/${UID}`, { displayName: "Me", lastSeen: T0, ...STRAY });
      db.seed(`realtime_resources/R1/presence/${OTHER}`, { displayName: "Them" });
      db.seed("realtime_menus/M1", { ownerId: UID, participantIds: [UID] });
      db.seed(`realtime_menus/M1/presence/${UID}`, { displayName: "Me", isActive: true });
      db.seed("realtime_resources/R9", { ownerId: OTHER, participantIds: [OTHER] });
      db.seed(`realtime_resources/R9/presence/${UID}`, { displayName: "Left" });
    },
    check: ([m1, r1]) => {
      expect(m1.collection === "realtime_menus" && r1.collection === "realtime_resources", "collections");
    },
    overCap: (db) => many(db, ROWS, (i) => `realtime_resources/o${i}`, { ownerId: UID }),
  },
  {
    section: "realtime_resources_last_edited",
    idKey: "resourceId",
    rows: ["R2"],
    seed: (db) => {
      db.seed("realtime_resources/R2", {
        ownerId: OTHER, ownerDisplayName: "Them", lastEditedBy: UID,
        lastEditedByDisplayName: "Me", lastEditedAt: T0, ...STRAY,
      });
      db.seed("realtime_resources/R3", { ownerId: UID, lastEditedBy: UID });
      db.seed("realtime_resources/R4", { ownerId: OTHER, lastEditedBy: THIRD });
    },
    overCap: (db) =>
      many(db, ROWS, (i) => `realtime_resources/e${i}`, { ownerId: OTHER, lastEditedBy: UID }),
  },
  {
    section: "legacy_recipes",
    idKey: "recipeId",
    rows: ["r1"],
    seed: (db) => {
      db.seed("recipes/r1", { userId: UID, title: "Gammal", ...STRAY });
      db.seed("recipes/r2", { userId: OTHER, title: "Deras" });
    },
    overCap: (db) => many(db, ROWS, (i) => `recipes/x${i}`, { userId: UID }),
  },
  {
    section: "legacy_shopping_lists",
    idKey: "listId",
    rows: ["L1", "L2"],
    seed: (db) => {
      db.seed(`users/${UID}/shopping_lists/L1`, { name: "Gammal lista", ...STRAY });
      db.seed(`users/${UID}/shopping_lists/L1/items/i1`, { name: "Mjölk", ...STRAY });
      // A parent that is gone still has its items, which `listDocuments` reaches.
      db.seed(`users/${UID}/shopping_lists/L2/items/i2`, { name: "Ägg" });
      db.seed(`users/${OTHER}/shopping_lists/L3`, { name: "Deras" });
    },
    check: ([l1, l2]) => {
      expect(JSON.stringify(l1.items) === '[{"itemId":"i1","name":"Mjölk"}]', "items projected");
      expect((l2.items as unknown[]).length === 1, "orphaned items found");
    },
    overCap: (db) => many(db, ROWS, (i) => `users/${UID}/shopping_lists/l${i}`, { name: "x" }),
  },
  {
    section: "legacy_comments",
    idKey: "commentId",
    rows: ["c1"],
    seed: (db) => {
      db.seed("users/u2/recipes/r/comments/c1", { commentedBy: UID, text: "Gott", ...STRAY });
      db.seed("users/u2/recipes/r/comments/c2", { commentedBy: OTHER, text: "Deras" });
    },
    overCap: (db) => many(db, ROWS, (i) => `users/u2/recipes/r${i}/comments/c`, { commentedBy: UID }),
  },
  {
    section: "legacy_ratings",
    idKey: "ratingId",
    rows: ["g1"],
    seed: (db) => {
      db.seed("users/u2/recipes/r/ratings/g1", { ratedBy: UID, rating: 4, ...STRAY });
      db.seed("users/u2/recipes/r/ratings/g2", { ratedBy: OTHER, rating: 1 });
    },
    overCap: (db) => many(db, ROWS, (i) => `users/u2/recipes/r${i}/ratings/g`, { ratedBy: UID }),
  },
  {
    section: "legacy_menus_received",
    idKey: "menuId",
    rows: ["mn1"],
    seed: (db) => {
      db.seed("menus/mn1", { sharedToUserIds: [UID], sharedByUserId: OTHER, title: "Deras", ...STRAY });
      db.seed("menus/mn2", { sharedToUserIds: [OTHER] });
    },
    check: ([row]) => expect(Object.keys(row).join() === "menuId", "only the id"),
    overCap: (db) => many(db, ROWS, (i) => `menus/x${i}`, { sharedToUserIds: [UID] }),
  },
  {
    section: "legacy_shared_with",
    idKey: "shareId",
    rows: ["sw1"],
    seed: (db) => {
      db.seed("shared_content/sw1", { sharedWith: [UID], sharedByUserId: OTHER, ...STRAY });
      db.seed("shared_content/sw2", { sharedWith: [OTHER] });
    },
    check: ([row]) => expect(Object.keys(row).join() === "shareId", "only the id"),
    overCap: (db) => many(db, ROWS, (i) => `shared_content/x${i}`, { sharedWith: [UID] }),
  },
  {
    section: "storage_files",
    idKey: "path",
    rows: ["feedback/shot.png", "quarantine/recipes/r2/x.jpg", "recipes/r1/photo.jpg"],
    seed: (db) => {
      // BUT-818: the user's quarantined images are listed too, marked as such.
      stageFile(db, `quarantine/users/${UID}/recipes/r2/x.jpg`);
      stageFile(db, `quarantine/users/${OTHER}/y.jpg`);
      // BUT-2788: the user's feedback screenshots are erased and listed too.
      stageFile(db, `feedback/${UID}/shot.png`);
      stageFile(db, `feedback/${OTHER}/other.png`);
      stageFile(db, `users/${UID}/recipes/r1/photo.jpg`, {
        size: "123",
        contentType: "image/jpeg",
        timeCreated: T0_ISO,
        updated: T0_ISO,
        mediaLink: "stray-value",
        metadata: { firebaseStorageDownloadTokens: "token-secret" },
      });
      stageFile(db, `users/${UID}/recipes/`);
      stageFile(db, `users/${UID}x/sibling.jpg`);
      stageFile(db, `users/${OTHER}/theirs.jpg`);
    },
    check: (rows) => {
      const row = rows.find((r) => r.path === "recipes/r1/photo.jpg");
      expect(
        JSON.stringify(row) ===
          JSON.stringify({
            path: "recipes/r1/photo.jpg",
            size: 123,
            contentType: "image/jpeg",
            timeCreated: T0_ISO,
            updated: T0_ISO,
          }),
        `the five fields only: ${JSON.stringify(row)}`,
      );
    },
    overCap: (db) => {
      for (let i = 0; i < ROWS; i++) stageFile(db, `users/${UID}/f${i}.jpg`);
    },
  },
];
