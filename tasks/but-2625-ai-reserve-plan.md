# AI-reserven för länkimport: standardvärden i appen (BUT-2625)

## Fault
`LlmService.isAvailable()` reads `ai_enabled` and `llm_parser_enabled` with `getBool`. Neither
key has a default in the app, and neither is set in Remote Config (staging or prod, read
22 Dec). A missing key reads as false, so the AI fallback for link imports never ran.

## Change
1. `feature_flag_service.dart`: both keys default to true in `_defaults`.
2. `llm_service.dart`: the doc comment names where the defaults live.
3. Test: the defaults handed to Remote Config hold both keys as true.
4. `url_import_strategy.dart`: page text under 20 characters is not sent to AI, since the
   server refuses it and refusals count towards the pause. Two tests.

## Cost and stop switch
More link imports reach `structureRecipe`. The server still enforces per-user and global
rate limits and its own switch (`system/config`), which this change does not touch.
Remote Config set to false still turns the fallback off in the app.

## Not done
Nothing is published to any Remote Config. Pasted text is not sent to AI (separate card).

## Open questions
No architecture-changing unknowns. Assumption: the fallback was meant to be on (the code's
own comment says both keys default to true).

## Kort till Malin
AI-hjälpen för länkar, som ska ta vid när vanlig läsning misslyckas, har aldrig varit
påslagen. Nu slås den på. Det kostar ungefär ett öre per länk som behöver den, med samma
dagsgränser som förut.
