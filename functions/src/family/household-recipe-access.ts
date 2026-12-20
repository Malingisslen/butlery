/**
 * Hushållet del 3a: who may open a recipe that lies in a household's week.
 *
 * One server-only document per (owner, recipe):
 * `recipe_household_access/{ownerId}/household_recipe_grants/{recipeId}`.
 * It records, per household, the weeks the recipe lies in and the basis that
 * let it in (`byHousehold.{hid}.weeks.{YYYY-Www}`), plus that household's
 * readers. Everything else on the document (`readerUntil`, `readerIds`,
 * `householdIds`, `extendAfter`, `expireAt`) is derived from that map and
 * the clock by [deriveGrant], so a re-run, or runs in another order, write the
 * same document. The recipe's read rule reads `readerUntil` only.
 *
 * Del 6: the owner's own wish for the recipe (`onHouseholdDishWishCreated`)
 * opens it to the household until `byHousehold.{hid}.wishUntil`, with or
 * without weeks, and a week that takes the dish while that lasts gets a
 * `wish` basis, so the week stays open after the wish's time has passed.
 *
 * A week gives readers only while it lies no further ahead than
 * [ACCESS_WINDOW_WEEKS] weeks (ADR-0047); a week further ahead is stored with
 * its basis and activated by `activateHouseholdRecipeAccess` when it comes
 * within the window.
 *
 * This file is pure: callers read, these functions decide, callers write.
 */

import { Timestamp } from "firebase-admin/firestore";
import { isValidDocId } from "../shared/valid-doc-id";

/**
 * How a recipe came into a household's week.
 * - `owner`: the recipe's owner put it there themselves.
 * - `copy`: `startHouseholdWeek` moved the owner's own dish from the group's
 *   weeks on the owner's call.
 * - `share`: the owner shares their collection with the household (del 3b).
 * - `wish`: the dish came into the week while the owner's own wish for it
 *   held the recipe open in the household (del 6). Not in [BASIS_ORDER], so a
 *   week the dish is copied on to does not inherit it: Malin's decision opens
 *   the week the wished dish is cooked.
 */
export type GrantBasis = "owner" | "copy" | "share" | "wish";

export interface HouseholdGrant {
  weeks: Record<string, GrantBasis>;
  /** The household's members other than the owner, sorted. */
  readers: string[];
  /** Epoch ms until which the owner's own wish holds the recipe open. */
  wishUntil?: number;
}

export type ByHousehold = Record<string, HouseholdGrant>;

export interface DerivedGrant {
  householdIds: string[];
  readerUntil: Record<string, Timestamp>;
  readerIds: string[];
  extendAfter: Timestamp | null;
  expireAt: Timestamp;
}

export const GRANT_SCHEMA_VERSION = 1;
/** ADR-0047: a week opens its recipes from last week up to eight weeks ahead. */
export const ACCESS_WINDOW_WEEKS = 8;
const DAY_MS = 24 * 60 * 60 * 1000;
const WEEK_MS = 7 * DAY_MS;
/** How long after the last reader's access ends the TTL removes the document. */
export const EXPIRE_GRACE_MS = 7 * DAY_MS;

const WEEK_KEY = /^(20[2-9][0-9])-W(0[1-9]|[1-4][0-9]|5[0-3])$/;
const BASES: ReadonlySet<string> = new Set(["owner", "copy", "share", "wish"]);
/** Preference when a new week inherits an existing grant's basis. */
const BASIS_ORDER: GrantBasis[] = ["owner", "copy", "share"];

/**
 * Monday 00:00 UTC of ISO week [weekKey], or null when the key is not a week
 * key or names a week 53 the year does not have.
 */
export function weekMondayMs(weekKey: string): number | null {
  const m = WEEK_KEY.exec(weekKey);
  if (m === null) return null;
  const year = Number(m[1]);
  const week = Number(m[2]);
  const jan4 = Date.UTC(year, 0, 4);
  const jan4Dow = (new Date(jan4).getUTCDay() + 6) % 7;
  const monday = jan4 - jan4Dow * DAY_MS + (week - 1) * WEEK_MS;
  if (week === 53) {
    const nextJan4 = Date.UTC(year + 1, 0, 4);
    const nextDow = (new Date(nextJan4).getUTCDay() + 6) % 7;
    if (monday >= nextJan4 - nextDow * DAY_MS) return null;
  }
  return monday;
}

/** When a reader's access from [weekKey] ends: the day after the week. */
export function weekUntilMs(weekKey: string): number | null {
  const monday = weekMondayMs(weekKey);
  return monday === null ? null : monday + WEEK_MS + DAY_MS;
}

/** When [weekKey] comes within the window and starts giving readers. */
export function weekActivatesMs(weekKey: string): number | null {
  const monday = weekMondayMs(weekKey);
  return monday === null ? null : monday - ACCESS_WINDOW_WEEKS * WEEK_MS;
}

function isRecord(v: unknown): v is Record<string, unknown> {
  return v !== null && typeof v === "object" && !Array.isArray(v);
}

/** The stored `byHousehold`, keeping only well-formed weeks, readers and wish times. */
export function readByHousehold(raw: unknown): ByHousehold {
  const out: ByHousehold = {};
  if (!isRecord(raw)) return out;
  for (const [hid, value] of Object.entries(raw)) {
    if (!isRecord(value)) continue;
    const wishUntil = value.wishUntil instanceof Timestamp ? value.wishUntil.toMillis() : undefined;
    if (!isRecord(value.weeks) && wishUntil === undefined) continue;
    const weeks: Record<string, GrantBasis> = {};
    for (const [wk, basis] of Object.entries(isRecord(value.weeks) ? value.weeks : {})) {
      if (weekMondayMs(wk) !== null && typeof basis === "string" && BASES.has(basis)) {
        weeks[wk] = basis as GrantBasis;
      }
    }
    const readers = Array.isArray(value.readers)
      ? value.readers.filter((r): r is string => typeof r === "string" && r.length > 0)
      : [];
    out[hid] = { weeks, readers: [...new Set(readers)].sort() };
    if (wishUntil !== undefined) out[hid].wishUntil = wishUntil;
  }
  return out;
}

function cloneByHousehold(src: ByHousehold): ByHousehold {
  const out: ByHousehold = {};
  for (const [hid, g] of Object.entries(src)) {
    out[hid] = { weeks: { ...g.weeks }, readers: [...g.readers] };
    if (g.wishUntil !== undefined) out[hid].wishUntil = g.wishUntil;
  }
  return out;
}

/** Whether [g] still opens anything: a week, or a wish time. */
function holdsAnything(g: HouseholdGrant): boolean {
  return Object.keys(g.weeks).length > 0 || g.wishUntil !== undefined;
}

/**
 * Drops weeks and wish times whose readers' access has already ended, and
 * households left with neither.
 */
export function pruneEnded(byHousehold: ByHousehold, nowMs: number): ByHousehold {
  const out = cloneByHousehold(byHousehold);
  for (const [hid, g] of Object.entries(out)) {
    for (const wk of Object.keys(g.weeks)) {
      const until = weekUntilMs(wk);
      if (until === null || until <= nowMs) delete g.weeks[wk];
    }
    if (g.wishUntil !== undefined && g.wishUntil <= nowMs) delete g.wishUntil;
    if (!holdsAnything(g)) delete out[hid];
  }
  return out;
}

/** A household's `recipeSharerIds` (del 3b, server-written), well-formed only. */
export function sharerIdsOf(household: Record<string, unknown> | undefined): string[] {
  const raw = household?.recipeSharerIds;
  return Array.isArray(raw)
    ? [...new Set(raw.filter((id): id is string => typeof id === "string" && id.length > 0))]
    : [];
}

/** The readers of a household: its members other than the recipe's owner. */
export function readersFor(ownerId: string, members: readonly string[]): string[] {
  return [...new Set(members)].filter((m) => m !== ownerId && m.length > 0).sort();
}

export interface WeekChange {
  householdId: string;
  weekKey: string;
  ownerId: string;
  /** The household's `memberUserIds` as stored now; empty when it is gone. */
  members: readonly string[];
  /** The live week, read in the same transaction, holds this (owner, recipe). */
  inLiveWeek: boolean;
  /**
   * The owner added this dish to this week in the write being handled. Only
   * a person's own write can say so (see `onHouseholdWeekWritten`).
   */
  addedByOwner: boolean;
  /** A basis written by a trusted server path (`copy`), or undefined. */
  serverBasis?: GrantBasis;
  /** The owner is in the household's `recipeSharerIds` (del 3b). */
  ownerShares?: boolean;
}

/**
 * [stored] after one week's change. A new week gets a basis only when the
 * owner added the dish themselves, a trusted server path names one, the
 * recipe already has a basis other than `wish` in the household (a dish
 * copied on to the next week), the owner shares their collection with the
 * household, or the owner's own wish holds the recipe open. A `share` basis
 * is passed on to a new week only while the owner still shares, so turning
 * sharing off opens no new weeks. An owner no longer in the
 * household takes the household out.
 */
export function applyWeekChange(
  stored: ByHousehold,
  change: WeekChange,
  nowMs: number,
): ByHousehold {
  const out = pruneEnded(stored, nowMs);
  const { householdId: hid, weekKey, ownerId } = change;
  if (!change.members.includes(ownerId) || weekMondayMs(weekKey) === null) {
    delete out[hid];
    return out;
  }
  const g = out[hid] ?? { weeks: {}, readers: [] };
  if (!change.inLiveWeek) {
    delete g.weeks[weekKey];
  } else if (g.weeks[weekKey] === undefined) {
    const shares = change.ownerShares === true;
    const inherited = BASIS_ORDER
      .filter((b) => b !== "share" || shares)
      .find((b) => Object.values(g.weeks).includes(b));
    const wished = g.wishUntil !== undefined && g.wishUntil > nowMs;
    const basis = change.addedByOwner
      ? "owner"
      : change.serverBasis ?? inherited ??
        (shares ? "share" : wished ? "wish" : undefined);
    if (basis !== undefined) g.weeks[weekKey] = basis;
  }
  g.readers = readersFor(ownerId, change.members);
  if (!holdsAnything(g)) {
    delete out[hid];
  } else {
    out[hid] = g;
  }
  return out;
}

/**
 * [stored] after the owner's own wish for the recipe in [householdId], open
 * until [wishUntilMs]. A later wish time replaces an earlier one, never the
 * other way round; an owner who is not a member, or a time already passed,
 * changes nothing.
 */
export function applyWish(
  stored: ByHousehold,
  ownerId: string,
  householdId: string,
  members: readonly string[],
  wishUntilMs: number,
  nowMs: number,
): ByHousehold {
  const out = pruneEnded(stored, nowMs);
  if (!members.includes(ownerId) || wishUntilMs <= nowMs) return out;
  const g = out[householdId] ?? { weeks: {}, readers: [] };
  g.wishUntil = Math.max(g.wishUntil ?? 0, wishUntilMs);
  g.readers = readersFor(ownerId, members);
  out[householdId] = g;
  return out;
}

/**
 * [stored] with [householdId]'s readers set from [members]; the household is
 * taken out when the owner is no longer a member or it is gone.
 */
export function applyMembers(
  stored: ByHousehold,
  ownerId: string,
  householdId: string,
  members: readonly string[],
  nowMs: number,
): ByHousehold {
  const out = pruneEnded(stored, nowMs);
  const g = out[householdId];
  if (g === undefined) return out;
  if (!members.includes(ownerId)) {
    delete out[householdId];
  } else {
    g.readers = readersFor(ownerId, members);
  }
  return out;
}

/**
 * The owner stopped sharing with [householdId]: weeks there whose only basis
 * was the share and that give no readers yet (further ahead than the window
 * from [currentWeekMondayMs]) are dropped. Weeks already giving readers stay
 * until they end.
 */
export function withoutPendingShareWeeks(
  stored: ByHousehold,
  householdId: string,
  currentWeekMondayMs: number,
): ByHousehold {
  const out = cloneByHousehold(stored);
  const g = out[householdId];
  if (g === undefined) return out;
  const horizon = currentWeekMondayMs + ACCESS_WINDOW_WEEKS * WEEK_MS;
  for (const [wk, basis] of Object.entries(g.weeks)) {
    const monday = weekMondayMs(wk);
    if (basis === "share" && monday !== null && monday > horizon) delete g.weeks[wk];
  }
  if (!holdsAnything(g)) delete out[householdId];
  return out;
}

/** [stored] without [uid] as a reader in any household. */
export function withoutReader(stored: ByHousehold, uid: string): ByHousehold {
  const out = cloneByHousehold(stored);
  for (const g of Object.values(out)) g.readers = g.readers.filter((r) => r !== uid);
  return out;
}

/**
 * The fields the recipe rule and the sweeps read, from [byHousehold] and the
 * current week. Null when nothing is left, so the document is deleted.
 *
 * `extendAfter` is the next moment the document must be recomputed: a stored
 * week coming within the window, or, while a week or a wish gives readers, the
 * start of next week (so readers are checked against the household once a
 * week and ended weeks and wish times are pruned). It changes only when the
 * week does, so a save on another day of the same week derives the same
 * document.
 */
export function deriveGrant(
  byHousehold: ByHousehold,
  currentWeekMondayMs: number,
): DerivedGrant | null {
  const householdIds = Object.keys(byHousehold).sort();
  if (householdIds.length === 0) return null;
  const horizon = currentWeekMondayMs + ACCESS_WINDOW_WEEKS * WEEK_MS;
  const nextMonday = currentWeekMondayMs + WEEK_MS;
  const until: Record<string, number> = {};
  let extendAfter: number | null = null;
  let lastUntil = 0;
  for (const hid of householdIds) {
    const g = byHousehold[hid];
    let hidUntil = 0;
    for (const wk of Object.keys(g.weeks)) {
      const monday = weekMondayMs(wk);
      const end = weekUntilMs(wk);
      if (monday === null || end === null) continue;
      lastUntil = Math.max(lastUntil, end);
      if (monday <= horizon) {
        hidUntil = Math.max(hidUntil, end);
      } else {
        const activates = monday - ACCESS_WINDOW_WEEKS * WEEK_MS;
        extendAfter = extendAfter === null ? activates : Math.min(extendAfter, activates);
      }
    }
    if (g.wishUntil !== undefined) {
      lastUntil = Math.max(lastUntil, g.wishUntil);
      hidUntil = Math.max(hidUntil, g.wishUntil);
    }
    if (hidUntil > currentWeekMondayMs) {
      extendAfter = extendAfter === null ? nextMonday : Math.min(extendAfter, nextMonday);
      for (const r of g.readers) until[r] = Math.max(until[r] ?? 0, hidUntil);
    }
  }
  const readerIds = Object.keys(until).sort();
  const readerUntil: Record<string, Timestamp> = {};
  for (const r of readerIds) readerUntil[r] = Timestamp.fromMillis(until[r]);
  return {
    householdIds,
    readerUntil,
    readerIds,
    extendAfter: extendAfter === null ? null : Timestamp.fromMillis(extendAfter),
    expireAt: Timestamp.fromMillis(Math.max(lastUntil, currentWeekMondayMs) + EXPIRE_GRACE_MS),
  };
}

/** [byHousehold] as stored: a wish time as a Timestamp, absent when there is none. */
function storedByHousehold(byHousehold: ByHousehold): Record<string, unknown> {
  const out: Record<string, unknown> = {};
  for (const [hid, g] of Object.entries(byHousehold)) {
    out[hid] = g.wishUntil === undefined
      ? { weeks: g.weeks, readers: g.readers }
      : { weeks: g.weeks, readers: g.readers, wishUntil: Timestamp.fromMillis(g.wishUntil) };
  }
  return out;
}

/** The document to store, or null to delete it. */
export function grantDocument(
  ownerId: string,
  recipeId: string,
  byHousehold: ByHousehold,
  currentWeekMondayMs: number,
): Record<string, unknown> | null {
  const derived = deriveGrant(byHousehold, currentWeekMondayMs);
  if (derived === null) return null;
  return {
    schemaVersion: GRANT_SCHEMA_VERSION,
    ownerId,
    recipeId,
    byHousehold: storedByHousehold(byHousehold),
    ...derived,
  };
}

function canonical(v: unknown): unknown {
  if (v instanceof Timestamp) return { __ts: v.toMillis() };
  if (Array.isArray(v)) return v.map(canonical);
  if (isRecord(v)) {
    const out: Record<string, unknown> = {};
    for (const k of Object.keys(v).sort()) {
      if (k === "updatedAt") continue;
      out[k] = canonical(v[k]);
    }
    return out;
  }
  return v;
}

/** Whether [next] differs from [stored], ignoring `updatedAt`. */
export function grantChanged(
  stored: Record<string, unknown> | undefined,
  next: Record<string, unknown> | null,
): boolean {
  if (stored === undefined) return next !== null;
  if (next === null) return true;
  return JSON.stringify(canonical(stored)) !== JSON.stringify(canonical(next));
}

/** A dish's (owner, recipe) pair key; owner and recipe ids hold no "/". */
export function pairKey(ownerId: string, recipeId: string): string {
  return `${ownerId}/${recipeId}`;
}

/** The (owner, recipe) pairs of a week's `entries` that carry an owner. */
export function dishPairsOf(entries: unknown): Map<string, { ownerId: string; recipeId: string }> {
  const out = new Map<string, { ownerId: string; recipeId: string }>();
  if (!Array.isArray(entries)) return out;
  for (const e of entries) {
    if (!isRecord(e)) continue;
    const { recipeOwnerId, recipeId } = e;
    if (typeof recipeOwnerId !== "string" || typeof recipeId !== "string") continue;
    if (!isValidDocId(recipeOwnerId) || !isValidDocId(recipeId)) continue;
    out.set(pairKey(recipeOwnerId, recipeId), { ownerId: recipeOwnerId, recipeId });
  }
  return out;
}

/** Monday 00:00 UTC of the week [weekKey] names; throws on a bad key. */
export function mondayOf(weekKey: string): number {
  const ms = weekMondayMs(weekKey);
  if (ms === null) throw new Error(`not a week key: ${weekKey}`);
  return ms;
}
