/**
 * Which days of a stored week are over. The day comes from the week's document
 * id, never from `weekStartDate`, which is the saving phone's midnight.
 */

const DAY_MS = 24 * 60 * 60 * 1000;
const DAYS = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"];
const WEEK_KEY = /(?:^|_)(\d{4})-W(0[1-9]|[1-4]\d|5[0-3])$/;

/** The Monday, as UTC midnight, of the ISO week [id] ends with; else null. */
export function mondayOfWeekId(id: string): number | null {
  const match = WEEK_KEY.exec(id);
  if (match === null) return null;
  // 4 January is always in ISO week 1.
  const jan4 = new Date(Date.UTC(Number(match[1]), 0, 4));
  const weekday = jan4.getUTCDay() || 7;
  return jan4.getTime() + (1 - weekday + (Number(match[2]) - 1) * 7) * DAY_MS;
}

/**
 * [needs] without the days before [today] ("YYYY-MM-DD"), or null when no day
 * has passed. A part that names no weekday goes as well: nothing can tell when
 * its day is. A week without a date ([weekMonday] null) loses them all: the app
 * reads no such week, and what is kept there would never go.
 */
export function withoutPassedNeeds(
  needs: string,
  weekMonday: number | null,
  today: string,
): string | null {
  if (weekMonday === null) return "";
  const parts = needs.split(";").filter((p) => p.trim() !== "");
  const kept = parts.filter((part) => {
    const day = DAYS.indexOf(part.split(":")[0].trim());
    if (day < 0) return false;
    return new Date(weekMonday + day * DAY_MS).toISOString().slice(0, 10) >= today;
  });
  return kept.length === parts.length ? null : kept.map((p) => `${p};`).join("");
}
