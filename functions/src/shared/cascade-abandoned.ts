import { logger } from "firebase-functions/logger";

/**
 * BUT-2753: the log line the "Cleanup gave up" alert policy in
 * `infrastructure/alerting/setup-gcp-alerts.sh` filters on. The policy matches
 * the exact text, so a reworded message silently disables the alert; a test
 * reads the script and fails if the string is missing from it.
 */
export const CASCADE_ABANDONED_LOG = "cascade.abandoned";

/**
 * Says that [cascade] has given up on its event, which leaves its work undone
 * until somebody runs it again (docs/ops/gcp-alerting-runbook.md).
 *
 * Never a person's or a household's id, an allergen key or a path: the line
 * reaches an inbox. [ingredientId] names a row in the public food registry.
 */
export function logCascadeAbandoned(
  cascade: string,
  eventTime: string | undefined,
  registry: { ingredientId?: string } = {},
): void {
  // `logger.error` puts a stack trace in the message, which the policy's exact
  // match then never finds.
  logger.write({
    severity: "ERROR", message: CASCADE_ABANDONED_LOG, cascade, ...registry, eventTime,
  });
}
