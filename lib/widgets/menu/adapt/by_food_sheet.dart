/// "Byt grädde mot": the table's suggestions, and any food of the app's
/// ingredient list by search.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/services/cooking/dish_adaptations.dart';
import 'package:butlery/services/shopping/recipe_pantry_check.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/utils/allergen_label.dart';
import 'package:butlery/viewmodels/menu/adapt_dish_viewmodel.dart';
import 'package:butlery/widgets/common/butlery_search_box.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/section_heading.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_frame.dart';
import 'package:butlery/widgets/menu/adapt/adapt_labels.dart';

/// Picks the food that stands on [row] of [vm]'s dish.
Future<void> showByFoodSheet(
  BuildContext context, {
  required AdaptDishViewModel vm,
  required SwappableRow row,
}) => showButlerySheet<void>(
  context: context,
  builder: (_) => ByFoodSheet(vm: vm, row: row),
);

class ByFoodSheet extends StatefulWidget {
  const ByFoodSheet({required this.vm, required this.row, super.key});

  final AdaptDishViewModel vm;
  final SwappableRow row;

  @override
  State<ByFoodSheet> createState() => _ByFoodSheetState();
}

class _ByFoodSheetState extends State<ByFoodSheet> {
  String _query = '';
  List<IngredientData>? _hits;
  List<PantryItem> _pantry = const [];
  int _asked = 0;

  @override
  void initState() {
    super.initState();
    widget.vm.pantry().then((items) {
      if (mounted) setState(() => _pantry = items);
    });
  }

  Future<void> _search(String query) async {
    final asked = ++_asked;
    setState(() {
      _query = query.trim();
      _hits = null;
    });
    List<IngredientData> hits;
    try {
      hits = await widget.vm.search(query);
    } catch (_) {
      hits = const [];
    }
    if (mounted && asked == _asked) setState(() => _hits = hits);
  }

  void _close() => Navigator.of(context).pop();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final row = widget.row;
    final typing = _query.isNotEmpty;
    final current = widget.vm.ownOn(row.index)?.name.toLowerCase();
    final picks = typing
        ? [for (final food in _hits ?? const <IngredientData>[]) _hit(food)]
        : [for (final option in row.options) _suggestion(option, current)];
    return ButlerySheetFrame(
      title: l10n.adaptByFoodTitle(row.food),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ButlerySearchBox(
            hintText: l10n.adaptSearchHint,
            onChanged: _search,
          ),
          const SizedBox(height: AppDimensions.space16),
          if (picks.isNotEmpty) ...[
            SectionHeading(
              typing ? l10n.adaptHits : l10n.adaptSuggestions,
            ),
            ButlerySheetCard(
              margin: false,
              rows: [
                for (final pick in picks)
                  ButleryItemRow(
                    key: ValueKey('by-food-${pick.name}'),
                    title: capitalised(pick.name),
                    subtitle: pick.subtitle,
                    selected: pick.chosen,
                    showCheck: true,
                    onTap: switch (pick.choose) {
                      final choose? => () {
                        choose();
                        _close();
                      },
                      null => null,
                    },
                  ),
              ],
            ),
          ] else if (typing && _hits != null)
            Text(l10n.adaptNoHits, style: AppTextStyles.bodyMedium),
          if (!typing && current != null)
            ButlerySheetCard(
              margin: false,
              rows: [
                ButleryItemRow(
                  key: const ValueKey('by-food-as-recipe'),
                  title: l10n.adaptAsRecipe,
                  onTap: () {
                    widget.vm.useRecipeFood(row.index);
                    _close();
                  },
                ),
              ],
            ),
        ],
      ),
    );
  }

  _Pick _suggestion(SwapOption option, String? current) => (
    name: option.name,
    subtitle: option.atHome ? context.l10n.adaptAtHome : option.note,
    chosen: option.name.toLowerCase() == current,
    choose: () => widget.vm.chooseOption(widget.row, option),
  );

  _Pick _hit(IngredientData food) {
    final l10n = context.l10n;
    final allergens = [
      for (final key in DishAdaptations.allergensIn(food))
        lowered(allergenLabel(l10n, key)),
    ];
    final name = lowered(food.swedish);
    final possible = widget.vm.canChoose(widget.row, name);
    final facts = [
      if (!possible) l10n.adaptRowTooLong,
      if (allergens.isNotEmpty) l10n.adaptContains(allergens.join(', ')),
      if (_atHome(food.swedish)) l10n.adaptAtHome,
    ];
    return (
      name: food.swedish,
      subtitle: facts.isEmpty ? null : facts.join(' · '),
      chosen:
          food.swedish.toLowerCase() ==
          widget.vm.ownOn(widget.row.index)?.name.toLowerCase(),
      choose: possible ? () => widget.vm.chooseFood(widget.row, name) : null,
    );
  }

  bool _atHome(String food) => RecipePantryCheck.allAtHome(
    widget.vm.recipe.copyWith(
      ingredients: [food],
      structuredIngredients: null,
      ingredientsNormalized: null,
    ),
    _pantry,
  );
}

/// One food to pick; [choose] is null for one the row cannot take.
typedef _Pick = ({
  String name,
  String? subtitle,
  bool chosen,
  VoidCallback? choose,
});
