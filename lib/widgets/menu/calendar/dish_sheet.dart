/// The sheet a tap on a planned dish opens: the dish's own actions, then a
/// few dishes to swap it for, so a swap needs no second dialog.
library;

import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/cooking/shown_swaps.dart';
import 'package:butlery/services/menu/dish_shortfall.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/menu/adapt_dish_viewmodel.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/indicators/plate_line.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/recipe_thumb.dart';
import 'package:butlery/widgets/common/section_heading.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_header.dart';
import 'package:butlery/widgets/menu/adapt/adapt_cards.dart';
import 'package:butlery/widgets/menu/adapt/dish_swap_rows.dart';
import 'package:butlery/widgets/menu/dish_shortfall_text.dart';

enum DishAction {
  recipe,
  whoEats,
  cook,
  swapBack,
  search,
  move,
  remove,
  useSwaps,
  removeSwaps,
  removeIdleSwaps,
  saveOwn,
  party,
}

/// What the sheet closes with: an action, or a suggested dish to swap in.
class DishSheetResult {
  const DishSheetResult.action(DishAction this.action)
    : swapTo = null,
      swaps = const {},
      back = const {},
      portionFor = null;
  const DishSheetResult.swap(Recipe this.swapTo)
    : action = null,
      swaps = const {},
      back = const {},
      portionFor = null;
  const DishSheetResult.useSwaps(this.swaps, this.back, {this.portionFor})
    : action = DishAction.useSwaps,
      swapTo = null;
  const DishSheetResult.save(this.swaps)
    : action = DishAction.saveOwn,
      swapTo = null,
      back = const {},
      portionFor = null;

  final DishAction? action;
  final Recipe? swapTo;

  /// The rows to swap and to take back, for [DishAction.useSwaps].
  final Map<int, String> swaps;
  final Set<int> back;

  /// The needs each row is swapped for, when the swap is on one portion.
  final Map<int, Set<String>>? portionFor;
}

/// The dishes under "Byt mot", and why there are no more when they are few.
class SwapOffer {
  const SwapOffer(this.dishes, {this.shortfall});

  final List<Recipe> dishes;
  final DishShortfall? shortfall;
}

class DishSheet extends StatefulWidget {
  const DishSheet({
    super.key,
    required this.title,
    required this.subtitle,
    this.showRecipe = true,
    required this.showWhoEats,
    this.cookValue,
    required this.loadSuggestions,
    this.allergenLine,
    this.swapBackTitle,
    this.whoCanOpen,
    this.adapt,
    this.swaps = const [],
    this.idleSwaps = const [],
    this.offerSaveOwn = false,
    this.unnamedSwaps = const [],
    this.unnamedApart = false,
    this.canChange = true,
    this.partyLabel,
    this.partySubtitle,
    this.offerSwaps = true,
  });

  /// "Gör till bjudning" or "Bjudning" (BUT-2546); null hides the row.
  final String? partyLabel;
  final String? partySubtitle;

  /// False for a party's starter and side, which nothing is suggested for.
  final bool offerSwaps;

  /// The swapped rows as cooked, where the recipe is not loaded to say what
  /// they replaced.
  final List<String> unnamedSwaps;

  /// One of [unnamedSwaps] is on one person's portion.
  final bool unnamedApart;

  /// False where the swaps are only shown.
  final bool canChange;

  /// "Anpassa" for this dish; null where nothing new may be swapped. The sheet
  /// disposes it.
  final AdaptDishViewModel? adapt;

  /// The swaps the dish is cooked with now.
  final List<ShownSwap> swaps;

  /// Swaps stored on the dish that are not made at its meal.
  final List<ShownSwap> idleSwaps;

  /// "Spara som eget recept" under the swaps.
  final bool offerSaveOwn;

  /// Says that not everyone in the household can open the recipe; null says
  /// nothing.
  final String? whoCanOpen;

  /// The allergen verdict for the dish, drawn under the heading; null says
  /// nothing.
  final Widget? allergenLine;

  /// The dish "Byt rätt" replaced; null hides "Byt tillbaka".
  final String? swapBackTitle;

  final String title;
  final String subtitle;
  final bool showRecipe;
  final bool showWhoEats;

  /// Who cooks, as the row's value ("Du", a name, "Ingen än"). Null hides the
  /// row: only an adult on a household week may set a cook.
  final String? cookValue;
  final Future<SwapOffer> Function() loadSuggestions;

  @override
  State<DishSheet> createState() => _DishSheetState();
}

class _DishSheetState extends State<DishSheet> {
  SwapOffer? _offer;
  bool _unreadable = false;

  @override
  void initState() {
    super.initState();
    if (!widget.offerSwaps) return;
    widget
        .loadSuggestions()
        .then((offer) {
          if (mounted) setState(() => _offer = offer);
        })
        .catchError((Object _) {
          // No pool means no suggestions; the search row still works.
          if (mounted) setState(() => _unreadable = true);
        });
  }

  @override
  void dispose() {
    widget.adapt?.dispose();
    super.dispose();
  }

  void _close(DishSheetResult result) => Navigator.of(context).pop(result);

  void _use(
    Map<int, String> swaps,
    Set<int> back, {
    Map<int, Set<String>>? portionFor,
  }) => _close(
    DishSheetResult.useSwaps(swaps, back, portionFor: portionFor),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final offer = _offer;
    final note = _unreadable
        ? l10n.weeklyMealSheetSuggestionsUnreadable
        : switch (offer?.shortfall) {
            final shortfall? => dishShortfallText(l10n, shortfall),
            null => null,
          };
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ButlerySheetHeader(title: widget.title, subtitle: widget.subtitle),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppDimensions.layoutMargin,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (widget.whoCanOpen case final line?)
                    Padding(
                      key: const ValueKey('dish-sheet-who-can-open'),
                      padding: const EdgeInsets.only(top: AppDimensions.space4),
                      child: Text(
                        line,
                        style: AppTextStyles.captionBase.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                  if (widget.allergenLine case final line?)
                    Padding(
                      key: const ValueKey('dish-sheet-allergen'),
                      padding: const EdgeInsets.only(top: AppDimensions.space4),
                      child: line,
                    ),
                ],
              ),
            ),
            const SizedBox(height: AppDimensions.space8),
            if (widget.adapt case final adapt?)
              if (widget.swaps.isEmpty) ...[
                AdaptCards(vm: adapt, onUse: _use),
                const SizedBox(height: AppDimensions.space12),
              ],
            ButlerySheetCard(
              rows: [
                if (widget.swaps.isNotEmpty ||
                    widget.unnamedSwaps.isNotEmpty) ...[
                  if (widget.swaps.isNotEmpty)
                    DishSwapSummaryRow(
                      swaps: widget.swaps,
                      vm: widget.canChange ? widget.adapt : null,
                      onUse: _use,
                    ),
                  for (final row in widget.unnamedSwaps)
                    ButleryItemRow(
                      leadingIcon: ButleryIcons.swapHorizontal,
                      title: l10n.adaptChangedTo(row),
                    ),
                  if (widget.unnamedApart)
                    ButleryItemRow(
                      title: l10n.portionApartLine('other', ''),
                    ),
                  if (widget.canChange)
                    _row(
                      ButleryIcons.undo,
                      l10n.adaptRemove,
                      DishAction.removeSwaps,
                    ),
                  if (widget.offerSaveOwn)
                    _row(
                      ButleryIcons.copy,
                      l10n.adaptSaveOwn,
                      DishAction.saveOwn,
                    ),
                ],
                ...idleSwapRows(
                  context,
                  widget.idleSwaps,
                  onRemove: widget.canChange
                      ? () => _close(
                          const DishSheetResult.action(
                            DishAction.removeIdleSwaps,
                          ),
                        )
                      : null,
                ),
                if (widget.showRecipe)
                  _row(
                    ButleryIcons.utensils,
                    l10n.weeklyMealActionsOpenRecipe,
                    DishAction.recipe,
                  ),
                if (widget.showWhoEats)
                  _row(
                    ButleryIcons.users,
                    l10n.weeklyMealActionsWhoEats,
                    DishAction.whoEats,
                  ),
                if (widget.partyLabel case final label?)
                  ButleryItemRow(
                    key: const ValueKey('dish-sheet-party'),
                    leadingIcon: ButleryIcons.usersPlus,
                    title: label,
                    subtitle: widget.partySubtitle,
                    onTap: () => _close(
                      const DishSheetResult.action(DishAction.party),
                    ),
                  ),
                if (widget.cookValue case final value?)
                  _row(
                    ButleryIcons.user,
                    l10n.weeklyMealActionCook,
                    DishAction.cook,
                    value: value,
                  ),
                if (widget.swapBackTitle case final title?)
                  _row(
                    ButleryIcons.swapHorizontal,
                    l10n.weeklyMealActionsSwapBack(title),
                    DishAction.swapBack,
                  ),
                _row(
                  ButleryIcons.arrowRight,
                  l10n.weeklyMealActionsMove,
                  DishAction.move,
                ),
                _row(
                  ButleryIcons.trash2,
                  l10n.weeklyMealActionsRemove,
                  DishAction.remove,
                ),
              ],
            ),
            if (widget.offerSwaps) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppDimensions.space16,
                  AppDimensions.space16,
                  AppDimensions.space16,
                  AppDimensions.space4,
                ),
                child: SectionHeading(l10n.weeklyMealSheetSwapHeading),
              ),
              if (offer == null && !_unreadable)
                const SizedBox(height: 48, child: Center(child: PlateLine()))
              else
                ButlerySheetCard(
                  rows: [
                    for (final recipe in offer?.dishes ?? const <Recipe>[])
                      ButleryItemRow(
                        key: ValueKey('dish-sheet-swap-${recipe.id}'),
                        leading: RecipeThumb(imageUrl: recipe.primaryImageUrl),
                        title: recipe.title,
                        subtitle: recipe.timeMinutes == null
                            ? null
                            : l10n.weeklyMealSheetMinutes(recipe.timeMinutes!),
                        onTap: () => _close(DishSheetResult.swap(recipe)),
                      ),
                  ],
                ),
              if (note != null)
                Padding(
                  key: const ValueKey('dish-sheet-why-few'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppDimensions.space16,
                    vertical: AppDimensions.space8,
                  ),
                  child: Text(
                    note,
                    style: AppTextStyles.captionBase.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
            ButlerySheetCard(
              rows: [
                _row(
                  ButleryIcons.search,
                  l10n.weeklyMealSheetSearchAll,
                  DishAction.search,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(
    IconData icon,
    String label,
    DishAction action, {
    String? value,
  }) {
    final cs = Theme.of(context).colorScheme;
    return ButleryItemRow(
      key: ValueKey('dish-sheet-${action.name}'),
      leadingIcon: icon,
      danger: action == DishAction.remove,
      title: label,
      trailing: value == null
          ? null
          : Text(
              value,
              style: AppTextStyles.bodySmall.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
      onTap: () => _close(DishSheetResult.action(action)),
    );
  }
}
