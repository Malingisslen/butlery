# `recipe_links/{code}` — Art. 30 Record

GDPR Article 30 record for the open recipe links (BUT-681). Companion to
`account-subcollections-retention.md`, which has the owner's own row.

| | |
|---|---|
| **Purpose** | Let anyone who has the link read one recipe, for as long as its owner wants. |
| **Lawful basis** | Performance of contract, Art. 6(1)(b): the owner asks for the link. |
| **Data** | The document id is the code. `ownerId`, `recipeId`, `open`, `blockedBy` (`profile_hidden`, `account_closing`, `moderator`), `createdAt`, `openedAt`, and `caseId`, the id of the report by which a moderator stopped it. No recipe text, no name, nothing about who opens it. |
| **Access** | No client (`firestore.rules` has no block for it). Written by `functions/src/recipes/recipe-link-store.ts`. |
| **Stopped** | At once when the owner or a moderator closes it (`functions/src/moderation/close-recipe-link.ts`). Also while a moderator hides the owner's profile and while a deletion of the account is waiting. |
| **Deleted** | When the recipe is deleted or gets members, when the owner makes a new link, and on account deletion by the step `recipe_links` (`ownerId == uid`), which `onUserDeleted` repeats for an account removed directly in Auth. A stopped link's document stays, closed, while the recipe exists or lies in the trash. Otherwise it has no end date: the link works until its owner or a moderator closes it. |
| **Art. 15** | The owner's row, section `recipe_links`. |
| **Not reachable** | What someone has already read or copied from the page. |
