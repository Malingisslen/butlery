/**
 * The error lines a piece of work prints, as Cloud Logging gets them. Read
 * from the stream and not from the logger's arguments: `logger.error` puts a
 * stack trace in the message on its way out, and an alert policy that matches
 * the exact text then never finds it (BUT-2753).
 */

export type PrintedLine = Record<string, unknown> & { message?: unknown };

export interface Printed {
  /** The lines that are JSON; anything else on the stream is no log entry. */
  lines: PrintedLine[];
  /** What the work threw, or undefined. */
  error: unknown;
}

function parsed(line: string): PrintedLine[] {
  try {
    const value: unknown = JSON.parse(line);
    return value !== null && typeof value === "object" ? [value as PrintedLine] : [];
  } catch {
    return [];
  }
}

export async function printedErrorLines(work: () => unknown): Promise<Printed> {
  const original = process.stderr.write;
  let printed = "";
  process.stderr.write = ((text: string | Uint8Array) => {
    printed += typeof text === "string" ? text : Buffer.from(text).toString("utf8");
    return true;
  }) as typeof original;
  let error: unknown;
  try {
    await work();
  } catch (err) {
    error = err;
  } finally {
    process.stderr.write = original;
  }
  return { lines: printed.split("\n").flatMap(parsed), error };
}
