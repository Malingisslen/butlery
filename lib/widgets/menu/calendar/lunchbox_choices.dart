part of 'lunchbox_sheet.dart';

extension _LunchboxChoices on _LunchboxSheetState {
  List<Widget> _sourceRows(BuildContext context) {
    final l10n = context.l10n;
    final monday = _leftoversDay == null;
    final kept = _kept;
    final leftoversTitle = kept == null
        ? widget.leftoversTitle
        : widget.currentTitle;
    final leftovers = _source == LunchboxSource.leftovers && _box == null;
    final prepDay = _source == LunchboxSource.prepDay;
    final shown = widget.suggestions.take(kLunchboxSuggestionRows).toList();
    final chosenElsewhere =
        _source == LunchboxSource.suggestion &&
        _recipeId != null &&
        !shown.any((r) => r.id == _recipeId);
    return [
      ButlerySheetCard(
        rows: [
          ButleryItemRow(
            key: const ValueKey('lunchbox-source-leftovers'),
            leadingIcon: ButleryIcons.history,
            title: l10n.lunchboxSourceLeftovers,
            subtitle: monday
                ? (leftovers && _recipeTitle != null
                      ? _recipeTitle!
                      : l10n.lunchboxLeftoversPreviousWeek)
                : leftoversTitle == null
                ? l10n.lunchboxLeftoversNone
                : kept != null && kept.fromDay != _leftoversDay
                ? leftoversTitle
                : l10n.lunchboxLeftoversFrom(leftoversTitle),
            enabled: monday || leftoversTitle != null,
            selected: leftovers,
            showCheck: true,
            onTap: monday
                ? () => _pick(LunchboxSource.leftovers, previousWeek: true)
                : kept != null || leftoversTitle == null
                ? null
                : _chooseSameWeekLeftovers,
          ),
          ButleryItemRow(
            key: const ValueKey('lunchbox-source-prepday'),
            leadingIcon: ButleryIcons.refrigerator,
            title: l10n.lunchboxSourcePrepDay,
            subtitle: prepDay && _recipeTitle != null
                ? _recipeTitle!
                : l10n.lunchboxPickDish,
            selected: prepDay,
            showCheck: true,
            onTap: () => _pick(LunchboxSource.prepDay),
          ),
        ],
      ),
      if (widget.stockBoxes != null) _stockSection(),
      ButlerySheetCard(
        rows: [
          if (shown.isEmpty && !chosenElsewhere)
            ButleryItemRow(
              key: const ValueKey('lunchbox-source-suggestion-none'),
              leadingIcon: ButleryIcons.sparkles,
              title: l10n.lunchboxSourceSuggestion,
              subtitle: l10n.lunchboxNoSuggestions,
              enabled: false,
            ),
          for (final recipe in shown)
            _suggestionRow(context, recipe.id, recipe.title),
          if (chosenElsewhere)
            _suggestionRow(context, _recipeId!, _recipeTitle.orEmpty()),
        ],
      ),
    ];
  }

  Widget _stockSection() => LunchboxStockSection(
    loading: _stockLoading,
    failed: _stockFailed,
    stock: _stock ?? const [],
    chosen: _box,
    onSelect: _chooseBox,
  );

  Widget _suggestionRow(BuildContext context, String id, String title) {
    final l10n = context.l10n;
    return ButleryItemRow(
      key: ValueKey('lunchbox-suggestion-$id'),
      leadingIcon: ButleryIcons.sparkles,
      title: l10n.lunchboxSourceSuggestion,
      subtitle: '$title · ${l10n.lunchboxSuitsSubtitle}',
      selected: _source == LunchboxSource.suggestion && _recipeId == id,
      showCheck: true,
      onTap: () => _chooseSuggestion(id, title),
    );
  }

  List<Widget> _takerRows(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(
          AppDimensions.space16,
          AppDimensions.space16,
          AppDimensions.space16,
          AppDimensions.space4,
        ),
        child: SectionHeading(l10n.lunchboxTakersHeading),
      ),
      ButlerySheetCard(
        rows: [
          for (final member in widget.roster)
            PersonCheckRow(
              key: ValueKey('lunchbox-taker-${member.memberId}'),
              name: member.displayName,
              checked: _takers.contains(member.memberId),
              onChanged: (on) => _setTakers(member.memberId, on),
            ),
        ],
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(
          AppDimensions.space16,
          AppDimensions.space4,
          AppDimensions.space16,
          0,
        ),
        child: Text(
          l10n.lunchboxTakersHint,
          style: AppTextStyles.bodySmall.copyWith(color: cs.onSurfaceVariant),
        ),
      ),
    ];
  }
}
