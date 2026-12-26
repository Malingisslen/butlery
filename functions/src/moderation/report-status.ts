/**
 * Report status, for both directions of an erasure: the legal hold over the
 * REPORTED person (`erasure-hold.ts`) and the anonymize-instead-of-delete rule
 * for the REPORTER (`account-deletion-cascade.ts`, `reporter-retention.ts`).
 * The cascade cannot import `erasure-hold.ts`, which imports the cascade, so
 * this lives where neither owns it.
 */

/**
 * Every status that is NOT terminal. `closed` is the only finished one —
 * `actioned` reads as done and is deliberately still open: a case a moderator
 * has acted on but not closed keeps its evidence until they close it.
 *
 * An `in` filter over this list, rather than `!=`, is what keeps
 * `hasOpenModerationCase` servable by the single-field indexes.
 */
export const OPEN_REPORT_STATUSES = ["new", "in_review", "actioned"] as const;

/**
 * True only for the exact terminal status. A missing or unrecognised status
 * reads as OPEN, because the two answers do not cost the same: treating an open
 * case as closed destroys its evidence, treating a closed one as open keeps the
 * report until `REPORTER_RETENTION_DAYS` runs out.
 */
export function isClosedReportStatus(status: unknown): boolean {
  return status === "closed";
}

/**
 * The outer cap on keeping a report whose REPORTER has erased their account,
 * counted from that erasure. Malin's call, 2026-09-18: the report is deleted
 * when its case closes, and at the latest after this many days.
 *
 * Its own constant rather than `ERASURE_HOLD_MAX_DAYS`: the two retentions rest
 * on different grounds and about different people, and one number behind two
 * purposes is how it gets changed for the wrong reason.
 */
export const REPORTER_RETENTION_DAYS = 180;

/**
 * The article the reporter-side retention rests on: the obligation to process
 * a notice diligently (DSA Art. 16(6)) is a legal obligation, which is what
 * GDPR Art. 17(3)(b) excepts.
 */
export const REPORTER_RETENTION_BASIS = "GDPR Art. 17(3)(b)";

/**
 * The `resourceType` a reporter-side `RetainedRecord` carries. The client tells
 * the two kinds of notice apart on this value.
 */
export const REPORTS = "reports";

/**
 * BUT-2339: "Det här är inte min rätt" accuses nobody. Any member of a shared
 * menu can write a dish, so the sharer named as `contentOwnerId` is not known
 * to have done anything; such a report gives no strike and no `report_history`
 * row. Other reasons on a dish count against the sharer as
 * on any shared content (ADR-0029).
 */
export function reportCountsAgainstOwner(reason: unknown): boolean {
  return reason !== "misattribution";
}

/** BUT-818: the `source` of a case the server's SafeSearch check filed. */
export const SAFE_SEARCH_SOURCE = "safe_search";

/**
 * A case the image check filed on its own decision. Only the server can write
 * these: the `reports` create rule requires `reporterId` to equal the caller
 * and admits neither the reason `explicit_image` nor the type `image`. `source`
 * alone is client-writable and never trusted by itself.
 */
export function isAutomatedImageReport(data: { [key: string]: unknown } | undefined): boolean {
  return (
    !!data &&
    (data.reporterId === null || data.reporterId === undefined) &&
    data.source === SAFE_SEARCH_SOURCE &&
    data.reason === "explicit_image" &&
    data.contentType === "image"
  );
}

/** BUT-681: the case a moderator files by closing a recipe link. */
export const RECIPE_LINK_SOURCE = "recipe_link";
export const RECIPE_LINK_CONTENT_TYPE = "recipe_link";

/**
 * A case `close-recipe-link.ts` filed. Only the server can write one, for the
 * reasons given on [isAutomatedImageReport]: the type is not one the create
 * rule admits.
 */
export function isModeratedLinkReport(data: { [key: string]: unknown } | undefined): boolean {
  return (
    !!data &&
    (data.reporterId === null || data.reporterId === undefined) &&
    data.source === RECIPE_LINK_SOURCE &&
    data.contentType === RECIPE_LINK_CONTENT_TYPE
  );
}
