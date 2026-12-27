/**
 * What a person invited to a recipe reads of it, and the recipe it becomes.
 * Pure.
 *
 * Run with: npx ts-node src/__tests__/invited-recipe-copy.test.ts
 */
import {
  MEMBER_CORE_KEYS,
  REBUILT_CORE_KEYS,
  buildMemberCopy,
  memberCopyChanged,
} from "../recipes/member-recipe-copy";
import { noticeText } from "../recipes/invitation-notices";
import { buildPublicCopy, copyInputsChanged } from "../recipes/public-recipe-copy";
import {
  NOT_INVITED_CORE_KEYS,
  buildConvertedRecipe,
  buildInvitedCore,
  emptyMine,
  invitedContentChanged,
  isAllergenOrDietTag,
  photoLinks,
  readMine,
} from "../recipes/invited-recipe-copy";

type Data = Record<string, unknown>;
let run = 0;
let failed = 0;
function check(name: string, ok: boolean, detail?: unknown): void {
  run++;
  if (!ok) failed++;
  console.log(`  ${ok ? "PASS" : "FAIL"}  ${name}${ok || detail === undefined ? "" : ` — ${JSON.stringify(detail)}`}`);
}
const same = (a: unknown, b: unknown) => JSON.stringify(a) === JSON.stringify(b);

/**
 * Every key a shared recipe's members read, decided on for the invited person.
 * A new one in `MEMBER_CORE_KEYS` reaches them too, so it is decided here.
 */
const INVITED_CORE_KEYS = [
  "id", "title", "titleLower", "description", "portions", "yieldText", "timeMinutes", "prepTimeMinutes",
  "cookTimeMinutes", "ingredients", "structuredIngredients", "ingredientsNormalized",
  "instructions", "instructionSections", "mealType", "cuisine", "difficulty", "sourceUrl",
  "sourceAuthor", "imageUrls", "thumbnailUrl", "isOwnerCopy", "isPublic", "dataChecksum",
  "tagResult", "nutritionInfo", "schemaVersion", "createdAt", "updatedAt", "createdBy",
  "embeddedParts", "tagOverrides",
];
const decided = [...INVITED_CORE_KEYS, ...NOT_INVITED_CORE_KEYS].sort();
check("every key members read is decided on for the invited",
  same(decided, [...MEMBER_CORE_KEYS, ...REBUILT_CORE_KEYS].sort()),
  { missing: [...MEMBER_CORE_KEYS, ...REBUILT_CORE_KEYS].filter((k) => !decided.includes(k)) });

const everything = (extra: Data = {}): Data => ({
  core: {
    ...Object.fromEntries([...MEMBER_CORE_KEYS].map((k) => [k, `v:${k}`])),
    imageUrls: ["a", "b"], thumbnailUrl: "a", rating: 5, heirloom: { note: "x" },
    ...extra,
  },
});
const core = buildInvitedCore("o", everything({ nextWeekAt: "2026-12-26" }));
check("no rating reaches them", NOT_INVITED_CORE_KEYS.every((k) => !(k in core)) && !("rating" in core));
check("nor anything private", !("heirloom" in core) && !("nextWeekAt" in core));

for (const tag of [
  "glutenfri", "Laktosfritt", "utan nötter", "vegansk", "Vegetarisk", "innehåller ägg",
  "gluten free", "nötter", " Mjölk ", "ej ägg", "halal",
]) check(`"${tag}" states an allergen or a diet`, isAllergenOrDietTag(tag));
for (const tag of ["Krämig", "Höst", "Grillat", "Barnkalas", "Fredagsmys"]) {
  check(`"${tag}" does not`, !isAllergenOrDietTag(tag));
}

const tagsOnly = buildInvitedCore("o", { core: { title: "x", tagOverrides: { addedTags: ["Höst"] } } });
check("an added tag shows also when there is no correction",
  same((tagsOnly.tagOverrides as Data).addedTags, ["Höst"]), tagsOnly);
check("a broken tag list is an empty one",
  !("tagOverrides" in buildInvitedCore("o", { core: { title: "x", tagOverrides: null } })) ||
  buildInvitedCore("o", { core: { title: "x", tagOverrides: null } }).tagOverrides === null);

const doc = (extra: Data = {}): Data => ({ core: { title: "x", ingredients: ["a"], ...extra } });
check("the same recipe is no change", !invitedContentChanged("o", doc(), doc()));
check("a cook mark or a rating is no change",
  !invitedContentChanged("o", doc(), doc({ cookCount: 2, rating: 4, averageRating: 4, updatedAt: 9 })));
check("an ingredient is", invitedContentChanged("o", doc(), doc({ ingredients: ["b"] })));
check("an added tag is", invitedContentChanged("o", doc(), doc({ tagOverrides: { addedTags: ["Höst"] } })));
check("a delete and a restore are",
  invitedContentChanged("o", doc(), null) && invitedContentChanged("o", null, doc()));

check("a broken part of one's own reads as empty",
  same(readMine("x"), emptyMine()) &&
  same(readMine({ isFavorite: 1, cookCount: -2, personalTagIds: [1], personalTags: ["x"] }), emptyMine()));

const made = buildConvertedRecipe({
  newRecipeId: "n", userId: "me", ownerId: "o", sourceRecipeId: "r1", now: "NOW",
  core: {
    title: "x", createdBy: "o", isOwnerCopy: true, imageUrls: ["a", "b", "c"], thumbnailUrl: "b",
    tagOverrides: { allergenOverrides: { gluten: "free" }, allergenEditedAt: { gluten: 1 }, lastEditedBy: "o" },
  },
  mine: { ...emptyMine(), cookCount: 0 },
  photos: new Map([["a", "A"], ["b", null]]),
});
const madeCore = made.core as Data;
check("photos that could not be copied are left out",
  same(madeCore.imageUrls, ["A"]) && madeCore.thumbnailUrl === null, madeCore);
const { copiedFromUserId, ...rest } = made;
check("it says whom it came from, in the one place an erasure looks",
  copiedFromUserId === "o" && !JSON.stringify(rest).includes('"o"'), made);

// Shared, invited to or shown on a profile in its turn, the kept recipe must
// not carry the uid on: no erasure looks for it in those copies.
const passedOn: Data = {
  ...made, copiedFromUserId: "UID-X", socialData: { memberPermissions: { me: "admin", friend: "view" } },
};
const cleared: Data = { ...passedOn };
delete cleared.copiedFromUserId;
for (const [name, copy] of [
  ["the members' copy", buildMemberCopy("me", passedOn)],
  ["the invited person's copy", buildInvitedCore("me", passedOn)],
  ["the profile copy", buildPublicCopy("me", "n", passedOn)],
] as const) check(`${name} leaves it out`, copy !== null && !JSON.stringify(copy).includes("UID-X"), copy);
check("taking it off sets no copy in motion",
  !invitedContentChanged("me", passedOn, cleared) && !memberCopyChanged("me", passedOn, cleared) &&
    !copyInputsChanged(passedOn, cleared));
check("the correction is kept but undated",
  same(madeCore.tagOverrides, { allergenOverrides: { gluten: "free" } }), madeCore.tagOverrides);
check("each photo link once", same(photoLinks({ imageUrls: ["a", "b", 1], thumbnailUrl: "a" }), ["a", "b"]));

const words = (...args: Parameters<typeof noticeText>) => Object.values(noticeText(...args)).join(" | ");
check("an invitation is told as in the sketch",
  words("invited", "sv", "Malin", "Lasagne") === "Malin bjuder in dig till ett recept | Lasagne");
check("and so is taking it back", words("withdrawn", "sv", "Malin", "Lasagne") ===
  "Malin har dragit tillbaka inbjudan | Lasagne är nu din egen kopia. Den följer inte längre Malins ändringar.");
check("a name that ends in s gets no other", words("withdrawn", "sv", "Hans", "Lasagne").includes(" Hans ändringar"));
for (const [kind, title] of [
  ["suggested", "Anna föreslår en ändring"],
  ["suggestion_replaced", "Anna har uppdaterat sitt förslag"],
  ["suggestion_used", "Anna har använt ditt förslag"],
  ["suggestion_dismissed", "Anna har avvisat ditt förslag"],
] as const) {
  check(`${kind} is told in fixed words with the recipe's name`,
    words(kind, "sv", "Anna", "Lasagne") === `${title} | Lasagne`);
}
check("a missing name and a missing title are words, not signs",
  words("invited", "sv", "?", "") === "Någon bjuder in dig till ett recept | Receptet");

console.log(`\n${run - failed}/${run} passed`);
process.exit(failed === 0 ? 0 : 1);
