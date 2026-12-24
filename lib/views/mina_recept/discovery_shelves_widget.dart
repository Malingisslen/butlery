/// Hem's discovery shelf: one shelf with tabs (Prova något du sparat, Glömda
/// favoriter), Malin's choice B 2026-12-06; she removed the season tab
/// 2026-12-24. A tab with nothing to show is left out, and the whole shelf is
/// left out when no tab has anything.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_shadows.dart';
import 'package:butlery/viewmodels/recipe/recipe_query_viewmodel.dart';
import 'package:butlery/widgets/common/layout/detail_pane.dart';
import 'package:butlery/widgets/common/navigation/underline_tabs.dart';
import 'package:butlery/widgets/recipe/recipe_shelf.dart';

enum _ShelfTab { dormant, forgotten }

class MinaReceptDiscoveryShelves extends StatefulWidget {
  const MinaReceptDiscoveryShelves({super.key, required this.queryVm});

  final RecipeQueryViewModel queryVm;

  static const tabsKey = ValueKey('mina-recept-discovery-tabs');

  @override
  State<MinaReceptDiscoveryShelves> createState() =>
      _MinaReceptDiscoveryShelvesState();
}

class _MinaReceptDiscoveryShelvesState
    extends State<MinaReceptDiscoveryShelves> {
  _ShelfTab _selected = _ShelfTab.dormant;

  void _navigateToRecipe(BuildContext context, Recipe recipe) {
    openDetail(
      context,
      Routes.recipeDetail,
      arguments: recipe,
      selectionKey: recipe.id,
    );
  }

  String _label(BuildContext context, _ShelfTab tab) {
    final l10n = context.l10n;
    return switch (tab) {
      _ShelfTab.dormant => l10n.dormantRecipesTitle,
      _ShelfTab.forgotten => l10n.seasonalForgottenFavorites,
    };
  }

  @override
  Widget build(BuildContext context) {
    final lists = <_ShelfTab, List<Recipe>>{
      _ShelfTab.dormant: widget.queryVm.getDormantRecipes(),
      _ShelfTab.forgotten: widget.queryVm.getForgottenFavorites(),
    }..removeWhere((_, recipes) => recipes.isEmpty);
    if (lists.isEmpty) return const SizedBox.shrink();
    final tabs = lists.keys.toList();
    final selected = tabs.contains(_selected) ? _selected : tabs.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: AppDimensions.responsiveContentPadding(context),
          child: UnderlineTabs<_ShelfTab>(
            key: MinaReceptDiscoveryShelves.tabsKey,
            textTabs: true,
            values: tabs,
            labelOf: (tab) => _label(context, tab),
            selected: selected,
            onChanged: (tab) => setState(() => _selected = tab),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: AppDimensions.space8),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: context.modeColors.surfaceCard,
              borderRadius: BorderRadius.circular(AppDimensions.radiusHemCard),
              boxShadow: AppShadows.card(context),
            ),
            child: RecipeShelf(
              recipes: lists[selected]!,
              onRecipeTap: (recipe) => _navigateToRecipe(context, recipe),
            ),
          ),
        ),
      ],
    );
  }
}
