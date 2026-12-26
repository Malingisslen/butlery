# Lessons Digest — core (auto-loaded)

One line per lesson in `tasks/lessons.md`; the full entries there are the deep reference. The long form each line had before 2026-09-19 is in `tasks/archive/lessons-digest-long-form.md`.
**Sync contract (CLAUDE.md rule #9):** every new lesson gets its one-liner in the same edit.
A Stop-hook tripwire counts the lines across all digest files and warns when they drift.

Routing — put a new line in the file that matches when it is needed:
`lessons-digest.md` (here) for anything that binds any session; `lessons-digest-delivery.md`
for sprint, Linear, worktree, ship-pipeline, gate and reviewer lessons; `lessons-digest-testing.md` for
lessons that only matter while writing or running tests; `lessons-digest-code.md` for lessons
that only bind in app, Cloud Functions or Firestore code.

## Workflow

<!-- The four commit-retry lessons live in the commit gate's own block message
     (workflow-guards/require-review-before-commit.mjs, 2026-08-17), which fires at the
     moment they bite. Do not re-add them here — no digest trigger detects "is committing",
     so you would pay for them every session and still not hold them at the retry. -->

- Feedback right after a deliverable may target the TOOL/process, not the one artifact
- A multi-part agreed initiative gets ONE written plan before any slice ships — chat scrollback is not a backlog.
- Don't hand the user judgment/labor you can derive yourself; defer only product intent, irreversible actions, or external facts. ([Workflow], 2026-06-09)
- Bash `cd` persists across calls — use absolute paths.
- A 403 naming a permission can be a WRONG-IDENTIFIER bug, not a credentials bug
- Verify Edits actually landed (`git diff`) before committing — never trust the commit-message claim.
- A multi-edit script that asserts before its single write loses EVERY edit when one search string is wrong
- "Unreferenced" must be proven against the WHOLE repo, never a hand-picked subset.
- When the user asks for a new mode, deliver ONE mode — no "normal + extra", no spare variants.
- "Map the workflows" means full coverage against a stated universe — never silently curate a sample.
- When citing a deterministic tool's verdict (router tier, gate, test), RUN it and paste output — never assert what it would say.
- A subagent naming a file as "the X path" proves existence, not routing ([Workflow], 2026-07-02)
- `curl` is a DIFFERENT CLIENT from the app — its 403/empty page is not your feature failing. (2026-08-01)
- A blocked gate is a STOP, not a puzzle to route around — never forge a marker
- A new source file can land as a git binary blob — verify `file` says "text" before committing.
- "It's the tooling, not the app" is a CLAIM, not a default — name the mechanism and show the measurement before writing it. (BUT-1837)
- Adding a CALLER changes the callee, even untouched … Check a callee's logs, bounds and errors against the NEW caller's inputs (BUT-1822)
- Anything you WRITE about code is an UNTESTED ASSERTION with a half-life … State the RULE, never the current mechanism (BUT-1786, BUT-1418)
- "I read very little of what you reply" is a CONFIG bug first — grep the always-on setup
- "Not a live bug" is a claim about CALLERS, not about a nullable fallback … Trace UP from the WRITE (BUT-1849)
- A source edit made THROUGH another language inherits ITS escape rules … Write `chr(92)+'b'`. (BUT-1901, 2026-08-19)
- Python and Git Bash resolve `/tmp` to DIFFERENT dirs on Windows … Compare sets in ONE language, strip CR, `mktemp -d`. (2026-08-17)
- A ticket's stated harm can be REFUTED, not merely stale — trace the MECHANISM it cites (BUT-1883)
- Every NUMBER, comparative ("most/every/only"), causal "because" and provenance DATE in a comment must be MEASURED before it is written ([Workflow], 2026-08-20)
- A check run correctly against the WRONG OBJECT is indistinguishable from a clean bill of health (BUT-1921, 2026-08-26)
- `git status` codes and `git diff` are the INDEX's cached view, not a measurement (BUT-1951, 2026-09-05)
- En prissättning som går till Malin har högre bevisbörda än en kodkommentar … Mät varje prisuppgift i koden samma dag som frågan ställs, aldrig ur en post (BUT-1917, BUT-2018, 2026-09-09)
- Ett ärendes ord för felet är inte en enum … Mät vilket status den verkliga populationen producerar innan fixen designas kring ett (BUT-2076, 2026-09-11)
- En statisk sida i ett befintligt hosting-mål publicerar ALLT målet bär — mät vad målet publicerar och vem som når det; olanserat innehåll får en egen sajt med egen grind, och statiska filer behöver ingen build (BUT-890, 2026-10-05)
- En spärr i en `cancel-in-progress`-grupp med varje merge körs nästan aldrig klart — läs senaste FÄRDIGA körning och räkna avbrotten innan du säger att den håller (2026-10-10)
- Hämta main före mätning, och en ny host körs av varje svit som loopar över `reviewHosts` — kör textskaletestet före push (BUT-2395, 2026-10-17)
- Säg aldrig hur en funktion använder AI utan att ha öppnat strategin för VARJE indatatyp — "AI bara som reserv" gällde webbrecept, inte inlägg och videor (2026-10-31)
- Risken att överanpassa styr HUR en fix bevisas (felklass, mätning på data som inte inspirerat den), aldrig OM den byggs; och "X är inte kört" skrivs först efter att resultatmappen öppnats (BUT-2499, 2026-12-19)
- "Testa X … hela systemet" = hela kedjan efter X; räkna upp allt som verkar på objektet efteråt och visa omfånget innan planen skrivs, "osv" = räkna upp resten (2026-12-20)

## UI/UX

- Anchor every "what this product IS" sentence in the doc/code on EVERY run, never in the prior episode ([Workflow], 2026-08-25)
- Heuristic/LLM-derived visible content (headings, tags, parsed amounts) ships WITH its correction UI in the MVP

## Language and Firebase gotchas

- "Affected users" is a CLAIM WITH A TIMESTAMP … Date the window at both ends and check live status before any sentence about who is affected (BUT-1846)
- Read the first three lines of any config/data file before editing it … Fix the SOURCE, re-run the generator ([Workflow], 2026-08-22)
- A CLI's output format is a PLATFORM variable … Reproduce a tool's output on the TARGET platform before parsing it (BUT-1894)
- Never end a reply with a future action in the PRESENT tense — the turn terminates on that sentence and nothing runs. (2026-08-29)

- Ett API-svars ORDNING är ett påstående, inte en garanti … en artefakt som SKRIVS OM av sin egen automatik kan inte dateras av `createdAt` (2026-08-28, 2026-09-17)
- En mening i en användarvänd JURIDISK artefakt om vad som HÄNDER MED DATA är ett påstående om en SKRIVARE, aldrig om en avvikelsepost (BUT-1838, 2026-09-17, [Workflow])
- En "är detta aktuellt?"-fråga mäts först mot ärendets EGEN historik (`git log --all --grep=<ID>` + grep på ID:t), sedan mot koden — ett beslut kan vara fattat i ett annat ärendes ändring utan att statusfältet ändrats (BUT-2094, 2026-09-20)
- Ett upprepat UTFALL är inte en mekanism: öppna hooken/skriptet innan du skriver ned VARFÖR, annars bekräftar varje lyckad körning vanan och ingenting testar förklaringen (2026-09-20)
- En underagent kan ändra en plan-grindad fil via Bash förbi grinden (den lyssnar bara på Edit/Write): stagea aldrig ett sådant diff, spara som patch, återställ och kör planen (BUT-2561, 2026-12-07)
- Plangrinden gäller arbetet, inte verktyget: räkna produktionsfiler före första ändringen och skriv planen först även när du redigerar via Bash (2026-12-21)
- Inga användare före testgruppen: bygg ingen fråga, notis eller flytt för redan sparad data, läs den gamla formen som tom (BUT-2569, 2026-12-21)
- Ett känt fel som inte rättas i samma ändring får ett eget ärende innan det gamla stängs; en kommentar på ett stängt ärende läser ingen (BUT-2700, 2026-12-25)
