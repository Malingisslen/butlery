// The merge sheet's parts: the summary, the figures, the details toggle,
// the switch rows and the pantry notice (P6-U02, #inkopmerge).
part of 'shopping_merge_sheet.dart';

/// "5 rätter ger 24 rader. Efter sammanslagning blir det **18 varor**."
/// The line reads in text.secondary; the item count is bold in text.primary
/// (lines 267 and 70).
class _Summary extends StatelessWidget {
  const _Summary({required this.merge});

  final MenuShoppingMergePreview merge;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final items = l.shoppingMergeItemCount(merge.itemCount);
    // Weeks sent together are named by their dates (BUT-2548).
    final sent = merge.source.sent;
    final text = sent == null || sent.weeks.length < 2
        ? l.shoppingMergeSummary(merge.recipeCount, merge.rawRowCount, items)
        : l.shoppingMergeSummaryWeeks(
            merge.recipeCount,
            formatDayMonth(sent.mondays.first),
            formatDayMonth(DateUtils.addDaysToDate(sent.mondays.last, 6)),
            items,
          );
    final style = AppTextStyles.bodyMedium.copyWith(color: cs.onSurfaceVariant);
    final at = text.indexOf(items);
    return Text.rich(
      key: ShoppingMergeSheet.summaryKey,
      at < 0
          ? TextSpan(text: text)
          : TextSpan(
              children: [
                TextSpan(text: text.substring(0, at)),
                TextSpan(
                  text: items,
                  style: AppTextStyles.bodyBold.copyWith(color: cs.onSurface),
                ),
                TextSpan(text: text.substring(at + items.length)),
              ],
            ),
      style: style,
    );
  }
}

/// The three figures: "6 slås samman · 3 konverteras · 6 finns hemma", in
/// cells of the sheet's own paper divided by border.subtle hairlines, 12 px
/// corners (#inkopmerge: cells --r04slot-648 = sheet --r04slot-619).
class _Figures extends StatelessWidget {
  const _Figures({required this.merge});

  final MenuShoppingMergePreview merge;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final cs = Theme.of(context).colorScheme;
    // text.secondary (--r04slot-702), as the summary line.
    final labelStyle = AppTextStyles.captionBase.copyWith(
      color: cs.onSurfaceVariant,
    );
    final figures = [
      ('merged', merge.mergedCount, l.shoppingMergeStatMerged),
      ('converted', merge.convertedCount, l.shoppingMergeStatConverted),
      ('atHome', merge.atHomeCount, l.shoppingMergeStatAtHome),
    ];
    Widget cell((String, int, String) figure) {
      final (id, value, label) = figure;
      return ColoredBox(
        // The sheet's own paper, so only the hairlines set the cells apart,
        // as drawn.
        color: Theme.of(context).bottomSheetTheme.backgroundColor ?? cs.surface,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            vertical: AppDimensions.space12,
            horizontal: AppDimensions.space8,
          ),
          child: MergeSemantics(
            key: ShoppingMergeSheet.statKey(id),
            child: Column(
              children: [
                Text(
                  '$value',
                  style: AppTextStyles.headlineSmall.copyWith(
                    color: cs.onSurface,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: AppDimensions.space4),
                Text(label, textAlign: TextAlign.center, style: labelStyle),
              ],
            ),
          ),
        ),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(AppDimensions.radiusCard),
      child: ButleryOutlinedBox(
        paintOnly: true,
        // border.subtle shows through the 1 px gaps and around the cells.
        color: cs.outlineVariant,
        borderColor: cs.outlineVariant,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final beside =
                (constraints.maxWidth - 2) / 3 - 2 * AppDimensions.space8;
            // A label word wider than a third of the sheet would be cut
            // between letters, so the figures stack instead.
            final stacked =
                widestWord(context, [
                  for (final (_, _, label) in figures) label,
                ], labelStyle) >
                beside;
            if (stacked) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 1,
                children: [for (final figure in figures) cell(figure)],
              );
            }
            return IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 1,
                children: [
                  for (final figure in figures) Expanded(child: cell(figure)),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// "Visa detaljer" / "Dölj detaljer": a 48 dp row between hairlines, the
/// label 14/600 and the chevron in text.link (#inkopmerge draws the old
/// #A15A0A, which text.link replaced, as app_colors.dart records). Open,
/// the lower hairline is text.primary (#inkopmergeoppen).
class _DetailsToggle extends StatelessWidget {
  const _DetailsToggle({required this.open, required this.onTap});

  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final link = context.modeColors.textLink;
    return Semantics(
      button: true,
      expanded: open,
      label: open
          ? l.shoppingMergeHideDetailsA11y
          : l.shoppingMergeShowDetailsA11y,
      excludeSemantics: true,
      child: PressFill(
        surface: PressSurface.base,
        child: InkWell(
          key: ShoppingMergeSheet.detailsToggleKey,
          onTap: onTap,
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: cs.outlineVariant),
                bottom: BorderSide(
                  color: open ? cs.onSurface : cs.outlineVariant,
                ),
              ),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: AppDimensions.spacingXxl,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      open
                          ? l.shoppingMergeHideDetails
                          : l.shoppingMergeShowDetails,
                      style: AppTextStyles.labelLarge.copyWith(color: link),
                    ),
                  ),
                  ButleryIcon(
                    open ? ButleryIcons.chevronUp : ButleryIcons.chevronDown,
                    size: AppDimensions.iconSizeM,
                    color: link,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One switch as drawn: a checkbox, the title 14/700 in text.primary
/// and the description 12/400 in text.secondary, at least 48 dp tall.
class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.which,
    required this.title,
    required this.body,
    required this.value,
    required this.onChanged,
  });

  final ShoppingMergeSwitch which;
  final String title;
  final String body;
  final bool value;

  /// Null switches the row off; its body then says why.
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return MergeSemantics(
      child: PressFill(
        surface: PressSurface.base,
        child: InkWell(
          key: ShoppingMergeSheet.switchKey(which),
          onTap: onChanged == null ? null : () => onChanged!(!value),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppDimensions.spacingXxl,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                vertical: AppDimensions.space8,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ButleryCheckbox(value: value, onChanged: onChanged),
                  const SizedBox(width: AppDimensions.space8),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(
                        top: AppDimensions.space12,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: AppTextStyles.bodyBold.copyWith(
                              color: cs.onSurface,
                            ),
                          ),
                          const SizedBox(height: AppDimensions.space4),
                          Text(
                            body,
                            style: AppTextStyles.captionBase.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What stays off the list because it is at home, with why, and "Slut" to
/// buy it anyway (BUT-2491). A staple has no "Slut": it is always at home.
class _AtHome extends StatelessWidget {
  const _AtHome({
    required this.preview,
    required this.ranOut,
    required this.onToggle,
    super.key,
  });

  final MenuShoppingMergePreview preview;
  final Set<String> ranOut;
  final ValueChanged<String> onToggle;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeading(l.shoppingMergeAtHomeHeading),
        const SizedBox(height: AppDimensions.space8),
        ButlerySheetCard(
          margin: false,
          rows: [
            // One line per name: "Slut" answers for the name.
            for (final row in {
              for (final row in preview.covered) row.name: row,
            }.values)
              _row(context, row),
          ],
        ),
      ],
    );
  }

  Widget _row(BuildContext context, MenuShoppingCoveredRow row) {
    final l = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final out = ranOut.contains(row.name);
    final why = out
        ? l.shoppingMergeGoesOnList
        : row.staple
        ? _capitalised(l.pantryStapleAmount)
        : _why(context, preview.coveredBy[row.name] ?? const []);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AppDimensions.spacingXxl),
      child: Row(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(
                vertical: AppDimensions.space8,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    row.name,
                    style: AppTextStyles.bodyBold.copyWith(color: cs.onSurface),
                  ),
                  if (why.isNotEmpty)
                    Text(
                      why,
                      style: AppTextStyles.captionBase.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (!row.staple)
            ButleryTextButton(
              key: ShoppingMergeSheet.ranOutKey(row.name),
              label: out ? l.shoppingMergeHaveAtHome : l.shoppingMergeRanOut,
              // The button's own word does not say which row it answers for.
              semanticLabel: out
                  ? l.a11yShoppingMergeHaveAtHome(row.name)
                  : l.a11yShoppingMergeRanOut(row.name),
              onPressed: () => onToggle(row.name),
            ),
        ],
      ),
    );
  }

  /// "Tillagd i fredags · 1 l · Kylskåp": the day only for fresh food, which is
  /// left off because it was bought lately.
  String _why(BuildContext context, List<PantryItem> items) {
    final l = context.l10n;
    return [
      // A row too old or past its date is not why this one is left off.
      for (final item in items.where((item) => !FoodKeeping.isGone(item)))
        [
          if (FoodKeeping.isRecent(item) && FoodKeeping.isFreshItem(item))
            switch (FoodKeeping.ageInDays(item)) {
              0 => l.shoppingMergeBoughtToday,
              1 => l.shoppingMergeBoughtYesterday,
              _ => l.shoppingMergeBoughtOn(
                DateFormat.EEEE(l.localeName).format(item.addedAt.toLocal()),
              ),
            },
          if (item.quantity != null)
            '${item.formattedQuantity} ${item.unit}'.trim(),
          _place(l, item.location),
        ].join(' · '),
    ].join(', ');
  }

  String _capitalised(String text) =>
      text.isEmpty ? text : '${text[0].toUpperCase()}${text.substring(1)}';

  String _place(AppLocalizations l, PantryLocation location) =>
      switch (location) {
        PantryLocation.fridge => l.pantryLocationFridge,
        PantryLocation.freezer => l.pantryLocationFreezer,
        PantryLocation.pantry => l.pantryLocationPantry,
        PantryLocation.spiceRack => l.pantryLocationSpiceRack,
      };
}

/// Without this the list silently misses the dishes whose recipe is gone.
class _UnresolvedRecipes extends StatelessWidget {
  const _UnresolvedRecipes({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return DecoratedBox(
      key: ShoppingMergeSheet.unresolvedRecipesKey,
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest,
        border: Border(
          left: BorderSide(
            color: cs.secondary,
            width: AppDimensions.borderWidthAccentEdge,
          ),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppDimensions.space12),
        child: Semantics(
          liveRegion: true,
          child: Text(
            context.l10n.shoppingMergeUnresolvedRecipes(count),
            style: AppTextStyles.captionBase.copyWith(color: cs.onSurface),
          ),
        ),
      ),
    );
  }
}

/// The notice says what happened and what it means, and offers Försök igen
/// (content-style-guide.md:87-97).
class _PantryUnavailable extends StatelessWidget {
  const _PantryUnavailable({required this.retrying, required this.onRetry});

  final bool retrying;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final cs = Theme.of(context).colorScheme;
    return DecoratedBox(
      key: ShoppingMergeSheet.pantryUnavailableKey,
      // The partial-outcome form: surface.raised
      // with a rust edge, cs.secondary in both modes.
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest,
        border: Border(
          left: BorderSide(
            color: cs.secondary,
            width: AppDimensions.borderWidthAccentEdge,
          ),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppDimensions.space12,
          AppDimensions.space8,
          AppDimensions.space8,
          AppDimensions.space8,
        ),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(
                  l.shoppingMergePantryUnavailable,
                  style: AppTextStyles.captionBase.copyWith(
                    color: cs.onSurface,
                  ),
                ),
              ),
            ),
            ButleryTextButton(
              key: ShoppingMergeSheet.pantryRetryKey,
              label: l.commonRetry,
              onPressed: retrying ? null : onRetry,
            ),
          ],
        ),
      ),
    );
  }
}
