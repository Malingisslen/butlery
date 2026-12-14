# ADR-0044: Allergy reminder on the shopping list – which data and which words

Date: 2026-11-24 · Ticket: BUT-2494 · Status: decided by Malin 2026-11-24

## Context
Stakeholder review (full panel) of `tasks/but-2494-plan.md`. Malin chose option B: shared household allergies count in the reminder, under consent v2.

## Conflicts
1. Diner profiles. Privacy and Legal: the guardian consent and family DPIA cover menus only, so a child's allergens on the shopping list need their own versioned consent. The plan had counted them. Escalated (legal/privacy, interpretive).
2. Wording. Legal: "välj laktosfri" is an instruction and an item without a box can read as safe; wants softer wording and a standing "read the label" line. Malin approved "välj laktosfri" in the mockup. Escalated (product decision vs legal advice).

## Decision (Malin, 2026-11-24)
1. Diner profiles count, under a new guardian consent version that names the shopping list; a profile consented under the old wording counts for menus only until the guardian approves the new text.
2. The approved wording stays ("Laktos i hushållet, välj laktosfri"), and a line "Påminnelser kan saknas. Läs alltid innehållet." shows at the top of the list whenever a reminder does.

## 2026-12-12 — named reminder (samtycke-namn, Malin 2026-12-12)
SUPERSEDES, for a reminder that names someone, decision 2's wording "Laktos i hushållet, välj laktosfri". When another household member who shared under consent `v3` has the choice, the reminder names them: "Laktos för Anna, välj laktosfri", "Gluten för Anna, välj glutenfri", "Innehåller ofta nötter, som Anna undviker – kolla innehållet" (Kort 1, option A). At most three names, sorted; when someone who may not be named has the same choice (the viewer, a child's or guest's diner profile, a `v1`/`v2` share, a member whose name could not be read) or there are more than three, "och fler i hushållet" ends the list. With no name to show the wording of decision 2 stands. The line "Påminnelser kan saknas. Läs alltid innehållet." is unchanged.
