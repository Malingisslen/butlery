/**
 * What a person invited to a recipe reads of it, and the recipe it becomes.
 * Pure.
 *
 * Run with: npx ts-node src/__tests__/invited-recipe-copy.test.ts
 */
import { MEMBER_CORE_KEYS, REBUILT_CORE_KEYS } from "../recipes/member-recipe-copy";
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
  "id", "title", "titleLower", "description", "portions", "timeMinutes", "prepTimeMinutes",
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
const core = buildInvitedCore("o", everything());
check("no rating reaches them", NOT_INVITED_CORE_KEYS.every((k) => !(k in core)) && !("rating" in core));
check("nor anything private", !("heirloom" in core));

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
  newRecipeId: "n", userId: "me", sourceRecipeId: "r1", now: "NOW",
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
check("the owner is named nowhere on it", !JSON.stringify(made).includes('"o"'), made);
check("the correction is kept but undated",
  same(madeCore.tagOverrides, { allergenOverrides: { gluten: "free" } }), madeCore.tagOverrides);
check("each photo link once", same(photoLinks({ imageUrls: ["a", "b", 1], thumbnailUrl: "a" }), ["a", "b"]));

console.log(`\n${run - failed}/${run} passed`);
process.exit(failed === 0 ? 0 : 1);
