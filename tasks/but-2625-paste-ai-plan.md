# AI läser inklistrad text när appen inte hittar några ingredienser (BUT-2625)

Decision: Malin 2026-12-22, card "Ska AI läsa inklistrad text när appen inte hittar några
ingredienser?" -> "Ja, då får AI försöka". The option read: "Bara för den som sagt ja till AI.
Kostar lite per sådan import, och texten i villkoren stäms av."

## Behaviour
The paste screen (`FranSocialaMedierView`) and Smart import, whose field reads "Klistra in länk
eller text här …", read by rules first, as today. AI is asked once,
through the existing `structureRecipe`, only when all of these hold:
1. the rules read the text as one recipe, or none, and found no ingredient in it;
2. the user has consented to AI processing (and a guest has an AI import left);
3. the text is not only a link, no AI call was already made for it, and at least 20
   characters are left after personal details are scrubbed.

If AI finds ingredients, its recipe goes to the editor like any other. In every other case the
user gets exactly today's result. No new text, dialog or view.

**Several recipes in one paste:** AI is not asked. The server answers with one recipe, so it
would swallow the others, and the picker saves without opening the editor, while the policy
promises that AI content is shown for review before it is saved.

**Text handed over from the photo import:** AI is not asked. That screen asks before AI reads a
photo, and the user may just have said no.

## Changes
1. `lib/services/import/pasted_text_ai_strategy.dart` (new): the AI read, over
   `LlmExtractionFallback`. Never picked for an input on its own.
2. `import_manager.dart`: `autoParseMulti(aiWhenNoIngredients:)`, default false, so photo,
   file and social imports are untouched; `autoImport` has the same flag for Smart import.
3. `import_registrations.dart`, `content_module.dart`: consent and guest quota as closures.
4. `text_import_viewmodel.dart`, `fran_sociala_medier_view.dart`: ask for it, reuse an AI
   answer for the same text, and drop an answer to text the user has edited since.
   `smart_import_viewmodel.dart` asks for it and reuses the answer the same way.
5. `parser_shadow_sampler.dart`: no comparison sample for a paste the AI was asked about.
6. `recipe_detail_viewmodel.dart`: "read again" never replaces ingredients with none. A re-read
   of a paste is rules only, so it would otherwise wipe what the AI found.
7. Policy 1.62 (sv, en) and the drafts in `docs/legal`; feature inventory and workflow map.

## Acceptance criteria from the stakeholder panel (router tier "single")
- **Data engineer:** one parse event per paste, strategy `text`, with `usedLlm` and cost, also
  when the AI found nothing. The raw pasted text stays the source artefact.
- **FinOps:** at most one AI call per paste, pressing the button again included; existing
  per-user and global ceilings and both kill switches apply; no comparison sample on top.
- **Legal:** the policy names pasted text before the app sends any. The AI result is marked for
  review as link imports are, and opens in the editor.
- **Privacy/DPO:** nothing leaves the phone without the AI consent, checked before the call and
  again by the server. The consent text already says "länkar, text och foto", so the consent
  version stands. Personal details are scrubbed on the phone and on the server.
- **Monetization:** a guest's paste read by AI counts as one of the three AI imports; with none
  left the rules' result is shown and no sheet opens.
- **Architect:** no `ServiceLocator` in `lib/services`; reuse the link import's fallback; server
  code unchanged.

## Verification
Tests that fail without the change for each condition above, `dart format`, `flutter analyze`,
the affected suites. Not covered: a real call to the model from a phone.

## Order of release
The policy page is published by hand (`deploy-hosting.yml`) and must be out before an app with
this change reaches users.

## Open questions
No architecture-changing unknowns. Assumptions: text shared to the app lands in the same field
and counts as pasted. Smart import is included (coordinator, on Malin's decision, 2026-12-22).

## Kort till Malin
Hittar appen inga ingredienser i en text du klistrar in får AI försöka, om du har sagt ja till
AI. Det blir högst ett AI-anrop per text. Går det inte får du samma resultat som i dag. Innehåller
texten flera recept, eller kommer den från ett foto, frågas AI inte. Integritetspolicyn nämner nu
inklistrad text och behöver publiceras innan appen går ut.
