import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/recipe_form/related_from_import.dart';
import 'package:butlery/viewmodels/recipe_form_viewmodel.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/press_fill.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/recipe/recipe_form/embedded_part_sheets.dart';

/// One band per side the import named that matches one of the user's own
/// recipes (BUT-2518/2519 del 5c). A tap picks the recipe, the link is
/// written when the dish is saved; no match gives no band.
class RelatedFromImportBanners extends StatefulWidget {
  const RelatedFromImportBanners({required this.viewModel, super.key});

  final RecipeFormViewModel viewModel;

  @override
  State<RelatedFromImportBanners> createState() =>
      _RelatedFromImportBannersState();
}

class _RelatedFromImportBannersState extends State<RelatedFromImportBanners> {
  late final List<({String name, Recipe recipe})> _offers;

  @override
  void initState() {
    super.initState();
    final vm = widget.viewModel;
    _offers = vm.relatedFromImport.offers(
      EmbeddedPartFlow.ownRecipes(),
      dishId: vm.originalRecipe?.id,
      alreadyLinked: vm.relatedRecipeIds,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_offers.isEmpty) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    final related = widget.viewModel.relatedFromImport;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final offer in _offers)
          Padding(
            padding: const EdgeInsets.only(bottom: AppDimensions.space8),
            child: _band(context, offer, cs, related),
          ),
      ],
    );
  }

  Widget _band(
    BuildContext context,
    ({String name, Recipe recipe}) offer,
    ColorScheme cs,
    RelatedFromImport related,
  ) {
    final l10n = context.l10n;
    final chosen = related.isChosen(offer.recipe.id);
    return Semantics(
      button: true,
      label: chosen ? l10n.relatedFromImportUndo : l10n.relatedFromImportAction,
      excludeSemantics: false,
      child: Material(
        color: cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(AppDimensions.radiusCard),
        child: PressFill(
          surface: PressSurface.raised,
          child: InkWell(
            key: ValueKey('related_from_import_${offer.recipe.id}'),
            borderRadius: BorderRadius.circular(AppDimensions.radiusCard),
            onTap: () => setState(() => related.toggle(offer.recipe.id)),
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: AppDimensions.minTouchTarget,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppDimensions.space12,
                  vertical: AppDimensions.space8,
                ),
                child: Row(
                  children: [
                    ExcludeSemantics(
                      child: ButleryIcon(
                        chosen ? ButleryIcons.check : ButleryIcons.link,
                        size: AppDimensions.iconSizeL,
                        color: cs.onSurface,
                      ),
                    ),
                    const SizedBox(width: AppDimensions.space12),
                    Expanded(
                      child: Text(
                        chosen
                            ? l10n.relatedFromImportChosen(offer.recipe.title)
                            : l10n.relatedFromImportBand(
                                offer.name,
                                offer.recipe.title,
                              ),
                        style: AppTextStyles.bodyMedium.copyWith(
                          color: cs.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
