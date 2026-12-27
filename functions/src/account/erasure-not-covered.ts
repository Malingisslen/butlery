/**
 * BUT-2753: what the row in `deletion_audit_logs` does not answer for, so that
 * `gdprCompliant` is not read as covering it. The allergy or diet a dish in
 * somebody else's week was chosen for is taken off by the household triggers
 * after this run, and `cascade.abandoned` says when they gave up. The same
 * goes for the person's id among who ate what somebody else has cooked
 * (`attendeeMemberIds`, BUT-2739): the cascade has no step or probe for it.
 *
 * Kept out of `request-account-deletion.ts`: `erasure-export-coverage.test.ts`
 * reads that file's source for step labels and would take these for steps.
 */
export const ERASURE_NOT_COVERED = [
  "allergy_reasons_in_others_weeks",
  "attendee_ids_in_others_cook_events",
] as const;
