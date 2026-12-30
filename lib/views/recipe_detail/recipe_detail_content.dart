// lib/views/recipe_detail/recipe_detail_content.dart
//
// Ingredients and instructions: text tabs on a phone, both at once where the
// caller has the room ([RecipeDetailContent.tabbed] false).

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:butlery/widgets/menu/adapt/adapt_labels.dart';
import 'package:butlery/widgets/menu/adapt/entry_swaps.dart';
import 'package:butlery/views/recipe_detail/handlers/recipe_adapt_handler.dart';
import 'package:butlery/widgets/menu/adapt/scale_lines.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/menu/adapt/swap_notes.dart';
import 'package:butlery/widgets/menu/adapt/portion_apart_note.dart';
import 'package:butlery/widgets/menu/adapt/portion_labels.dart';
import 'package:butlery/viewmodels/cooking/portion_lines.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/services/cooking/shown_swaps.dart';
import 'package:butlery/services/menu/entry_choices.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/utils/text/ingredient_swap.dart';
import 'package:butlery/services/recipe/ingredient_swap_action.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/captured_snackbars.dart';
import 'package:butlery/models/recipe/ingredient_display_row.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/cooking/step_timer_service.dart';
import 'package:butlery/services/notifications/local_timer_notification_service.dart';
import 'package:butlery/services/notifications/notification_permission_service.dart';
import 'package:butlery/utils/duration_parser.dart';
import 'package:butlery/utils/text/ingredient_parser.dart';
import 'package:butlery/utils/text/text_formatting.dart';
import 'package:butlery/utils/text/swedish_character_normalizer.dart';
import 'package:butlery/viewmodels/recipe/recipe_choice_reading.dart';
import 'package:butlery/viewmodels/recipe_detail_viewmodel.dart';
import 'package:butlery/widgets/common/layout/butlery_divider.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/input/portion_scaler.dart';
import 'package:butlery/models/recipe/batch_size.dart';
import 'package:butlery/widgets/common/input/batch_scaler.dart';
import 'package:butlery/widgets/cooking/inline_timer_text.dart';
import 'package:butlery/widgets/recipe/recipe_step_timer.dart';
import 'package:butlery/widgets/recipe/ingredient_substitution_sheet.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_opacity.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/widgets/common/press_fill.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/widgets/recipe/recipe_section_heading.dart';
import 'package:butlery/widgets/recipe/recipe_step_row.dart';
import 'package:butlery/widgets/recipe/ingredient_suggestion_row.dart';
import 'package:butlery/models/cooking/ingredient_substitution.dart';
import 'package:butlery/widgets/common/input/butlery_checkbox.dart';
import 'package:butlery/widgets/common/navigation/underline_tabs.dart';
import 'package:butlery/widgets/common/surfaces/butlery_card_surface.dart';

enum _RecipeTab { ingredients, instructions }

class RecipeDetailContent extends StatefulWidget {
  final RecipeDetailViewModel viewModel;
  final List<String> scaledIngredients;
  final int currentPortions;

  /// The chosen amount of a recipe without portions.
  final BatchSize batch;
  final void Function(BatchSize, List<String>)? onBatchChanged;
  final Function(int, List<String>) onPortionChanged;

  /// User allergen preferences for filtering displayed allergens
  final Set<String>? userAllergenPrefs;

  /// User dietary preferences for filtering displayed dietary info
  final Set<String>? userDietaryPrefs;

  /// Whether to show ingredient coverage indicator
  final bool showCoverage;

  /// Ingredients and instructions behind two tabs; false shows both at once.
  final bool tabbed;

  const RecipeDetailContent({
    super.key,
    required this.viewModel,
    required this.scaledIngredients,
    required this.currentPortions,
    this.batch = BatchSize.one,
    this.onBatchChanged,
    required this.onPortionChanged,
    this.userAllergenPrefs,
    this.userDietaryPrefs,
    this.showCoverage = true,
    this.tabbed = true,
  });

  @override
  State<RecipeDetailContent> createState() => _RecipeDetailContentState();
}

class _RecipeDetailContentState extends State<RecipeDetailContent> {
  /// Tracks which instruction steps are completed (local state, not persisted).
  final Set<int> _completedSteps = {};

  /// Ingredient rows ticked off while cooking (local state, not persisted).
  /// The second number is the line of a row split between portions.
  final Set<(int, int)> _checkedIngredients = {};

  _RecipeTab _tab = _RecipeTab.ingredients;

  /// Section-grouped rows (headings + lines), memoized: rebuilt only when the
  /// scaled ingredient lines change (portion scaling), not on every rebuild.
  /// Pairs the recipe's structured entries (for `section`) with the scaled
  /// display strings — see [IngredientDisplayRow.build].
  late List<IngredientDisplayRow> _ingredientRows;

  /// Null where the service is not registered: the chips then keep their
  /// phrase and nothing starts.
  StepTimerService? _timerService;

  RecipeDetailViewModel get viewModel => widget.viewModel;
  List<String> get scaledIngredients => widget.scaledIngredients;
  int get currentPortions => widget.currentPortions;
  Function(int, List<String>) get onPortionChanged => widget.onPortionChanged;
  Set<String>? get userAllergenPrefs => widget.userAllergenPrefs;
  Set<String>? get userDietaryPrefs => widget.userDietaryPrefs;
  bool get showCoverage => widget.showCoverage;

  @override
  void initState() {
    super.initState();
    _timerService = ServiceLocator.tryGet<StepTimerService>();
    _rebuildIngredientRows();
  }

  @override
  void didUpdateWidget(RecipeDetailContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Rescaling passes a new scaledIngredients list; rebuild the grouped rows.
    if (!identical(oldWidget.scaledIngredients, widget.scaledIngredients)) {
      _rebuildIngredientRows();
    }
  }

  void _rebuildIngredientRows() {
    _ingredientRows = IngredientDisplayRow.build(
      viewModel.recipe.structuredIngredients,
      scaledIngredients,
    );
  }

  /// The free-with-a-choice reading for the tracked keys (BUT-2483), read once per build
  /// for every ingredient row.
  RecipeChoiceReading? _choices;

  /// What the week chose on each line, read once per build as [_choices].
  late Map<int, String> _weekPicks;

  /// The week dish's swaps, by the row each one stands on.
  late Map<int, ShownSwap> _swaps;

  /// The swapped lines and the written ones at the amounts on screen.
  late List<String> _swappedLines;

  /// Every swap, those on one person's portion included.
  late List<ShownSwap> _allSwaps;

  /// The rows written once for each portion's food, by ingredient row.
  late Map<int, List<PortionLine>> _portionLines;

  /// Which steps name a swapped food.
  late ({List<List<ShownSwap>> bySteps, List<ShownSwap> unplaced}) _stepSwaps;

  /// Null where the week's dish may not be changed.
  RecipeAdapt? get _adjust {
    final adapt = recipeAdaptOf(context);
    return adapt != null && dishSwapsOn && adapt.canChangeWeek ? adapt : null;
  }

  void _readSwaps() {
    final variants = viewModel.weekVariants ?? const <EntryVariant>[];
    _allSwaps = ShownSwaps.all(viewModel.recipe, variants);
    _swaps = {
      for (final swap in _allSwaps)
        if (!swap.onPortion) swap.index: swap,
    };
    _portionLines = PortionLines.of(
      viewModel.recipe,
      variants,
      portions: currentPortions,
    );
    _stepSwaps = ShownSwaps.inSteps(
      viewModel.recipe.instructions,
      ShownSwaps.all(viewModel.recipe, variants, includeChoices: true),
    );
    _swappedLines = _swaps.isEmpty
        ? const []
        : scaleLines(
            viewModel.recipeWithSwaps,
            portions: currentPortions,
            batch: widget.batch,
          );
  }

  /// The recipe the rows are judged by, read once per build as [_choices].
  late Recipe _cooked;

  @override
  Widget build(BuildContext context) {
    _cooked = viewModel.cookedRecipe;
    _readSwaps();
    _choices = RecipeChoiceReading.of(
      _cooked,
      weekVariants: viewModel.weekVariants,
      allergens: userAllergenPrefs,
      diets: userDietaryPrefs,
    );
    _weekPicks = EntryChoices.picksToCook(
      _cooked,
      viewModel.weekVariants ?? const [],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.tabbed) ...[
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppDimensions.space16,
            ),
            child: UnderlineTabs<_RecipeTab>(
              values: _RecipeTab.values,
              labelOf: (tab) => switch (tab) {
                _RecipeTab.ingredients => context.l10n.recipeIngredients,
                _RecipeTab.instructions => context.l10n.recipeInstructions,
              },
              selected: _tab,
              onChanged: (tab) => setState(() => _tab = tab),
              fitAll: true,
            ),
          ),
          const SizedBox(height: AppDimensions.space16),
          if (_tab == _RecipeTab.ingredients)
            _buildIngredientsSection(context)
          else
            _buildInstructionsSection(context),
        ] else
          // Wide screen: the two lists share the width instead of stacking.
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _buildIngredientsSection(context)),
              Expanded(child: _buildInstructionsSection(context)),
            ],
          ),
      ],
    );
  }

  /// Ingredients as one white card: the portion row on top, then the lines.
  Widget _buildIngredientsSection(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!widget.tabbed)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppDimensions.space16,
              0,
              AppDimensions.space16,
              AppDimensions.space8,
            ),
            child: Semantics(
              header: true,
              child: Text(
                context.l10n.recipeIngredients,
                style: AppTextStyles.titleBold.copyWith(color: cs.onSurface),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppDimensions.space16,
          ),
          child: ButleryCardSurface(
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppDimensions.space12,
                    vertical: AppDimensions.space8,
                  ),
                  child: (viewModel.recipe.portions ?? 0) > 0
                      ? _amountRow(context, _buildPortionScaler(context))
                      : _batchRows(context),
                ),
                const ButleryDivider(spacing: 1),
                _buildIngredientsContent(context),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Instructions section: the steps as white rows.
  Widget _buildInstructionsSection(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!widget.tabbed)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppDimensions.space16,
              0,
              AppDimensions.space16,
              AppDimensions.space8,
            ),
            child: Semantics(
              header: true,
              child: Text(
                context.l10n.recipeInstructions,
                style: AppTextStyles.titleBold.copyWith(color: cs.onSurface),
              ),
            ),
          ),
        _buildInstructionsContent(context),
      ],
    );
  }

  Widget _buildIngredientsContent(BuildContext context) {
    return ListView.builder(
      // A ListView without padding takes the system insets as padding.
      padding: EdgeInsets.zero,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: _ingredientRows.length,
      itemBuilder: (context, index) => _buildDisplayRow(context, index),
    );
  }

  Widget _buildDisplayRow(BuildContext context, int index) {
    final row = _ingredientRows[index];
    if (row is IngredientHeadingRow) {
      return _buildSectionHeading(context, row.label);
    }
    final line = row as IngredientLineRow;
    // Divider between consecutive ingredient lines; a heading already provides
    // visual separation, so no divider immediately below one (or at the top).
    final prevIsLine =
        index > 0 && _ingredientRows[index - 1] is IngredientLineRow;
    final parts = _portionLines[line.ingredientIndex];
    if (parts == null) {
      return _buildIngredientRow(
        context,
        index,
        line.text,
        ingredientIndex: line.ingredientIndex,
        showDivider: prevIsLine,
        weekPick: _weekPicks[line.ingredientIndex],
      );
    }
    return Column(
      children: [
        for (final (n, part) in parts.indexed)
          _buildIngredientRow(
            context,
            index,
            part.text,
            ingredientIndex: line.ingredientIndex,
            showDivider: prevIsLine || n > 0,
            weekPick: part.share == null
                ? _weekPicks[line.ingredientIndex]
                : null,
            part: part,
            partIndex: n,
          ),
      ],
    );
  }

  /// The needs the swaps on [ingredientIndex] were made for: a person's own
  /// food is not said to hold what it was swapped to be without.
  Set<String> _swappedFor(int ingredientIndex) => {
    for (final v in viewModel.weekVariants ?? const <EntryVariant>[])
      if (v.isPortionSwap && v.ingredientIndex == ingredientIndex) ?v.reasonKey,
  };

  /// An ingredient heading; a baked-in part's also says where it came from
  /// and opens the original when it is loaded (BUT-2519).
  Widget _buildSectionHeading(BuildContext context, String label) {
    final part = viewModel.recipe.core.embeddedPartFor(label);
    final source = part == null ? null : viewModel.partSource(part);
    return RecipeSectionHeading(
      label: label,
      sourceTitle: part?.sourceTitle,
      onOpenSource: source == null
          ? null
          : () => Navigator.pushNamed(
              context,
              Routes.recipeDetail,
              arguments: source,
            ),
    );
  }

  Widget _buildIngredientRow(
    BuildContext context,
    int index,
    String written, {
    required int ingredientIndex,
    required bool showDivider,
    String? weekPick,
    PortionLine? part,
    int partIndex = 0,
  }) {
    final own = part?.share != null;
    final swapped =
        !own &&
        _swaps.containsKey(ingredientIndex) &&
        ingredientIndex < _swappedLines.length;
    // A split row is already written in the amount its portions need.
    final ingredient = part == null && swapped
        ? _swappedLines[ingredientIndex]
        : written;
    final cs = Theme.of(context).colorScheme;
    final parsed = IngredientParser.parseIngredient(ingredient);
    final matched = _matchedAllergen(parsed.name);
    final allergen = own && _swappedFor(ingredientIndex).contains(matched)
        ? null
        : matched;
    final isAllergen = allergen != null;
    final tick = (index, partIndex);
    final isChecked = _checkedIngredients.contains(tick);
    return Column(
      children: [
        if (showDivider)
          const ButleryDivider(
            spacing: 1,
            indent: AppDimensions.space12,
            endIndent: AppDimensions.space12,
          ),
        Semantics(
          label: context.l10n.a11yToggleIngredientDone,
          button: true,
          toggled: isChecked,
          // Long-press is invisible, so screen readers get the same swap
          // flow as a named action.
          customSemanticsActions: {
            CustomSemanticsAction(
              label: context.l10n.a11yShowSubstitutionsFor,
            ): () =>
                _showSubstitutionSheet(context, parsed.name),
          },
          child: PressFill(
            surface: PressSurface.base,
            child: InkWell(
              onTap: () => _toggleIngredient(tick),
              // BUT-948 exception: long-press opens the ingredient's
              // substitution sheet (Malin 2026-12), not multi-select.
              onLongPress: () => _showSubstitutionSheet(context, parsed.name),
              child: ConstrainedBox(
                // BUT-2194: a row is a control (tap), so it is at least 48 dp tall
                // (tokens.json touchTarget).
                constraints: const BoxConstraints(
                  minHeight: AppDimensions.minTouchTarget,
                ),
                child: ColoredBox(
                  color: isChecked
                      ? cs.surfaceContainerHighest.withValues(
                          alpha: AppOpacity.onPaper40,
                        )
                      : Colors.transparent,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppDimensions.space8,
                      horizontal: AppDimensions.space12,
                    ),
                    child: Builder(
                      builder: (context) {
                        // "salt" parses as 1, but the recipe never said 1.
                        final hasAmount =
                            parsed.unit.isNotEmpty ||
                            IngredientParser.statedQuantity(
                                  ingredient,
                                  parsed.quantity,
                                ) !=
                                null;
                        // "ca 2 dl", "2-3 tomater": the written amount says
                        // more than the number read from it.
                        final quantity =
                            IngredientParser.writtenAmount(ingredient) ??
                            _formatQuantity(parsed.quantity);
                        final amount = !hasAmount
                            ? null
                            : parsed.unit.isNotEmpty
                            ? '$quantity ${parsed.unit}'
                            : quantity;
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ButleryCheckboxMark(
                              checked: isChecked,
                            ),
                            const SizedBox(width: AppDimensions.space12),
                            // R-57: amount and name on one line, the amount in
                            // bold directly before the name.
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text.rich(
                                    TextSpan(
                                      children: [
                                        if (isAllergen)
                                          WidgetSpan(
                                            alignment:
                                                PlaceholderAlignment.middle,
                                            child: Padding(
                                              padding:
                                                  const EdgeInsetsDirectional.only(
                                                    end: AppDimensions.space4,
                                                  ),
                                              child: ButleryIcon(
                                                ButleryIcons.triangleAlert,
                                                size: AppDimensions.iconSizeS,
                                                color: cs.error,
                                              ),
                                            ),
                                          ),
                                        if (amount != null)
                                          TextSpan(
                                            text: '$amount ',
                                            style: AppTextStyles.bodyBold
                                                .copyWith(
                                                  color: cs.onSurface,
                                                  fontFeatures: const [
                                                    FontFeature.tabularFigures(),
                                                  ],
                                                ),
                                          ),
                                        TextSpan(text: parsed.name),
                                      ],
                                    ),
                                    style: AppTextStyles.bodyMedium.copyWith(
                                      color: isAllergen
                                          ? cs.error
                                          : cs.onSurface,
                                    ),
                                  ),
                                  if (isAllergen)
                                    Text(
                                      context.l10n.allergenContainsLabel(
                                        allergen,
                                      ),
                                      style: AppTextStyles.bodySmall.copyWith(
                                        color: cs.error,
                                      ),
                                    ),
                                  if (part != null)
                                    Text(
                                      context.l10n.portionLineFor(
                                        part.share == null
                                            ? portionCount(
                                                context.l10n,
                                                part.portions,
                                              )
                                            : shareWho(
                                                context.l10n,
                                                part.share,
                                              ),
                                      ),
                                      style: AppTextStyles.bodySmall.copyWith(
                                        color: cs.onSurfaceVariant,
                                      ),
                                    ),
                                  if (swapped)
                                    Text(
                                      context.l10n.adaptInsteadOf(
                                        lowered(
                                          part == null
                                              ? written
                                              : _swaps[ingredientIndex]!
                                                    .original,
                                        ),
                                      ),
                                      style: AppTextStyles.bodySmall.copyWith(
                                        color: cs.onSurfaceVariant,
                                      ),
                                    ),
                                  if (weekPick != null)
                                    Text(
                                      context.l10n.choiceChosenForWeek(
                                        weekPick,
                                      ),
                                      style: AppTextStyles.bodySmall.copyWith(
                                        color: cs.onSurfaceVariant,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        // Saving a swap into a split row would lapse the portion's own.
        if (part == null &&
            _canSuggestSwap &&
            _lineCanBeSwapped(ingredientIndex))
          IngredientSuggestionRow(
            ingredientName: parsed.name,
            allergenKeys: userAllergenPrefs!,
            onSwap: (swap) => _applySwap(ingredientIndex, swap),
            fitsLine: (swap) =>
                swappedIngredientLine(
                  viewModel.recipe.ingredients[ingredientIndex],
                  swap,
                ) !=
                null,
          ),
      ],
    );
  }

  /// A swap writes to the recipe, so only the owner's own recipe offers one.
  bool get _canSuggestSwap =>
      (userAllergenPrefs?.isNotEmpty ?? false) &&
      canSaveSwap(
        viewModel.recipe,
        ServiceLocator.tryGet<PermissionService>()?.currentUserId,
      );

  /// False for a line a swap would garble (see [swappedIngredientLine]), and
  /// for one the week's dish already swapped.
  bool _lineCanBeSwapped(int index) {
    final lines = viewModel.recipe.ingredients;
    if (index >= 0 &&
        index < lines.length &&
        _cooked.ingredients[index] != lines[index]) {
      return false;
    }
    const probe = IngredientSubstitution(name: 'x', ratio: 1);
    return index >= 0 &&
        index < lines.length &&
        swappedIngredientLine(lines[index], probe) != null;
  }

  Future<void> _applySwap(int index, IngredientSubstitution swap) async {
    final snackBars = CapturedSnackBars.capture(context);
    final failed = context.l10n.ingredientSwapFailed;
    IngredientSwapUndo? undo;
    try {
      undo = await applyIngredientSwap(
        viewModel.recipeService,
        recipe: viewModel.recipe,
        index: index,
        swap: swap,
      );
    } catch (e) {
      AppLogger.error('Ingredient swap failed', e);
    }
    if (!mounted) return;
    if (undo == null) {
      snackBars.showFailure(what: failed);
      return;
    }
    final restore = undo;
    final undoFailed = context.l10n.ingredientSwapUndoFailed;
    SnackBarUtils.showUndo(
      context,
      context.l10n.cookingModeSubstitutionApplied,
      onUndo: () async {
        var restored = false;
        try {
          restored = await restore();
        } catch (e) {
          AppLogger.error('Undoing the ingredient swap failed', e);
        }
        if (!restored) snackBars.showFailure(what: undoFailed);
      },
    );
  }

  /// Instructions tab with checkable steps.
  Widget _buildInstructionsContent(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final instructions = viewModel.recipe.instructions;
    if (instructions.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(AppDimensions.space16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PortionApartNote(_allSwaps),
            Text(
              context.l10n.recipeNoInstructions,
              style: AppTextStyles.bodyMedium.copyWith(
                color: cs.onSurfaceVariant,
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
        ),
      );
    }

    // BUT-2518: step headings group the steps like ingredient headings.
    final rows = IngredientDisplayRow.buildSteps(
      instructions,
      viewModel.recipe.core.alignedInstructionSections,
    );
    // The step the cook is on: the first one not yet ticked.
    final activeIndex = List.generate(
      instructions.length,
      (i) => i,
    ).firstWhere((i) => !_completedSteps.contains(i), orElse: () => -1);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppDimensions.space16),
      // BUT-951: instructions via ListView.builder, mirrors ingredients change.
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_allSwaps.any((s) => s.onPortion))
            Padding(
              padding: const EdgeInsets.only(bottom: AppDimensions.space12),
              child: PortionApartNote(_allSwaps),
            ),
          if (_stepSwaps.unplaced.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: AppDimensions.space12),
              child: SwapNotes(_stepSwaps.unplaced),
            ),
          _buildStepRows(context, rows, instructions, activeIndex),
          // The version of one's own holds nobody's portion swap, and it takes
          // this dish's place in the week.
          if (_adjust case final adjust?
              when _swaps.isNotEmpty && !_allSwaps.any((s) => s.onPortion))
            Align(
              child: ButleryTextButton(
                key: const ValueKey('adapt-adjust-steps'),
                onPressed: () => adjust.adjustSteps(context, viewModel),
                label: context.l10n.adaptAdjustSteps,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildStepRows(
    BuildContext context,
    List<IngredientDisplayRow> rows,
    List<String> instructions,
    int activeIndex,
  ) => ListView.builder(
    padding: EdgeInsets.zero,
    shrinkWrap: true,
    physics: const NeverScrollableScrollPhysics(),
    itemCount: rows.length,
    itemBuilder: (context, i) => switch (rows[i]) {
      IngredientHeadingRow(:final label) => RecipeSectionHeading(
        label: label,
      ),
      IngredientLineRow(:final ingredientIndex) => Padding(
        key: RecipeTimerRowKeys.of(context)?.keyFor(
          recipeStepTimerId(viewModel.recipe.id, ingredientIndex),
        ),
        padding: const EdgeInsets.only(bottom: AppDimensions.space8),
        child: _stepRow(
          context,
          instructions[ingredientIndex],
          ingredientIndex,
          isActive: ingredientIndex == activeIndex,
        ),
      ),
    },
  );

  Widget _stepRow(
    BuildContext context,
    String instruction,
    int index, {
    required bool isActive,
  }) {
    Widget row(TimerChipView? chip) => RecipeStepRow(
      text: instruction,
      isDone: _completedSteps.contains(index),
      isActive: isActive,
      onToggle: () => _toggleStepCompletion(index),
      timerChip: chip,
      note:
          index < _stepSwaps.bySteps.length &&
              _stepSwaps.bySteps[index].isNotEmpty
          ? SwapNotes(_stepSwaps.bySteps[index])
          : null,
      // BUT-604: a duration phrase starts the step's timer; a running one
      // opens the sheet.
      onTimerTap: (match) =>
          _onStepTimerTap(context, instruction, index, match),
    );
    final service = _timerService;
    if (service == null) return row(null);
    return RecipeStepTimerBuilder(
      service: service,
      timerId: recipeStepTimerId(viewModel.recipe.id, index),
      builder: (_, chip) => row(chip),
    );
  }

  void _onStepTimerTap(
    BuildContext context,
    String instruction,
    int index,
    DurationMatch match,
  ) {
    final service = _timerService;
    if (service == null) return;
    handleRecipeStepTimerTap(
      context,
      service: service,
      recipeId: viewModel.recipe.id,
      stepIndex: index,
      instruction: instruction,
      match: match,
      beforeStart: () => _offerExactAlarms(context),
    );
  }

  /// Only when notifications can be shown: without them an exact alarm
  /// alerts nobody.
  Future<void> _offerExactAlarms(BuildContext context) async {
    final permissions = ServiceLocator.tryGet<NotificationPermissionService>();
    if (permissions != null && !await permissions.notificationsAllowed()) {
      return;
    }
    if (!context.mounted) return;
    await ServiceLocator.tryGet<LocalTimerNotificationService>()
        ?.offerExactAlarmsOnce(context);
  }

  /// The tracked allergen this ingredient name matches, if the recipe is
  /// known to contain it. The match is on the name, so it is a hint, and the
  /// row says it in words rather than leaving a bare icon.
  String? _matchedAllergen(String ingredientName) {
    final tracked = userAllergenPrefs;
    if (tracked == null || tracked.isEmpty) return null;
    // The page says "Blir … om du väljer …" for these; a row must not say otherwise.
    final freeWithChoice = _choices?.allergensFreeWithChoice ?? const {};

    // Normalize both sides to ASCII for case-insensitive Swedish matching
    final nameNormalized = SwedishCharacterNormalizer.normalize(ingredientName);
    for (final key in tracked) {
      if (freeWithChoice.contains(key)) continue;
      if (AllergenVerdict.forAllergen(_cooked, key).effective !=
          TriState.contains) {
        continue;
      }
      final keyNormalized = SwedishCharacterNormalizer.normalize(key);
      if (nameNormalized.contains(keyNormalized)) return key;
    }
    return null;
  }

  /// Formats a quantity for display: common fractions as glyphs (0.75 →
  /// "¾", 1.5 → "1 ½"), anything else with sv-SE decimal comma.
  String _formatQuantity(double quantity) {
    return TextFormatting.toSwedishHalfFraction(quantity);
  }

  void _showSubstitutionSheet(BuildContext context, String ingredientName) {
    if (ingredientName.isEmpty) return;
    showButlerySheet<void>(
      context: context,
      maxHeightFraction: 0.6,
      builder: (_) => IngredientSubstitutionSheet(
        ingredientName: ingredientName,
        guestNeeds: viewModel.guestNeeds,
      ),
    );
  }

  void _toggleIngredient((int, int) tick) {
    setState(() {
      if (!_checkedIngredients.remove(tick)) _checkedIngredients.add(tick);
    });
  }

  void _toggleStepCompletion(int index) {
    setState(() {
      if (_completedSteps.contains(index)) {
        _completedSteps.remove(index);
      } else {
        _completedSteps.add(index);
      }
    });
  }

  Widget _amountRow(BuildContext context, Widget scaler) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: AppDimensions.space8,
    runSpacing: AppDimensions.space8,
    children: [
      Text(
        context.l10n.recipeAdjustAmount,
        style: AppTextStyles.bodyMedium.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
      scaler,
    ],
  );

  // A recipe without portions is not scaled from a made-up 1 (R-43); it is
  // made in halves or whole batches (R-87).
  Widget _batchRows(BuildContext context) {
    final recipe = viewModel.recipe;
    final makes = recipe.yieldText.orEmptyTrimmed();
    // A yield that starts with a number is already the stepper's value.
    final line = makes.isNotEmpty && scaledYield(makes, 1) == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _amountRow(
          context,
          BatchScaler(
            batch: widget.batch,
            yieldText: recipe.yieldText,
            originalIngredients: recipe.ingredients,
            structuredIngredients: recipe.structuredIngredients,
            onChanged: (batch, lines) =>
                widget.onBatchChanged?.call(batch, lines),
          ),
        ),
        if (line) ...[
          const SizedBox(height: AppDimensions.space8),
          Text(
            context.l10n.recipeYield(makes),
            style: AppTextStyles.bodyMedium.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildPortionScaler(BuildContext context) {
    return PortionScaler(
      originalPortions: viewModel.recipe.portions ?? 1,
      originalIngredients: viewModel.recipe.ingredients,
      // BUT-444: scale on persisted amounts; falls back per-entry to the
      // string path for legacy recipes (raw-only entries).
      structuredIngredients: viewModel.recipe.structuredIngredients,
      // BUT-1322: mount at the parent's portion state — the household-size
      // default on first open (RecipeDetailActions.initializeScaling), or the
      // user's manual choice after an override. Base stays recipe.portions.
      initialPortions: currentPortions,
      onPortionChanged: onPortionChanged,
      minPortions: 1,
      maxPortions: 20,
      boxed: true,
    );
  }
}
