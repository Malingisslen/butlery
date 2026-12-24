# Always-on digest of path-scoped rules

Cloud threads do not load rules that have `paths:`. These are the short versions;
the full rule file is the authority, so open it before acting on anything here.

## Accepted deviations (full: `accepted-deviations.md`, `docs/architecture/ACCEPTED_DEVIATIONS.md`)

- Before filing a review finding or proposing "cleanup" of safety, privacy, GDPR-export or
  allergen behaviour, grep the verdict file for the ticket or topic. A decided call is not
  re-proposed. A newer line marked SUPERSEDES wins over the one it names.
- A new deviation is appended to both files in the same edit.

## Design system (full: `design-system.md`)

- Malin's decisions are the goal, never the goldens, the app or the lab. They are rows in
  `docs/loften/`. A changed golden needs its row in the same PR, with `golden:<name>` in the
  last column; CI stops it otherwise.
- Never hand-edit `lib/theme/app_colors*.dart` or `app_text_styles.dart`: change
  `design/tokens.json`, run `dart run tools/design_theme.dart`, and stage both outputs.
- A new view picks a top-bar kind from the table in the full rule (`ButleryPage`); it
  never sets its own bar, title style or colours. No fit means ask Malin.
- Cloche looks and primary-button colour are decided per place; a new place is a
  question for Malin, not a new variant.
- Mockups start from `design/mockup-kit/`, never from today's views.

## Views, sheets, dialogs and fields (full: `docs/loften/utseende.md`, how-to in `ui-conventions.md`)

Read these before the first edit under `lib/views/` or `lib/widgets/`, and put them in the
brief when a subagent does the editing. A new part follows the same rule as the big views;
that is not a question for Malin.

- Paper background everywhere, sheets and dialogs too. What lies on it, rows and fields, is
  white with a soft shadow and no edge; the search field is light green (U-06, U-07, U-13,
  U-16, U-25).
- Rows never lie straight on the paper of a sheet or dialog: `ButlerySheetCard` or
  `ButlerySheetListCard`; on a page `ButleryListSection` (U-06, U-13).
- A sheet opens with `showButlerySheet` and heads with `ButlerySheetHeader` or
  `ButlerySheetFrame`: title to the left, no ×. A dialog is `ButleryDialog` (U-12, U-13).
- Tick boxes are round (`ButleryCheckbox`), one of several is a ring with a dot
  (`ButleryRadioRow`), plus and minus are `boxed_stepper.dart`, switchers are
  `UnderlineTabs`, a "⋮" menu is `ButleryMenu` (U-11, U-14, U-17, U-22, U-23).
- Before the PR: compare each changed view, sheet and dialog with its rows in `docs/loften/`,
  and say in the PR which rows you checked.
