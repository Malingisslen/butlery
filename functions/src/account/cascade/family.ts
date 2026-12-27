import {
  FieldValue,
  Firestore,
  QueryDocumentSnapshot,
} from "firebase-admin/firestore";
import { commitInChunks } from "../../shared/batch-update";
import { Collections } from "../../shared/collections";
import { memberIdsOf } from "../../family/group-household";
import { usualWeeksWithout } from "../../family/usual-weeks-scrub";
import {
  linkConversationSide,
  linkHouseholdSide,
  planHouseholdChatLink,
  stageHouseholdChatLink,
} from "../../family/household-chat-link";
import { batchDeleteAll, logLegFailure } from "./core";
import {
  AuthLookup,
  NO_HOUSEHOLD_OWNER,
  Successor,
  householdSuccessor,
} from "./household-successor";
import {
  eraseUidFromFormerHouseholdWeeks,
  eraseUidFromHouseholdWeeks,
} from "./household-weeks";
import { eraseUidFromFormerHouseholdRows } from "./former-household-rows";
import { deleteHouseholdSubcollections } from "../../family/household-subcollections";

/**
 * BUT family Phase 5 item 15 — family-rating data, with the §5b edge cases.
 *
 * A household is shared, so deletion is not a blanket wipe:
 *  - **Last member leaves** (no one remains after the user departs): delete the
 *    whole household — its diner profiles, ALL family ratings, and the household
 *    doc. Nothing is left orphaned.
 *  - **Other members remain:** remove the departing user from the household
 *    membership, delete only THEIR own verdicts (`memberId == uid`), **re-home**
 *    any diner profiles they created (never orphan a
 *    child profile — §5b), reassign `createdBy` if it was theirs, and scrub the
 *    proxy attribution (`enteredByUid`) on verdicts they entered for others so
 *    no rating points at a deleted user.
 *
 * The guardian-consent record on a re-homed profile is left historical (it
 * attests who actually consented). Parent-vs-parent custody disputes are out of
 * scope (§5b Condition 8 — Butlery is not the arbiter).
 *
 * Idempotent: re-running deletes the same own-verdicts, re-applies the same
 * membership scrub (arrayRemove/field delete), and re-homes already-re-homed
 * profiles.
 */
export async function deleteFamilyData(
  db: Firestore,
  uid: string,
  auth: AuthLookup,
): Promise<boolean> {
  const households = await db
    .collection("households")
    .where("memberUserIds", "array-contains", uid)
    .get();

  // One household's failure must not skip the others; the failed one is left
  // naming the uid, so the next run finds it again.
  let complete = true;
  for (const hhDoc of households.docs) {
    try {
      await eraseFromHousehold(db, uid, hhDoc, auth);
    } catch (err) {
      complete = false;
      logLegFailure("family_data household", uid, err);
    }
  }
  // Households the user already left, where their name stays on the dishes
  // (BUT-1971) until now.
  if (!(await eraseUidFromFormerHouseholdWeeks(db, uid))) complete = false;
  // Verdicts and diner profiles in those households (BUT-2564).
  if (!(await eraseUidFromFormerHouseholdRows(db, uid))) complete = false;
  return complete;
}

async function eraseFromHousehold(
  db: Firestore,
  uid: string,
  hhDoc: QueryDocumentSnapshot,
  auth: AuthLookup,
): Promise<void> {
  const data = hhDoc.data();
  const hid = hhDoc.id;
  const memberUserIds = Array.isArray(data.memberUserIds)
    ? (data.memberUserIds as unknown[]).filter((id) => typeof id === "string")
    : [];
  const remaining = (memberUserIds as string[]).filter((id) => id !== uid);

  if (remaining.length === 0) {
    // Sole member → tear the whole household down. Delete children with
    // strict:true so a failed chunk THROWS (→ family_data marked failed →
    // household doc NOT deleted → uid stays in memberUserIds → the retry
    // re-matches and re-attempts). Losing the household handle would strand
    // unreachable child PII, so here failing loudly beats partial cleanup.
    const [diners, allRatings] = await Promise.all([
      db.collection("diner_profiles").where("householdId", "==", hid).get(),
      db.collection("family_ratings").where("householdId", "==", hid).get(),
    ]);
    const childDocs = [...diners.docs, ...allRatings.docs];
    if (childDocs.length > 0) {
      await commitInChunks(
        db,
        childDocs,
        (batch, doc) => batch.delete(doc.ref),
        { label: "deleteFamilyHousehold", strict: true },
      );
    }
    // Its subcollections before the household: once it is gone, nothing
    // points the retry at them.
    await deleteHouseholdSubcollections(db, hhDoc.ref);
    await hhDoc.ref.delete();
    return;
  }

  // Others remain. RETRY-SAFETY ORDERING: every child mutation below is keyed
  // on householdId + field equality (independent of uid's array membership),
  // so it re-runs cleanly on retry — AS LONG AS the household membership scrub
  // (which removes uid from the re-entry query) is the LAST mutation. Do not
  // reorder the household update above the child cleanup.
  // The erased user's group goes with them, so the household's link to it
  // and to its chat goes first, without waiting on Auth.
  if (data.sourceGroupOwnerId === uid) await dropOwnGroupLink(db, hhDoc, uid);

  let successor: Successor | undefined;
  const heir = async () =>
    successor ??= await householdSuccessor(db, auth, data, uid);
  const newCreatedBy = async () =>
    data.createdBy === uid ? (await heir()).uid : data.createdBy;
  // Diner profiles follow the household's owner, so the export gives them to
  // the same person; a `createdBy` that is no longer a member does not count.
  const rehomeTo = async () => {
    const owner = await newCreatedBy();
    return remaining.includes(owner) || owner === NO_HOUSEHOLD_OWNER ?
      owner as string :
      (await heir()).uid;
  };

  // 1-4. Throw on any failure, so the membership update below does not run.
  await scrubErasedUidFromHousehold(db, hid, uid, rehomeTo);

  // 5. LAST: remove them and their merge stamps from the household; re-point
  // createdBy if theirs.
  // This is the only mutation that changes the re-entry query, so it runs claim-lint:ok moved unchanged, BUT-2113
  // after all child cleanup — a transient failure above leaves uid in
  // memberUserIds and the retry re-discovers everything.
  const chosen = data.createdBy === uid ? await heir() : undefined;
  await db.runTransaction(async (tx) => {
    const fresh = await tx.get(hhDoc.ref);
    if (!fresh.exists) return;
    const current = fresh.data();
    const stillMember = chosen !== undefined && chosen.uid !== uid &&
      memberIdsOf(current).includes(chosen.uid);
    const owner: Successor | undefined = current?.createdBy !== uid ?
      undefined :
      stillMember ? chosen : { uid: NO_HOUSEHOLD_OWNER, adult: false };
    const admin = owner?.adult === true;
    const members = Array.isArray(current?.members)
      ? (current?.members as unknown[])
          .filter((m) => m && typeof m === "object")
          .map((m) => ({ ...(m as Record<string, unknown>) }))
          .filter((m) => m.userId !== uid)
          .map((m) => admin && m.userId === owner.uid ?
            { ...m, permission: "admin" } : m)
      : [];
    // The leave trigger raises `usualWeeksEpoch` for this same write.
    const usualWeeks = usualWeeksWithout(current?.usualWeeks, new Set([uid]));
    tx.update(hhDoc.ref, {
      members,
      ...(usualWeeks !== null ? { usualWeeks } : {}),
      memberUserIds: FieldValue.arrayRemove(uid),
      [`memberPermissions.${uid}`]: FieldValue.delete(),
      [`pantryMergedBy.${uid}`]: FieldValue.delete(),
      [`mealBoxesMergedBy.${uid}`]: FieldValue.delete(),
      ...(owner !== undefined ? { createdBy: owner.uid } : {}),
      ...(admin ? { [`memberPermissions.${owner.uid}`]: "admin" } : {}),
    });
  });
}

/**
 * Drops [uid]'s group link and the chat link of the household in one
 * transaction, leaving its owner and members as they are. Skips a household
 * no longer linked to [uid]'s group.
 */
async function dropOwnGroupLink(
  db: Firestore,
  hhDoc: QueryDocumentSnapshot,
  uid: string,
): Promise<void> {
  await db.runTransaction(async (tx) => {
    const fresh = await tx.get(hhDoc.ref);
    const current = fresh.data();
    if (!fresh.exists || current?.sourceGroupOwnerId !== uid) return;
    const side = linkHouseholdSide(current, memberIdsOf(current), false);
    const conversation = side.conversationId === null ? null :
      await tx.get(db.collection(Collections.conversations)
        .doc(side.conversationId));
    const plan = planHouseholdChatLink({
      householdId: hhDoc.id,
      household: side,
      chat: null,
      previous: conversation?.exists ?
        linkConversationSide(side.conversationId as string,
          conversation.data()) :
        null,
    });
    stageHouseholdChatLink(tx, db, hhDoc.id, plan,
      new Set(conversation?.exists ? [side.conversationId as string] : []),
      true);
    tx.update(hhDoc.ref, {
      sourceGroupId: FieldValue.delete(),
      sourceGroupOwnerId: FieldValue.delete(),
    });
  });
}

/**
 * [uid]'s traces in one household they are leaving while others stay: their
 * own verdicts, the diner profiles they created (handed to [rehomeTo]), their
 * name on verdicts they entered for others, and every week. Keyed on the
 * household id and field equality, so a re-run finds what is left. Every
 * write is attempted and any failed one THROWS: the caller removes the
 * membership, or hands the group over, only after this returns.
 */
export async function scrubErasedUidFromHousehold(
  db: Firestore,
  hid: string,
  uid: string,
  rehomeTo: () => Promise<string>,
): Promise<void> {
  // 1. Delete only the departing user's own verdicts.
  const ownRatings = await db
    .collection("family_ratings")
    .where("householdId", "==", hid)
    .where("memberId", "==", uid)
    .get();
  await batchDeleteAll(db, ownRatings.docs);

  // 2. Re-home diner profiles the departing user created (never orphan — §5b).
  const myDiners = await db
    .collection("diner_profiles")
    .where("householdId", "==", hid)
    .where("createdBy", "==", uid)
    .get();
  if (myDiners.docs.length > 0) {
    const target = await rehomeTo();
    await commitInChunks(
      db,
      myDiners.docs,
      (batch, doc) => batch.update(doc.ref, { createdBy: target }),
      { label: "rehomeDinerProfiles", strict: "attempt-all" },
    );
  }

  // 3. Scrub proxy attribution on verdicts they entered FOR OTHER members so
  // no rating is left pointing at a deleted user (own verdicts already gone).
  const enteredByMe = await db
    .collection("family_ratings")
    .where("householdId", "==", hid)
    .where("enteredByUid", "==", uid)
    .get();
  const proxyForOthers = enteredByMe.docs.filter(
    (d) => d.data().memberId !== uid,
  );
  if (proxyForOthers.length > 0) {
    await commitInChunks(
      db,
      proxyForOthers,
      (batch, doc) => batch.update(doc.ref, { enteredByUid: "deleted" }),
      { label: "scrubProxyAttribution", strict: "attempt-all" },
    );
  }

  // 4. The uid out of every week of the household, all person fields.
  await eraseUidFromHouseholdWeeks(db, hid, uid);
}
