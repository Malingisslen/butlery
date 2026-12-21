# Luft i Meny (tätare topp)

Malin chose: only Meny's top gets tighter; Inköp stays.

Plan
- `UnderlineTabs(tight)` and `ButleryActionChip(tight)`: opt-in, default false, used only by Meny (toggle, example chips).
- `ButleryMinSizeSemantics` gains `role` and `mergeDescendants` so a tight tab/chip reports a 48x48 rect.
- Meny body: padding top/bottom 16 -> 4 (AppDimensions.space4), `ButleryExpandedHitArea` directly under that padding; chips Wrap runSpacing 8 -> 12 with 6 dp reach each side.
- Regenerate Meny goldens; keep lab Meny example (designlabb.css) in step with them.

Verify: veckomeny_tight_top_test, a11y matrix, golden_linux, architecture, lab-golden-compare --check.

Summary for Malin: the Meny top sits closer together; every control keeps its big touch area, only the empty space between them shrinks.
