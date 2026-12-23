/**
 * One-time job (BUT-2651, part 4): writes the members' copy of every recipe
 * shared before `syncPublicRecipe` kept one. It must have left nothing to
 * write before `firestore.rules` stops members reading the recipe itself.
 *
 * It writes `users/{uid}/member_recipes/{recipeId}` through the trigger's own
 * transaction and never the recipe. Reports counts, never an id. Repeating it
 * is harmless.
 */

import {
  DocumentReference,
  FieldPath,
  Firestore,
  QueryDocumentSnapshot,
  QuerySnapshot,
} from "firebase-admin/firestore";
import { Collections } from "../shared/collections";
import { MEMBER_RECIPES, buildMemberCopy, sameMemberCopy } from "./member-recipe-copy";
import { reconcileMemberRecipe } from "./sync-member-recipe";

export interface MemberBackfillReport {
  recipes: number;
  shared: number;
  /** Shared recipes with no copy, and with one that shows something else. */
  missing: number;
  stale: number;
  written: number;
  /** Not shared any more, or its owner under erasure, when its turn came. */
  dropped: number;
  failed: number;
  /** Error codes behind [failed], with their count. */
  errors: Record<string, number>;
}

const PAGE = 200;

/** The owner's uid for `users/{uid}/recipes/{id}`, null for any other path. */
function ownerOf(ref: DocumentReference): string | null {
  const owner = ref.parent.parent;
  return owner && owner.parent.id === Collections.users && !owner.parent.parent
    ? owner.id
    : null;
}

export async function backfillMemberRecipes(
  db: Firestore,
  { apply, pageSize = PAGE }: { apply: boolean; pageSize?: number },
): Promise<MemberBackfillReport> {
  const report: MemberBackfillReport = {
    recipes: 0, shared: 0, missing: 0, stale: 0, written: 0, dropped: 0, failed: 0, errors: {},
  };
  const ordered = db
    .collectionGroup(Collections.recipes)
    .orderBy(FieldPath.documentId())
    .limit(pageSize);
  let last: QueryDocumentSnapshot | null = null;
  for (;;) {
    const page: QuerySnapshot = await (last ? ordered.startAfter(last) : ordered).get();
    if (page.empty) return report;
    last = page.docs[page.docs.length - 1];

    const shared = page.docs.flatMap((doc) => {
      const uid = ownerOf(doc.ref);
      if (uid === null) return [];
      report.recipes++;
      const copy = buildMemberCopy(uid, doc.data());
      return copy ? [{ uid, id: doc.id, copy }] : [];
    });
    report.shared += shared.length;
    if (shared.length === 0) continue;

    const stored = await db.getAll(
      ...shared.map(({ uid, id }) =>
        db.collection(Collections.users).doc(uid).collection(MEMBER_RECIPES).doc(id),
      ),
    );
    for (const [i, { uid, id, copy }] of shared.entries()) {
      const now = stored[i].data() ?? null;
      if (sameMemberCopy(now, copy)) continue;
      if (now) report.stale++;
      else report.missing++;
      if (!apply) continue;
      try {
        const action = await reconcileMemberRecipe(db, uid, id);
        if (action === "written") report.written++;
        else report.dropped++;
      } catch (err) {
        const code = String((err as { code?: unknown })?.code ?? "unknown");
        report.failed++;
        report.errors[code] = (report.errors[code] ?? 0) + 1;
      }
    }
  }
}
