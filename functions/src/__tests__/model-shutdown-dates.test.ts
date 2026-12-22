/**
 * The warning before Google closes a model the server calls.
 *
 * Run: npx ts-node src/__tests__/model-shutdown-dates.test.ts
 */

import { runTests, UnitCase, assertEqual } from "./_unit-runner";
import { PRICING_BY_MODEL } from "../llm/gemini-client";
import {
  MODEL_SHUTDOWN_DATES,
  shutdownWarnings,
  type ModelShutdown,
} from "../llm/model-shutdown-dates";

const at = (day: string): Date => new Date(`${day}T06:15:00Z`);

const cases: UnitCase[] = [
  {
    name: "every model the server may call has a shutdown date, and no other",
    fn: () => {
      assertEqual(
        Object.keys(MODEL_SHUTDOWN_DATES).sort().join(),
        Object.keys(PRICING_BY_MODEL).sort().join(),
        "models",
      );
    },
  },
  {
    name: "warns from 90 days before, on the day and after it",
    fn: () => {
      const dates: Record<string, ModelShutdown> = { m: { shutdownOn: "2027-05-07" } };
      assertEqual(shutdownWarnings(at("2027-02-05"), dates).length, 0, "91 days");
      assertEqual(shutdownWarnings(at("2027-02-06"), dates)[0]?.daysLeft, 90, "90 days");
      assertEqual(shutdownWarnings(at("2027-05-07"), dates)[0]?.daysLeft, 0, "the day");
      assertEqual(shutdownWarnings(at("2027-05-08"), dates)[0]?.daysLeft, -1, "the day after");
    },
  },
  {
    name: "a snooze holds through its last day and then ends",
    fn: () => {
      const dates: Record<string, ModelShutdown> = {
        m: { shutdownOn: "2026-10-20", snoozedUntil: "2027-01-18", snoozeReason: "r" },
      };
      assertEqual(shutdownWarnings(at("2027-01-18"), dates).length, 0, "last snoozed day");
      assertEqual(shutdownWarnings(at("2027-01-19"), dates).length, 1, "day after");
    },
  },
  {
    name: "a snooze gives its reason, and every date parses",
    fn: () => {
      for (const [id, d] of Object.entries(MODEL_SHUTDOWN_DATES)) {
        assertEqual(!d.snoozedUntil || !!d.snoozeReason, true, `${id} snoozeReason`);
      }
      // Throws on a date that is not YYYY-MM-DD.
      shutdownWarnings(at("2030-01-01"));
    },
  },
  {
    name: "the soonest shutdown comes first",
    fn: () => {
      const w = shutdownWarnings(at("2027-05-01"), {
        late: { shutdownOn: "2027-07-01" },
        soon: { shutdownOn: "2027-05-07" },
      });
      assertEqual(w.map((x) => x.modelId).join(), "soon,late", "order");
    },
  },
];

runTests("model-shutdown-dates", cases);
