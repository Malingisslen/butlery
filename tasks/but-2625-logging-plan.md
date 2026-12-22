# En inläsning utan ingredienser loggas inte som lyckad (BUT-2625)

## Fault
`ImportEvent.fromResult` marks any successful result with a recipe as `recipe`, so pasted
text that gave no ingredients at all counted as a successful import in the parse events.

## Change
1. `import_event.dart`: a recipe with no ingredients is `assistance`.
2. Test in `import_manager_parse_event_logging_test.dart`.

The server already stores `assistance` as not successful. For a link this also counts as a
failure on the site's counter, which is correct. Nothing changes on screen.

## Open questions
No architecture-changing unknowns. Assumption: no ingredients means the reading failed,
whatever the channel.

## Kort till Malin
Statistiken räknade en inläsning utan ingredienser som lyckad. Nu räknas den som inte
lyckad. Inget syns annorlunda i appen.
