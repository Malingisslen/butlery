part of 'cooking_mode_view.dart';

/// Left panel displaying scaled ingredients with portion controls.
class _IngredientsPanel extends StatelessWidget {
  final CookingModeViewModel vm;

  const _IngredientsPanel({required this.vm});

  // A recipe without portions is made in halves or whole batches (R-87).
  Widget _batchControls(BuildContext context, Color muted) {
    final l10n = context.l10n;
    final makes = vm.recipe.yieldText.orEmptyTrimmed();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AppDimensions.space16,
          runSpacing: AppDimensions.space8,
          children: [
            Text(
              l10n.batchAmountLabel,
              style: AppTextStyles.bodyBold.copyWith(color: muted),
            ),
            FocusRingSurface(
              brightness: Theme.of(context).colorScheme.brightness,
              child: BatchStepper(
                batch: vm.batch,
                yieldText: vm.recipe.yieldText,
                onChanged: vm.updateBatch,
              ),
            ),
          ],
        ),
        if (makes.isNotEmpty && scaledYield(makes, 1) == null) ...[
          const SizedBox(height: AppDimensions.space8),
          Text(
            l10n.recipeYield(makes),
            style: AppTextStyles.bodyMedium.copyWith(color: muted),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final muted = AppModeColors.textSecondaryOnInk();
    final line = BorderSide(color: AppModeColors.borderOnInk());
    final l10n = context.l10n;

    return ColoredBox(
      color: cookingBase(cs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Portion scaler controls
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(
              horizontal: AppDimensions.space16,
              vertical: AppDimensions.space12,
            ),
            decoration: BoxDecoration(border: Border(bottom: line)),
            // On a portrait tablet the panel is 35 % of about 800 px, too
            // narrow for label and stepper on one line
            // so the stepper wraps under
            // the label instead of overflowing.
            child: !vm.canScalePortions
                ? _batchControls(context, muted)
                : Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: AppDimensions.space16,
                    runSpacing: AppDimensions.space8,
                    children: [
                      Text(
                        l10n.cookingModePortions,
                        style: AppTextStyles.bodyBold.copyWith(color: muted),
                      ),
                      // The box is light in both modes' own sense, so its focus rings
                      // follow the theme and not the dark page around it.
                      FocusRingSurface(
                        brightness: cs.brightness,
                        child: BoxedStepper(
                          fewerLabel: l10n.portionDecrease,
                          moreLabel: l10n.portionIncrease,
                          onFewer:
                              vm.currentPortions >
                                  CookingModeViewModel.minPortions
                              ? () => vm.updatePortions(vm.currentPortions - 1)
                              : null,
                          onMore:
                              vm.currentPortions <
                                  CookingModeViewModel.maxPortions
                              ? () => vm.updatePortions(vm.currentPortions + 1)
                              : null,
                          value: Text(
                            '${vm.currentPortions}',
                            style: AppTextStyles.bodyBold.copyWith(
                              color: cs.onSurface,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
          // Ingredient list. It takes only the room it needs, so the step
          // below keeps the rest when the screen stacks the two.
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.symmetric(
                horizontal: AppDimensions.space16,
                vertical: AppDimensions.space8,
              ),
              children: [
                Semantics(
                  header: true,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppDimensions.space8,
                    ),
                    decoration: BoxDecoration(border: Border(bottom: line)),
                    // A Wrap, not a Row: at large text the count drops under
                    // the heading instead of squeezing it into a broken word.
                    child: SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: AppDimensions.space8,
                        children: [
                          Text(
                            l10n.recipeIngredients.toUpperCase(),
                            style: AppTextStyles.overline.copyWith(
                              color: muted,
                            ),
                          ),
                          Text(
                            l10n.cookingModeIngredientRows(
                              vm.portionLines.values.fold(
                                vm.scaledIngredients.length,
                                (sum, parts) => sum + parts.length - 1,
                              ),
                            ),
                            style: AppTextStyles.bodySmall.copyWith(
                              color: muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                for (final row in vm.ingredientRows)
                  if (row is IngredientHeadingRow)
                    // Component sub-heading ("Deg", "Fyllning"): a labelled
                    // header, never long-pressable (headings aren't
                    // ingredients).
                    Semantics(
                      header: true,
                      child: Padding(
                        padding: const EdgeInsets.only(
                          top: AppDimensions.space16,
                          bottom: AppDimensions.space4,
                        ),
                        child: Text(
                          row.label.toUpperCase(),
                          style: AppTextStyles.overline.copyWith(
                            color: cs.onPrimary,
                          ),
                        ),
                      ),
                    )
                  else
                    ..._ingredientRows(context, row as IngredientLineRow, line),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: AppDimensions.space12,
                  ),
                  child: Row(
                    children: [
                      ButleryIcon(
                        ButleryIcons.refreshCw,
                        size: AppDimensions.iconSizeS,
                        color: muted,
                      ),
                      const SizedBox(width: AppDimensions.space8),
                      Expanded(
                        child: Text(
                          l10n.cookingModeSwapHint,
                          style: AppTextStyles.bodySmall.copyWith(color: muted),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// One row, or one for each portion's food where the row is split.
  Iterable<Widget> _ingredientRows(
    BuildContext context,
    IngredientLineRow line,
    BorderSide rule,
  ) {
    final parts = vm.portionLines[line.ingredientIndex];
    return parts == null
        ? [_ingredientRow(context, line, rule)]
        : [
            for (final part in parts)
              _ingredientRow(context, line, rule, part: part),
          ];
  }

  Widget _ingredientRow(
    BuildContext context,
    IngredientLineRow line,
    BorderSide rule, {
    PortionLine? part,
  }) {
    final cs = Theme.of(context).colorScheme;
    final split = splitIngredientQuantity(part?.text ?? line.text);
    // What is said of the row as the others have it is not said of one
    // person's own food.
    final own = part?.share != null;
    final replaced = own ? null : vm.swapsByRow[line.ingredientIndex]?.original;
    final pick = own ? null : vm.weekPicks[line.ingredientIndex];
    final portionNote = part == null
        ? null
        : context.l10n.portionLineFor(
            part.share == null
                ? portionCount(context.l10n, part.portions)
                : shareWho(context.l10n, part.share),
          );
    final said = [
      ?portionNote,
      if (replaced != null)
        context.l10n.adaptInsteadOf(lowered(replaced))
      else if (pick != null)
        context.l10n.choiceChosenForWeek(pick),
    ];
    final note = said.isEmpty ? null : said.join(' · ');
    void swap() => _showSubstitutionSheet(context, vm, line.ingredientIndex);
    // One node with the whole line, as before the amount got its own column,
    // read as shown ("1,5 dl", not "1 1/2 dl").
    return Semantics(
      label: [
        split.quantity.isEmpty
            ? part?.text ?? line.text
            : '${split.quantity} ${split.name}',
        ?note,
      ].join(', '),
      excludeSemantics: true,
      onLongPress: swap,
      child: GestureDetector(
        // BUT-202: long-press → substitution suggestions sheet.
        // BUT-948 exception: long-press activates substitutions
        // (feature affordance), not multi-select.
        behavior: HitTestBehavior.opaque,
        onLongPress: swap,
        // BUT-2194: a row is a control (long press), so it is at least 48 dp
        // tall (tokens.json touchTarget).
        child: Container(
          constraints: const BoxConstraints(
            minHeight: AppDimensions.minTouchTarget,
          ),
          padding: const EdgeInsets.symmetric(vertical: AppDimensions.space8),
          decoration: BoxDecoration(border: Border(bottom: rule)),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final quantityWidth = math.min(
                _quantityColumnWidth *
                    MediaQuery.textScalerOf(context).scale(1),
                constraints.maxWidth * 0.4,
              );
              final nameStyle = AppTextStyles.bodyLarge.copyWith(
                color: cs.onPrimary,
              );
              // At large text the amount column leaves the name a sliver and
              // breaks its words, so the amount goes above the name.
              final stacked =
                  split.quantity.isNotEmpty &&
                  isLargeText(context) &&
                  widestWord(context, [split.name], nameStyle) >
                      constraints.maxWidth - quantityWidth;
              final amount = Text(
                split.quantity,
                style: AppTextStyles.bodyLargeBold.copyWith(
                  color: cs.onPrimary,
                ),
              );
              final name = note == null
                  ? Text(split.name, style: nameStyle)
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(split.name, style: nameStyle),
                        Text(
                          note,
                          style: AppTextStyles.bodySmall.copyWith(
                            color: AppModeColors.textSecondaryOnInk(),
                          ),
                        ),
                      ],
                    );
              if (stacked) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [amount, name],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  if (split.quantity.isNotEmpty)
                    SizedBox(width: quantityWidth, child: amount),
                  Expanded(child: name),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  /// Why this line gets no "Byt i receptet", or null when it does.
  String? _whyNotReplace(
    BuildContext context,
    CookingModeViewModel vm,
    int index,
  ) {
    final recipe = vm.recipe;
    if (vm.isSwappedForWeek(index)) {
      return context.l10n.cookingModeSubstitutionWeekSwap;
    }
    final userId = ServiceLocator.tryGet<PermissionService>()?.currentUserId;
    if (!canSaveSwap(recipe, userId)) {
      return context.l10n.cookingModeSubstitutionNotYours;
    }
    const probe = IngredientSubstitution(name: 'x', ratio: 1);
    if (swappedIngredientLine(recipe.ingredients[index], probe) == null) {
      return context.l10n.cookingModeSubstitutionUnreadable;
    }
    return null;
  }

  /// BUT-202: Fetches substitution suggestions and opens the bottom sheet.
  /// If the user selects a substitute, route the replace through
  /// [UnifiedRecipeService.updateIngredient] — reuses the existing edit
  /// path, no new repository method this sprint.
  Future<void> _showSubstitutionSheet(
    BuildContext context,
    CookingModeViewModel vm,
    int index,
  ) async {
    final service = ServiceLocator.tryGet<SubstitutionSuggestionService>();
    final recipeService = ServiceLocator.tryGet<UnifiedRecipeService>();
    final ingredientLine = vm.scaledIngredients[index];
    final cannotReplace = _whyNotReplace(context, vm, index);

    // One that cannot stand in the line ("4 kycklingfiléer") is left out,
    // unless nothing here can be replaced and the list is for reading.
    final extraAvoided = vm.householdAllergens;
    final guestNeeds = vm.guestNeedsKeys;
    final offered = service == null
        ? const <IngredientSubstitution>[]
        : (extraAvoided != null || guestNeeds.isNotEmpty)
        ? await service.suggestForAvoided(
            ingredientLine,
            extraAvoided: extraAvoided,
            guestNeeds: guestNeeds,
          )
        : await service.suggestFor(ingredientLine);
    final suggestions = [
      for (final swap in offered)
        if (cannotReplace != null ||
            swappedIngredientLine(vm.recipe.ingredients[index], swap) != null)
          swap,
    ];

    // BUT-1360: the lexicon lookup needs Firestore, so an empty result while
    // offline almost always means "couldn't reach the data" rather than "no
    // substitutes exist". Surface that explicitly. Only consulted when the list
    // is empty — cached suggestions still render normally offline.
    final isOffline =
        suggestions.isEmpty &&
        ServiceLocator.tryGet<ConnectivityMonitoringService>()
                ?.isConnectedToInternet ==
            false;

    if (!context.mounted) return;

    final chosen = await SubstitutionBottomSheet.show(
      context: context,
      ingredientName: ingredientLine,
      suggestions: suggestions,
      isOffline: isOffline,
      cannotReplaceReason: cannotReplace,
    );

    if (chosen == null) return;
    if (!context.mounted) return;

    // Graceful degradation: if the recipe service isn't resolvable (e.g. in
    // a constrained test harness), log and toast rather than throwing.
    if (recipeService == null) {
      SnackBarUtils.showInfo(context, context.l10n.cookingModeOpenEditToSwap);
      return;
    }

    await persistCookingSubstitution(
      context,
      recipeService,
      recipe: vm.recipe,
      index: index,
      swap: chosen,
      onRecipeChanged: vm.replaceRecipe,
    );
  }
}
