/**
 * What `weekPartiesOk` in firestore.rules accepts and refuses, shared by the
 * own week's and the household week's rules tests (BUT-2546).
 */

/**
 * `PartyNeeds.keys` in lib/models/menu/week_parties.dart; the Dart test
 * `party_needs_rules_keys_test.dart` compares the rules with it.
 */
export const PARTY_NEED_KEYS = [
  "gluten", "mjölk", "ägg", "fisk", "kräftdjur", "blötdjur", "trädnötter",
  "jordnötter", "soja", "sesam", "selleri", "senap", "lupin", "sulfiter",
  "laktos", "skaldjur", "nötter", "vegetarisk", "vegansk",
];

/** Laid over a week whose `parties` is "sat;". */
export const BAD_PARTIES: [string, Record<string, unknown>][] = [
  ["a day that is none", { parties: "lör;" }],
  ["a guest's name among the days", { parties: "sat;Elsa;" }],
  ["a day without its semicolon", { parties: "sat" }],
  ["eight days", { parties: "sat;".repeat(8) }],
  ["days as a list", { parties: ["sat"] }],
  ["days as a map", { parties: { sat: ["nötter"] } }],
  ["days as null", { parties: null }],
  ["a guest's name as a need", { partyNeeds: "sat:elsa;" }],
  ["a guest's name beside a need", { partyNeeds: "sat:nötter,elsa;" }],
  ["a name after the needs", { partyNeeds: "sat:nötter;elsa" }],
  ["a name on a line of its own", { partyNeeds: "sat:nötter;\nelsa" }],
  ["a word that is no food", { partyNeeds: "sat:gravid;" }],
  ["a faith", { partyNeeds: "sat:halal;" }],
  ["a need in capitals", { partyNeeds: "sat:Nötter;" }],
  ["a day with no need", { partyNeeds: "sat:;" }],
  ["a need with no day", { partyNeeds: "nötter;" }],
  ["a repeated need past the length", { partyNeeds: `sat:${"gluten,".repeat(200)}gluten;` }],
  ["needs as a list", { partyNeeds: ["nötter"] }],
  ["needs as a map", { partyNeeds: { sat: "nötter" } }],
  ["needs as null", { partyNeeds: null }],
];
