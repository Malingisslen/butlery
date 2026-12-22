/**
 * Writes the models close to shutdown as JSON to stdout, `[]` when none is.
 * Run weekly by .github/workflows/llm-model-shutdown.yml, which opens the issue.
 *
 * Usage: cd functions && npx ts-node src/admin/check-model-shutdown.ts
 */

import { shutdownWarnings } from "../llm/model-shutdown-dates";

process.stdout.write(JSON.stringify(shutdownWarnings(new Date())) + "\n");
