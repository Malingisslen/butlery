/**
 * BUT-2644: the recipient's notification list is written by the server.
 *
 * Covers which outcomes leave a row, the row's shape, what a client may ask to
 * send, the server-written text of a request from a non-friend, the recipient's
 * category choices, the daily limit per pair, and what blocking and account
 * deletion take out of a list.
 *
 * Run with: npm run test:notification-inbox
 */

import { isDeepStrictEqual } from "util";
import { getApps, initializeApp } from "firebase-admin/app";
import { Firestore, Timestamp } from "firebase-admin/firestore";

if (!getApps().length) {
  initializeApp({ projectId: "butlery-test-notification-inbox" });
}

import { __setFirestoreForTest } from "../middleware/rate_limiter";
import {
  assertBatchValid,
  dispatchNotification,
  DispatchOptions,
  sendNotification,
} from "../notifications/send-notification";
import {
  deleteRowsFromSender,
  INBOX_RETENTION_DAYS,
  MAX_ROWS_PER_PAIR_PER_DAY,
  pairIsOverDailyCap,
  writeInboxRow,
} from "../notifications/recipient-inbox";
import { buildRequestNotification } from "../notifications/request-notification";
import {
  CLIENT_CATEGORY_DEFAULTS,
  ClientNotificationCategory,
  PushSkipReason,
  sendPushToUserRespectingPreferences,
} from "../shared/preference-aware-push";
import type { GateAction, GateOpts } from "../shared/notification-gate";
import { deleteNotificationAnalytics } from "../account/cascade/own-account-data";
import { probeNotificationDelivery } from "../account/cascade/residual-probe-owner-keyed";
import { assertEqual, runTests, UnitCase } from "./_unit-runner";

const ME = "sender-uid";
const YOU = "recipient-uid";
const NOW = new Date("2026-12-22T10:00:00Z");
const DAY_MS = 24 * 60 * 60 * 1000;

function assertDeep(actual: unknown, expected: unknown, msg: string): void {
  if (!isDeepStrictEqual(actual, expected)) {
    throw new Error(
      `${msg}: expected ${JSON.stringify(expected)}, got ${JSON.stringify(actual)}`
    );
  }
}

async function refusedWith(run: () => unknown, code: string, msg: string) {
  try {
    await run();
  } catch (err) {
    assertEqual((err as { code?: string }).code, code, msg);
    return;
  }
  throw new Error(`${msg}: nothing was thrown`);
}

// --- a small Firestore --------------------------------------------------------

type Doc = Record<string, unknown>;

/** Documents by path; `where` (== and >), `limit`, `count` and batch delete. */
function memoryDb(seed: Record<string, Doc> = {}) {
  const docs = new Map<string, Doc>(Object.entries(seed));
  const field = (data: Doc | undefined, name: string): unknown =>
    name.split(".").reduce<unknown>((v, k) => (v as Doc | undefined)?.[k], data);
  const comparable = (v: unknown) => (v instanceof Timestamp ? v.toMillis() : v);
  let autoId = 0;

  const snapshot = (path: string) => ({
    id: path.split("/").pop() as string,
    ref: docRef(path),
    exists: docs.has(path),
    data: () => docs.get(path),
    get: (name: string) => field(docs.get(path), name),
  });
  const docRef = (path: string) => ({
    path,
    id: path.split("/").pop() as string,
    get: async () => snapshot(path),
    set: async (data: Doc) => void docs.set(path, data),
    delete: async () => void docs.delete(path),
    collection: (name: string) => collectionRef(`${path}/${name}`),
  });
  const query = (
    path: string,
    filters: [string, string, unknown][],
    max: number
  ) => {
    const found = () =>
      [...docs.keys()]
        .filter((p) => p.startsWith(`${path}/`) && p.split("/").length === path.split("/").length + 1)
        .filter((p) =>
          filters.every(([name, op, value]) => {
            const stored = comparable(field(docs.get(p), name));
            if (op === "==") return stored === comparable(value);
            if (op === ">") return (stored as number) > (comparable(value) as number);
            throw new Error(`unmodelled operator ${op}`);
          })
        )
        .slice(0, max);
    return {
      where: (name: string, op: string, value: unknown) =>
        query(path, [...filters, [name, op, value]], max),
      limit: (n: number) => query(path, filters, n),
      count: () => ({ get: async () => ({ data: () => ({ count: found().length }) }) }),
      get: async () => {
        const hits = found().map(snapshot);
        return { docs: hits, size: hits.length, empty: hits.length === 0 };
      },
    };
  };
  const collectionRef = (path: string) => ({
    ...query(path, [], Number.MAX_SAFE_INTEGER),
    doc: (id?: string) => docRef(`${path}/${id ?? `auto-${++autoId}`}`),
  });

  const db = {
    collection: collectionRef,
    batch: () => {
      const paths: string[] = [];
      return {
        delete: (ref: { path: string }) => void paths.push(ref.path),
        commit: async () => paths.forEach((p) => docs.delete(p)),
      };
    },
  } as unknown as Firestore;
  return { db, docs };
}

// --- dispatch -----------------------------------------------------------------

interface Stage {
  gate?: GateAction;
  /** Why the preference-aware send holds the push back. */
  push?: PushSkipReason;
  overCap?: (senderId: string, userId: string) => Promise<boolean>;
  rowFails?: boolean;
}

function stage(options: Stage = {}) {
  const push = options.push ?? "sent";
  const list = memoryDb();
  const gated: GateOpts[] = [];
  const pushed: { category: string; data: Record<string, string>; title: string; body: string }[] = [];
  const silent: unknown[] = [];
  let nextRow = 0;

  const failingDb = {
    collection: () => ({
      doc: () => ({
        set: async () => {
          throw new Error("firestore unavailable");
        },
      }),
    }),
  } as unknown as Firestore;

  const deps: Partial<DispatchOptions> = {
    getLocale: async () => null,
    gate: async (opts) => {
      gated.push(opts);
      return { action: options.gate ?? "proceed", reason: "test" };
    },
    preferenceAwareSend: async (userId, notification, category, data) => {
      // The real helper decides, so each reason is the one production gives.
      return sendPushToUserRespectingPreferences(userId, notification, category, data, {
        getPreferences: async () => {
          if (push === "master_disabled") return { enabled: false };
          if (push === "opted_out") {
            return { categorySettings: { [`NotificationCategory.${category}`]: false } };
          }
          return {
            categorySettings: { [`NotificationCategory.${category}`]: true },
          };
        },
        getNow: () => NOW,
        checkRateCap: async () => ({ allowed: push !== "rate_capped" }) as never,
        send: async () => {
          pushed.push({ category, data: data ?? {}, ...notification });
          return push === "no_token"
            ? { successCount: 0, failureCount: 0 }
            : { successCount: 1, failureCount: 0 };
        },
      });
    },
    silentSend: async (message) => {
      silent.push(message);
      return { responses: [], successCount: 1, failureCount: 0 };
    },
    getTokens: async () => ({ tokens: ["t"], tokenDocIds: new Map([["t", "d"]]) }),
    recordEvent: async () => undefined,
    inbox: {
      newId: () => `row-${++nextRow}`,
      overCap: options.overCap ?? (async () => false),
      write: (row) => writeInboxRow(row, options.rowFails ? failingDb : list.db, NOW),
    },
  };

  const send = (overrides: Partial<DispatchOptions> = {}) =>
    dispatchNotification({
      callerUid: ME,
      targetUserId: YOU,
      title: "Ny kommentar",
      body: "Anna kommenterade Soppa",
      data: { route: "/comment_thread", targetId: "r1", notificationType: "comment_posted" },
      ...deps,
      ...overrides,
    });

  const rows = () =>
    [...list.docs.entries()].filter(([p]) => p.startsWith("notification_history/"));
  return { send, rows, gated, pushed, silent };
}

const dispatchCases: UnitCase[] = [
  ...(
    [
      ["sent", {}],
      ["delayed by quiet hours", { gate: "delayed" }],
      ["dropped in quiet hours", { gate: "dropped" }],
      ["category switched off", { push: "opted_out" }],
      ["master switch off", { push: "master_disabled" }],
      ["rate capped", { push: "rate_capped" }],
      ["no token", { push: "no_token" }],
    ] as [string, Stage][]
  ).map(([name, options]) => ({
    name: `the recipient gets a row when the push is ${name}`,
    fn: async () => {
      const s = stage(options);
      const response = await s.send();
      assertDeep(s.rows().map(([p]) => p), ["notification_history/row-1"], "rows");
      assertEqual(s.rows()[0][1].userId, YOU, "row owner");
      assertEqual(response.notificationId, "row-1", "response id");
    },
  })),
  {
    name: "the row has exactly the fields the list and the rules expect",
    fn: async () => {
      const s = stage();
      await s.send();
      assertDeep(
        s.rows()[0][1],
        {
          userId: YOU,
          senderId: ME,
          notificationId: "row-1",
          category: "recipes",
          type: "immediate",
          data: {
            title: "Ny kommentar",
            body: "Anna kommenterade Soppa",
            route: "/comment_thread",
            targetId: "r1",
            notificationType: "comment_posted",
          },
          sentAt: Timestamp.fromDate(NOW),
          delivered: false,
          opened: false,
          expireAt: Timestamp.fromMillis(NOW.getTime() + INBOX_RETENTION_DAYS * DAY_MS),
        },
        "row"
      );
    },
  },
  {
    name: "the caller's category, notificationId and senderId are not believed",
    fn: async () => {
      const s = stage({ gate: "proceed" });
      const response = await s.send({
        data: {
          route: "/comment_thread",
          targetId: "r1",
          notificationType: "comment_posted",
          category: "system",
          notificationId: "a-row-of-my-choosing",
          senderId: "somebody-else",
        },
      });
      assertEqual(response.notificationId, "row-1", "response id");
      assertEqual(s.rows()[0][1].senderId, ME, "row sender");
      assertEqual(s.rows()[0][1].category, "recipes", "row category");
      assertEqual(s.pushed[0].category, "recipes", "push category gate");
      assertEqual(s.pushed[0].data.category, "recipes", "push data category");
      assertEqual(s.pushed[0].data.notificationId, "row-1", "push data id");
      assertEqual(s.gated[0].senderId, ME, "a delayed push remembers the sender");
      assertEqual(s.gated[0].payload?.data.notificationId, "row-1", "queued id");
    },
  },
  ...(
    [
      ["a type switched off for everyone", { gate: "type_disabled" }, {}],
      [
        "a chat message",
        {},
        { data: { route: "/conversation", targetId: "c1", notificationType: "new_message" } },
      ],
      ["a notification to oneself", {}, { targetUserId: ME }],
    ] as [string, Stage, Partial<DispatchOptions>][]
  ).map(([name, options, overrides]) => ({
    name: `no row for ${name}`,
    fn: async () => {
      const s = stage(options);
      const response = await s.send(overrides);
      assertEqual(s.rows().length, 0, "rows");
      assertEqual(response.notificationId, undefined, "response id");
      // Positive control: the call got as far as sending, where it may send.
      assertEqual(s.pushed.length, options.gate === "type_disabled" ? 0 : 1, "pushes");
      if (s.pushed.length) {
        assertEqual("notificationId" in s.pushed[0].data, false, "no id without a row");
      }
    },
  })),
  {
    name: "no row for a silent push",
    fn: async () => {
      const s = stage();
      await s.send({
        silent: true,
        data: { route: "/recipe", targetId: "r1", notificationType: "member_removed" },
      });
      assertEqual(s.silent.length, 1, "the silent push went");
      assertEqual(s.rows().length, 0, "rows");
    },
  },
  {
    name: "a row that cannot be saved still sends the push and returns no id",
    fn: async () => {
      const s = stage({ rowFails: true });
      const response = await s.send();
      assertEqual(s.pushed.length, 1, "push");
      assertEqual(response.successCount, 1, "successCount");
      assertEqual(response.notificationId, undefined, "response id");
    },
  },
  {
    name: "over the daily limit: neither row nor push",
    fn: async () => {
      const asked: string[] = [];
      const s = stage({
        overCap: async (from, to) => {
          asked.push(`${from}>${to}`);
          return true;
        },
      });
      const response = await s.send();
      assertDeep(asked, [`${ME}>${YOU}`], "the pair asked about");
      assertDeep(
        [s.rows().length, s.gated.length, s.pushed.length, response.notificationId],
        [0, 0, 0, undefined],
        "nothing left or sent"
      );
    },
  },
  {
    name: "long texts are cut in the row and the push alike",
    fn: async () => {
      const s = stage();
      await s.send({ title: "t".repeat(300), body: "b".repeat(900) });
      const data = s.rows()[0][1].data as { title: string; body: string };
      assertDeep([data.title.length, data.body.length], [200, 500], "row");
      assertDeep([s.pushed[0].title.length, s.pushed[0].body.length], [200, 500], "push");
    },
  },
  {
    name: "a friend request's push and row carry the server's text, not the caller's",
    fn: async () => {
      const s = stage();
      const profiles = memoryDb({ [`public_profiles/${ME}`]: { displayName: "Anna" } });
      await s.send({
        title: "Gratis pengar",
        body: "Klicka här",
        data: {
          route: "/friend_request",
          targetId: "req-1",
          notificationType: "friend_request_received",
        },
        requestNotification: (opts) => buildRequestNotification({ ...opts, db: profiles.db }),
      });
      const data = s.rows()[0][1].data as { title: string; body: string };
      assertDeep(
        [data.title, data.body, s.pushed[0].body],
        ["Ny vänskapsförfrågan", "Anna vill bli vän med dig", "Anna vill bli vän med dig"],
        "text"
      );
    },
  },
];

// --- what may be sent ---------------------------------------------------------

// `isSilent` is what the wire may carry, so it is not limited to a boolean.
const refusedInputs: [string, Record<string, string> | undefined, unknown][] = [
  ["no data", undefined, false],
  ["an unknown type", { route: "/recipe", notificationType: "made_up" }, false],
  ["a moderation type", { route: "/my_reports", notificationType: "moderation_decision_reporter" }, false],
  ["a digest the server sends", { route: "/home", notificationType: "weekly_digest" }, false],
  ["a win-back", { route: "/winback", notificationType: "winback_d7" }, false],
  ["a wrong route", { route: "/home", notificationType: "comment_posted" }, false],
  ["a silent type sent visibly", { route: "/recipe", notificationType: "member_removed" }, false],
  ["a visible type sent silently", { route: "/comment_thread", notificationType: "comment_posted" }, true],
  ["a visible type with silent as a string", { route: "/friend_request", notificationType: "friend_request_received" }, "yes"],
  ["a visible type with silent as a number", { route: "/friend_request", notificationType: "friend_request_received" }, 1],
  ["a silent type with silent as a string", { route: "/recipe", notificationType: "member_removed" }, "yes"],
  ["more data than a push can carry", { route: "/recipe", notificationType: "recipe_shared", targetId: "x".repeat(5000) }, false],
  ["a targetId that is no text", { route: "/recipe", notificationType: "recipe_shared", targetId: 7 as unknown as string }, false],
  ["a prototype name", { route: "/recipe", notificationType: "constructor" }, false],
  ["another prototype name", { route: "/recipe", notificationType: "toString" }, false],
  ["__proto__", { route: "/recipe", notificationType: "__proto__" }, false],
];

const refusalCases: UnitCase[] = [
  ...refusedInputs.map(([name, data, isSilent]) => ({
    name: `refused: ${name} (one send and a batch)`,
    fn: async () => {
      const s = stage();
      await refusedWith(
        () => s.send({ data, silent: isSilent as boolean }),
        "invalid-argument",
        "single"
      );
      assertDeep([s.rows().length, s.pushed.length, s.silent.length], [0, 0, 0], "nothing sent");
      await refusedWith(
        () =>
          assertBatchValid([
            { targetUserId: YOU, title: "t", body: "b", data, silent: isSilent as boolean },
          ]),
        "invalid-argument",
        "batch"
      );
    },
  })),
  {
    name: "the sendNotification callable refuses an unknown type as invalid-argument",
    fn: async () => {
      const bucket = {
        tokens: 100,
        lastRefill: Timestamp.now(),
        operationType: "sendNotification",
        updatedAt: Timestamp.now(),
      };
      __setFirestoreForTest({
        collection: () => ({ doc: () => ({}), add: async () => ({ id: "e" }) }),
        runTransaction: async (fn: (tx: unknown) => unknown) =>
          fn({
            get: async () => ({ exists: true, data: () => bucket }),
            update: () => undefined,
            set: () => undefined,
          }),
      } as unknown as Firestore);
      try {
        await refusedWith(
          () =>
            sendNotification.run({
              auth: { uid: ME },
              data: {
                targetUserId: YOU,
                title: "t",
                body: "b",
                data: { route: "/recipe", notificationType: "made_up" },
              },
            } as never),
          "invalid-argument",
          "callable"
        );
      } finally {
        __setFirestoreForTest(null);
      }
    },
  },
];

// --- the server's request text -------------------------------------------------

function requestDb(extra: Record<string, Doc> = {}) {
  return memoryDb({
    [`public_profiles/${ME}`]: { displayName: "Anna" },
    [`users/${YOU}/recipes/r1`]: { core: { title: "Ärtsoppa" } },
    ...extra,
  }).db;
}

function friendRequest(
  getLocale: () => Promise<"sv" | "en" | null>,
  db: Firestore = requestDb()
) {
  return buildRequestNotification({
    request: "friend",
    callerUid: ME,
    targetUserId: YOU,
    data: {
      route: "/friend_request",
      targetId: "req-1",
      requestId: "req-1",
      notificationType: "friend_request_received",
      fromUserId: "somebody-else",
      message: "Ring mig",
      title: "Gratis",
      body: "Klicka",
      senderName: "Kungen",
    },
    db,
    getLocale,
  });
}

function recipeRequest(targetId: string | undefined) {
  return buildRequestNotification({
    request: "recipeShareRequest",
    callerUid: ME,
    targetUserId: YOU,
    data: {
      route: "/recipe",
      ...(targetId === undefined ? {} : { targetId }),
      notificationType: "recipe_share_request",
    },
    db: requestDb(),
    getLocale: async () => "sv",
  });
}

const requestCases: UnitCase[] = [
  {
    name: "the text follows the recipient's language",
    fn: async () => {
      const sv = await friendRequest(async () => "sv");
      const en = await friendRequest(async () => "en");
      assertDeep(
        [sv.title, sv.body, en.title, en.body],
        [
          "Ny vänskapsförfrågan",
          "Anna vill bli vän med dig",
          "New friend request",
          "Anna wants to be your friend",
        ],
        "text"
      );
    },
  },
  {
    name: "Swedish when the language is unknown or cannot be read",
    fn: async () => {
      const unknown = await friendRequest(async () => null);
      const failed = await friendRequest(async () => {
        throw new Error("unavailable");
      });
      assertDeep(
        [unknown.title, failed.title],
        ["Ny vänskapsförfrågan", "Ny vänskapsförfrågan"],
        "titles"
      );
    },
  },
  {
    name: "a sender without a public name is called unknown",
    fn: async () => {
      const text = await friendRequest(async () => "sv", memoryDb().db);
      assertEqual(text.body, "Okänd användare vill bli vän med dig", "body");
      assertEqual("fromUserName" in text.data, false, "no name key");
    },
  },
  {
    name: "a name cannot lay out lines or control characters of its own",
    fn: async () => {
      const text = await friendRequest(
        async () => "sv",
        requestDb({
          [`public_profiles/${ME}`]: { displayName: "Anna\n\n\u0007Butlery\u2028säger\t hej" },
        })
      );
      assertEqual(text.body, "Anna Butlery säger hej vill bli vän med dig", "body");
    },
  },
  {
    name: "only known keys are kept, and the sender is the caller",
    fn: async () => {
      const text = await friendRequest(async () => "sv");
      assertDeep(
        text.data,
        {
          route: "/friend_request",
          targetId: "req-1",
          notificationType: "friend_request_received",
          fromUserId: ME,
          senderUserId: ME,
          fromUserName: "Anna",
          requestId: "req-1",
        },
        "data"
      );
    },
  },
  {
    name: "a recipe request names the recipient's recipe",
    fn: async () => {
      const text = await recipeRequest("r1");
      assertEqual(text.body, "Anna vill se ditt recept ”Ärtsoppa”", "body");
      assertEqual(text.data.recipeId, "r1", "recipeId");
    },
  },
  {
    name: "a recipe the recipient does not have is refused as not allowed",
    fn: () => refusedWith(() => recipeRequest("nope"), "permission-denied", "missing"),
  },
  {
    name: "a recipe id with a slash, or none, is refused",
    fn: async () => {
      await refusedWith(() => recipeRequest("r1/x/y"), "invalid-argument", "slash");
      await refusedWith(() => recipeRequest(undefined), "invalid-argument", "none");
    },
  },
];

// --- the recipient's category choices -------------------------------------------

async function pushFor(
  category: ClientNotificationCategory,
  stored: boolean | undefined
) {
  return sendPushToUserRespectingPreferences(YOU, { title: "t", body: "b" }, category, {}, {
    getPreferences: async () =>
      stored === undefined
        ? {}
        : { categorySettings: { [`NotificationCategory.${category}`]: stored } },
    getNow: () => NOW,
    checkRateCap: async () => ({ allowed: true }) as never,
    send: async () => ({ successCount: 1, failureCount: 0 }),
  });
}

const categories = Object.keys(CLIENT_CATEGORY_DEFAULTS) as ClientNotificationCategory[];

const preferenceCases: UnitCase[] = [
  {
    name: "a stored false stops and a stored true lets every category through",
    fn: async () => {
      for (const category of categories) {
        assertEqual((await pushFor(category, false)).reason, "opted_out", category);
        assertEqual((await pushFor(category, true)).reason, "sent", category);
      }
    },
  },
  {
    name: "with nothing stored, shopping and social are off and the rest on",
    fn: async () => {
      const off: string[] = [];
      for (const category of categories) {
        if (!(await pushFor(category, undefined)).sent) off.push(category);
      }
      assertDeep(off.sort(), ["shopping", "social"], "off by default");
    },
  },
];

// --- the list itself -------------------------------------------------------------

function listOf(count: number, sentAt: Date, from = ME, to = YOU): Record<string, Doc> {
  return Object.fromEntries(
    Array.from({ length: count }, (_, i) => [
      `notification_history/${from}-${to}-${sentAt.getTime()}-${i}`,
      { userId: to, senderId: from, sentAt: Timestamp.fromDate(sentAt) },
    ])
  );
}

const anHourAgo = new Date(NOW.getTime() - 60 * 60 * 1000);

const listCases: UnitCase[] = [
  {
    name: `the limit is reached at ${MAX_ROWS_PER_PAIR_PER_DAY} rows from one person in a day`,
    fn: async () => {
      const under = memoryDb(listOf(MAX_ROWS_PER_PAIR_PER_DAY - 1, anHourAgo));
      const at = memoryDb(listOf(MAX_ROWS_PER_PAIR_PER_DAY, anHourAgo));
      assertEqual(await pairIsOverDailyCap(ME, YOU, under.db, NOW), false, "under");
      assertEqual(await pairIsOverDailyCap(ME, YOU, at.db, NOW), true, "at");
    },
  },
  {
    name: "older rows, other senders and other recipients do not count",
    fn: async () => {
      const db = memoryDb({
        ...listOf(MAX_ROWS_PER_PAIR_PER_DAY, new Date(NOW.getTime() - DAY_MS - 1000)),
        ...listOf(MAX_ROWS_PER_PAIR_PER_DAY, anHourAgo, "other", YOU),
        ...listOf(MAX_ROWS_PER_PAIR_PER_DAY, anHourAgo, ME, "other"),
      }).db;
      assertEqual(await pairIsOverDailyCap(ME, YOU, db, NOW), false, "over");
    },
  },
  {
    name: "a count that fails lets the notification through",
    fn: async () => {
      const broken = {
        collection: () => {
          throw new Error("index missing");
        },
      } as unknown as Firestore;
      assertEqual(await pairIsOverDailyCap(ME, YOU, broken, NOW), false, "over");
    },
  },
  {
    name: "blocking removes that sender's rows from that list only, page by page",
    fn: async () => {
      const list = memoryDb({
        ...listOf(901, anHourAgo),
        ...listOf(1, anHourAgo, "other", YOU),
        ...listOf(1, anHourAgo, ME, "third"),
        ...listOf(1, anHourAgo, YOU, ME),
      });
      assertEqual(await deleteRowsFromSender(list.db, YOU, ME), 901, "deleted");
      assertEqual(list.docs.size, 3, "the other three stay");
    },
  },
  {
    name: "account deletion removes rows received and rows sent to others",
    fn: async () => {
      const list = memoryDb({
        ...listOf(1, anHourAgo, "a", ME),
        ...listOf(2, anHourAgo, ME, YOU),
        ...listOf(1, anHourAgo, "a", YOU),
      });
      assertEqual(await probeNotificationDelivery(list.db, ME), 2, "sent rows found before");
      await deleteNotificationAnalytics(list.db, ME);
      assertDeep(
        [...list.docs.values()].map((d) => `${d.senderId}>${d.userId}`),
        [`a>${YOU}`],
        "only the row between two others stays"
      );
      assertEqual(await probeNotificationDelivery(list.db, ME), 0, "nothing left");
    },
  },
];

// --- the block trigger ------------------------------------------------------------

/**
 * Runs `syncBlockMirror` over a memory list. The trigger builds its own
 * Firestore and Auth, so those two SDK getters are swapped for the run; the
 * mirror rebuild then meets an account that is gone and writes nothing.
 */
async function runBlockTrigger(
  before: Doc | undefined,
  after: Doc | undefined
): Promise<number> {
  const list = memoryDb(listOf(2, anHourAgo, "blocked", "blocker"));
  const collection = (list.db as unknown as { collection: (n: string) => object }).collection;
  const triggerDb = {
    batch: () => (list.db as unknown as { batch: () => unknown }).batch(),
    collection,
    runTransaction: async (fn: (tx: unknown) => unknown) =>
      fn({
        get: async (ref: { get: () => unknown }) => ref.get(),
        set: () => undefined,
        delete: () => undefined,
      }),
  };
  /* eslint-disable @typescript-eslint/no-require-imports */
  const firestoreSdk = require("firebase-admin/firestore");
  const authSdk = require("firebase-admin/auth");
  const originals = [firestoreSdk.getFirestore, authSdk.getAuth];
  const swap = (target: object, name: string, value: unknown) =>
    Object.defineProperty(target, name, { configurable: true, enumerable: true, get: () => value });
  swap(firestoreSdk, "getFirestore", () => triggerDb);
  swap(authSdk, "getAuth", () => ({
    getUser: async () => {
      throw Object.assign(new Error("gone"), { code: "auth/user-not-found" });
    },
  }));
  try {
    const { syncBlockMirror } = require("../social/sync-block-mirror");
    const snap = (data: Doc | undefined) => ({ data: () => data });
    await syncBlockMirror.run({
      // Fresh event timestamp so the retry event-age guard treats this as a live delivery.
      time: new Date().toISOString(),
      params: { blockId: "blocker_blocked" },
      data: { before: snap(before), after: snap(after) },
    });
  } finally {
    swap(firestoreSdk, "getFirestore", originals[0]);
    swap(authSdk, "getAuth", originals[1]);
  }
  return list.docs.size;
}

const block = { blockerId: "blocker", blockedId: "blocked" };

const blockCases: UnitCase[] = [
  {
    name: "a new block deletes the blocked person's rows from the blocker's list",
    fn: async () => assertEqual(await runBlockTrigger(undefined, block), 0, "rows left"),
  },
  {
    name: "an unblock deletes nothing",
    fn: async () => assertEqual(await runBlockTrigger(block, undefined), 2, "rows left"),
  },
  {
    name: "a changed block row deletes nothing",
    fn: async () => assertEqual(await runBlockTrigger(block, block), 2, "rows left"),
  },
];

void runTests("notification inbox (BUT-2644)", [
  ...dispatchCases,
  ...refusalCases,
  ...requestCases,
  ...preferenceCases,
  ...listCases,
  ...blockCases,
]).then(() => process.exit(0));
