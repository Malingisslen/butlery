/**
 * Hushållet del 6 — `onHouseholdDishWishCreated`
 * (`family/on-household-dish-wish-created.ts`), the cap half.
 *
 * - A household holding 30 wishes, the new one included, keeps it; at 31 the
 *   new one is over the cap.
 * - Over the cap, the wish whose creation fired the trigger is deleted and
 *   nothing else; at the cap, nothing is deleted.
 * - The count is taken on the household the event names.
 * - The trigger fires on creation of a household's dish wish and is retried.
 * - Read access: only a wish whose writer is both `proposedBy` and
 *   `recipeOwnerId`, under the rules' id, names a recipe to open; a wish over
 *   the cap opens nothing (the store has no transactions, so a call would
 *   throw). The grant itself is in household-recipe-access.integration.test.ts.
 *
 * Run with: npx ts-node src/__tests__/on-household-dish-wish-created.test.ts
 */

import { Firestore } from "firebase-admin/firestore";
import { getApps, initializeApp } from "firebase-admin/app";
import { runTests, assertEqual, UnitCase } from "./_unit-runner";
import {
  HOUSEHOLD_DISH_WISH_CAP,
  exceedsDishWishCap,
  WISH_ACCESS_DAYS,
  handleHouseholdDishWishCreated,
  onHouseholdDishWishCreated,
  ownWishedRecipe,
} from "../family/on-household-dish-wish-created";

const PERSON = (uid: string) => ({ authType: "api_key", authId: uid });
const SERVER = { authType: "service_account", authId: undefined };
const ownWish = { recipeId: "r", recipeOwnerId: "o", proposedBy: "o" };

function created(auth: { authType: string; authId: string | undefined }, wish = ownWish) {
  return { wish, auth, createTime: new Date(0), now: new Date(0) };
}

if (!getApps().length) {
  initializeApp({ projectId: "butlery-test-on-household-dish-wish-created" });
}

/** Answers `count()` per collection path and records deletes. */
class CountStore {
  readonly counted: string[] = [];
  readonly deleted: string[] = [];

  constructor(private readonly counts: Record<string, number>) {}

  collection(path: string): any { // eslint-disable-line @typescript-eslint/no-explicit-any
    return {
      doc: (id: string) => ({
        collection: (name: string) => this.collection(`${path}/${id}/${name}`),
        delete: async () => {
          this.deleted.push(`${path}/${id}`);
        },
      }),
      count: () => ({
        get: async () => {
          this.counted.push(path);
          return { data: () => ({ count: this.counts[path] ?? 0 }) };
        },
      }),
    };
  }

  get db(): Firestore {
    return this as unknown as Firestore;
  }
}

const cases: UnitCase[] = [
  {
    name: "cap: 30 wishes are within it, 31 are over",
    fn: () => {
      assertEqual(HOUSEHOLD_DISH_WISH_CAP, 30, "the cap");
      assertEqual(exceedsDishWishCap(1), false, "one");
      assertEqual(exceedsDishWishCap(30), false, "exactly the cap");
      assertEqual(exceedsDishWishCap(31), true, "one past it");
    },
  },
  {
    name: "trigger: at the cap the new wish is kept and nothing is deleted",
    fn: async () => {
      const store = new CountStore({ "households/h1/dish_wishes": 30 });
      const kept = await handleHouseholdDishWishCreated(store.db, { householdId: "h1", wishId: "o_r" },
        created(SERVER));
      assertEqual(kept, true, "kept");
      assertEqual(store.deleted.length, 0, "nothing deleted");
      assertEqual(store.counted.join(","), "households/h1/dish_wishes", "one count, on the event's household");
    },
  },
  {
    name: "trigger: over the cap only the new wish is deleted",
    fn: async () => {
      const store = new CountStore({
        "households/h1/dish_wishes": 31,
        "households/h2/dish_wishes": 0,
      });
      const kept = await handleHouseholdDishWishCreated(store.db, { householdId: "h1", wishId: "o_r" },
        created(SERVER));
      assertEqual(kept, false, "not kept");
      assertEqual(store.deleted.join(","), "households/h1/dish_wishes/o_r", "the new wish");
    },
  },
  {
    name: "trigger: an own wish over the cap is deleted and opens nothing",
    fn: async () => {
      const store = new CountStore({ "households/h1/dish_wishes": 31 });
      const kept = await handleHouseholdDishWishCreated(store.db, { householdId: "h1", wishId: "o_r" },
        created(PERSON("o")));
      assertEqual(kept, false, "not kept, and no grant transaction was opened");
    },
  },
  {
    name: "read access: only the writer's own wish under the rules' id names a recipe",
    fn: () => {
      assertEqual(WISH_ACCESS_DAYS, 14, "policy 1.55's fourteen days");
      assertEqual(JSON.stringify(ownWishedRecipe("o_r", created(PERSON("o")))),
        JSON.stringify({ ownerId: "o", recipeId: "r" }), "the owner's own wish");
      assertEqual(ownWishedRecipe("o_r", created(PERSON("a"))), null, "another member's write");
      assertEqual(ownWishedRecipe("o_r", created(PERSON("o"), { ...ownWish, proposedBy: "a" })),
        null, "proposed by someone else");
      assertEqual(ownWishedRecipe("a_r", created(PERSON("a"), { ...ownWish, proposedBy: "a" })),
        null, "a forged owner: the writer proposes, the recipe is someone else's");
      assertEqual(ownWishedRecipe("o_x", created(PERSON("o"))), null, "an id that is not owner_recipe");
      assertEqual(ownWishedRecipe("o_r", created(SERVER)), null, "a server write");
      assertEqual(ownWishedRecipe("o_r", created({ authType: "api_key", authId: "" })), null,
        "an empty auth id");
      assertEqual(ownWishedRecipe("o___x__", created(PERSON("o"), { ...ownWish, recipeId: "__x__" })),
        null, "a reserved recipe id");
    },
  },
  {
    name: "trigger: declared on a household's dish wish, retried",
    fn: () => {
      const endpoint = (onHouseholdDishWishCreated as unknown as {
        __endpoint: {
          eventTrigger?: {
            eventType?: string;
            eventFilterPathPatterns?: { document?: string };
            retry?: boolean;
          };
        };
      }).__endpoint;
      const trigger = endpoint.eventTrigger;
      assertEqual(
        trigger?.eventFilterPathPatterns?.document,
        "households/{householdId}/dish_wishes/{wishId}",
        "document pattern",
      );
      assertEqual(
        trigger?.eventType,
        "google.cloud.firestore.document.v1.created.withAuthContext",
        "created, with auth context",
      );
      assertEqual(trigger?.retry, true, "retry");
    },
  },
];

runTests("Hushållet del 6 — onHouseholdDishWishCreated", cases);
