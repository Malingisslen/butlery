/// "Visa recept" in [PantryView]: the box of what expires soon, or a single row
/// when nothing does, and the recipes it opens under itself (V-139, V-165).
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/views/pantry/expiring_soon_box.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/pantry/pantry_recipes_card.dart';

class PantryRecipesSection extends StatefulWidget {
  const PantryRecipesSection({
    required this.items,
    required this.expiring,
    super.key,
  });

  final List<PantryItem> items;
  final List<PantryItem> expiring;

  @override
  State<PantryRecipesSection> createState() => _PantryRecipesSectionState();
}

class _PantryRecipesSectionState extends State<PantryRecipesSection>
    with AutomaticKeepAliveClientMixin {
  /// The matches while the card is open, else null. Matched again when the
  /// pantry changes, not on every rebuild.
  List<PantryRecipeMatch>? _matches;

  // The list would otherwise forget an open card scrolled out of view.
  @override
  bool get wantKeepAlive => _matches != null;

  List<PantryRecipeMatch> _match() => matchRecipesToPantry(
    ServiceLocator.get<UnifiedRecipeService>().libraryRecipes,
    widget.items,
    expiring: widget.expiring,
  );

  void _toggle() {
    setState(() => _matches = _matches == null ? _match() : null);
    updateKeepAlive();
  }

  @override
  void didUpdateWidget(PantryRecipesSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_matches == null) return;
    if (!identical(oldWidget.items, widget.items) ||
        oldWidget.expiring.length != widget.expiring.length) {
      _matches = _match();
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final margin = EdgeInsets.symmetric(
      horizontal: AppDimensions.layoutMarginOf(context),
    );
    final matches = _matches;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.expiring.isEmpty)
          Padding(
            padding: margin,
            child: ButleryListRow(
              key: const ValueKey('pantry-show-recipes'),
              label: context.l10n.pantryShowRecipes,
              onTap: _toggle,
            ),
          )
        else
          ExpiringSoonBox(
            key: const ValueKey('pantry-section-expiring'),
            items: widget.expiring,
            onShowRecipes: _toggle,
          ),
        if (matches != null)
          Padding(
            key: const ValueKey('pantry-recipes'),
            padding: margin.copyWith(
              top: widget.expiring.isEmpty ? AppDimensions.space8 : 0,
              bottom: AppDimensions.space16,
            ),
            child: PantryRecipesCard(
              matches: matches,
              expiringCount: cookableCount(widget.expiring),
            ),
          ),
      ],
    );
  }
}
