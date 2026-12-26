# Code Style

## File Size

500 lines max; use the facade pattern above it. `recipe_form_viewmodel.dart` is the
worked example.

Exempt: every file listed in `docs/architecture/ACCEPTED_LARGE_FILES.md`, each with a
rationale worth reading before proposing a refactor.

## Service Access

- `ServiceLocator.get<T>()` — constructor injection in DI modules, ServiceLocator in widgets/ViewModels.
- Never `FirebaseFirestore.instance` directly — inject FirestoreRepository.
- Unified services use `.personal`, `.social`, `.realtime` modules (see `butlery-architecture` skill).
- New code uses the project mixins and base classes (see `mixin-advisor` skill).

## Reuse before writing

- Before a new widget, helper, store or service: `node tools/similar_code.mjs <words>` lists what
  `lib/` already has. Extend or call that; two callers of one block means the block moves out.
- Copies already judged are rows in `tools/known_clones.json`. A row marked "lämna" is not a
  finding; do not report it again.

## Syntax

- Use proper models, not Map-based data access.

## Commenting

- WHY not WHAT — code shows what, comments explain intent.
- No doc comments on simple getters or private methods; no section dividers.
- Comments in English. UI strings stay Swedish.
- A wrong comment is deleted, not reworded: replacement text is a new claim nobody has
  measured, and it is where the next false sentence has landed. Correct in place only what
  is directly readable from the code. After a deletion, re-read the sentence left standing.
- A decision record is the exception: supersede it with a dated entry that states what the
  code does and quotes what it retires.

## Documentation files

**Default to not creating one.** Docs that explain what the code does are debt — delete
them and spend the effort on making the code self-explanatory instead. A new committed doc
needs both a reason to exist (decision record, glossary, thin navigation pointer, operating
instructions, machine-consumed data, or written for Malin) **and** something pointing at it,
or a future session never reads it.

Full rubric: `docs/ops/doc-taxonomy.md`. Repo-wide audit: `/docs-sweep`. Scratch notes for
the current task go in `tasks/` and are disposable.
