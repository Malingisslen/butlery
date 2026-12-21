# Luft i receptsidans topp (variant A "lagom")

Malin chose A: tighter spacing between title, fact row, "Markera som lagat", Näringsvärden and Taggar.

## Changes
- `ButleryExpandedHitArea` (new, `lib/widgets/common`): keeps child layout size and answers touches in a `reach` past each edge.
- `ButleryTapTarget.tight`: keeps the child's size. `ButleryFactButton` uses it for text/link styles.
- `RecipeFactRow`: 8 dp between fact line and cook link.
- `recipe_detail_shared_widgets.dart`: header bottom padding 0.
- `recipe_detail_content.dart`: Taggar heading to pills 4, after tags 4.

## Verify
Widget test for hit area (10 dp outside hits, 30 dp does not), goldens receptdetalj_*, analyze, architecture tests.

## For Malin
The page top gets tighter, and the touch area of the rows is about 34 to 38 dp tall instead of 48 dp.
