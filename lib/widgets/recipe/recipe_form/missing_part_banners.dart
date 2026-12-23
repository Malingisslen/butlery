import 'package:flutter/material.dart';

import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/router/photo_part_route.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/recipe/embedded_part_baker.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/recipe_form/missing_part_matcher.dart';
import 'package:butlery/viewmodels/recipe_form/missing_part_resolution.dart';
import 'package:butlery/viewmodels/recipe_form_viewmodel.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/import/photo_part_handback.dart';
import 'package:butlery/widgets/recipe/recipe_form/embedded_part_sheets.dart';

/// One band per part the dish still misses, on top of both recipe editors
/// (BUT-2518/2519 del 5). Saying nothing leaves the part missing, so the
/// dish keeps reading "ej kontrollerat".
class MissingPartBanners extends StatefulWidget {
  const MissingPartBanners({required this.viewModel, super.key});

  final RecipeFormViewModel viewModel;

  @override
  State<MissingPartBanners> createState() => _MissingPartBannersState();
}

class _MissingPartBannersState extends State<MissingPartBanners> {
  late final UnifiedRecipeService _service;

  @override
  void initState() {
    super.initState();
    _service = ServiceLocator.get<UnifiedRecipeService>();
  }

  RecipeFormViewModel get viewModel => widget.viewModel;

  @override
  Widget build(BuildContext context) {
    final waiting = viewModel.parts.missing.waiting;
    if (waiting.isEmpty) return const SizedBox.shrink();
    final own = EmbeddedPartFlow.ownRecipes(_service);
    // "Finns inte bland dina recept" is only said when the list came from the
    // server; a list from the device cache may be missing recipes.
    final listLoaded = _service.isInitialized && !_service.isFromCache;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final part in waiting)
          Padding(
            padding: const EdgeInsets.only(bottom: AppDimensions.space8),
            child: _Band(
              key: ValueKey('missing_part_band_${part.heading}'),
              part: part,
              matches: MissingPartMatcher.candidates(
                part,
                own,
                dishId: viewModel.originalRecipe?.id,
              ),
              eligible: _eligible,
              listLoaded: listLoaded,
              viewModel: viewModel,
            ),
          ),
        const SizedBox(height: AppDimensions.space8),
      ],
    );
  }

  List<Recipe> _eligible(List<Recipe> recipes) => [
    for (final r in recipes)
      if (EmbeddedPartBaker.eligibility(
            r,
            editingRecipeId: viewModel.originalRecipe?.id,
            bakedSourceIds: viewModel.parts.bakedSourceIds,
          ) ==
          PartEligibility.ok)
        r,
  ];
}

class _Band extends StatelessWidget {
  const _Band({
    required this.part,
    required this.matches,
    required this.eligible,
    required this.listLoaded,
    required this.viewModel,
    super.key,
  });

  final EmbeddedPart part;
  final List<Recipe> matches;
  final List<Recipe> Function(List<Recipe>) eligible;
  final bool listLoaded;
  final RecipeFormViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final name = part.heading.trim();
    final candidates = eligible(matches);
    final (text, action, label) = switch (candidates.length) {
      1 => (
        l10n.missingPartBandFound(candidates.single.title.trim()),
        () => _bake(context, candidates.single),
        l10n.recipePartBakeIn,
      ),
      0 => (
        listLoaded && matches.isEmpty
            ? l10n.missingPartBandNotFound(name)
            : l10n.missingPartBandNone(name),
        () => _choices(context),
        l10n.missingPartPutIn,
      ),
      _ => (
        l10n.missingPartBandSeveral(name),
        () => _pick(context),
        l10n.missingPartChoose,
      ),
    };
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppDimensions.space12,
          vertical: AppDimensions.space8,
        ),
        decoration: BoxDecoration(
          color: cs.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(AppDimensions.radiusCard),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              text,
              style: AppTextStyles.bodyMedium.copyWith(color: cs.onSurface),
            ),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: AppDimensions.minTouchTarget,
                ),
                child: ButleryTextButton(
                  key: ValueKey('missing_part_action_$name'),
                  label: label,
                  onPressed: action,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pick(BuildContext context) async {
    final picked = await showButlerySheet<Recipe>(
      context: context,
      maxHeightFraction: 0.9,
      builder: (_) => PickPartSheet(
        recipes: EmbeddedPartFlow.ownRecipes(),
        editingRecipeId: viewModel.originalRecipe?.id,
        bakedSourceIds: viewModel.parts.bakedSourceIds,
        startQuery: part.heading.trim(),
      ),
    );
    if (picked == null || !context.mounted) return;
    await _bake(context, picked);
  }

  Future<void> _bake(BuildContext context, Recipe original) async {
    final dish = EmbeddedPartFlow.dishHeading(context, viewModel);
    final missing = viewModel.parts.missing;
    final referring = missing.referringLine(viewModel.parts, part);
    final left = MissingParts.leftOut(original, [
      ?referring,
      ...viewModel.instructions,
    ]);
    final choice = await showButlerySheet<BakeChoice>(
      context: context,
      maxHeightFraction: 0.92,
      builder: (_) => BakeInSheet(
        original: original,
        startExcluded: left.excluded,
        struckPhrase: left.phrase,
        replacesLine: missing.replacedLine(viewModel.parts, part),
      ),
    );
    if (choice == null || !context.mounted) return;
    final failure = viewModel.editParts(
      (parts) => missing.bakeIn(
        parts,
        part,
        original,
        scale: choice.scale,
        excluded: choice.excluded,
        dishHeading: dish,
      ),
    );
    EmbeddedPartFlow.report(context, failure);
  }

  Future<void> _choices(BuildContext context) async {
    final choice = await showButlerySheet<_Choice>(
      context: context,
      builder: (_) => _ChoicesSheet(
        name: part.heading.trim(),
        dish: EmbeddedPartFlow.dishHeading(context, viewModel),
      ),
    );
    if (choice == null || !context.mounted) return;
    final missing = viewModel.parts.missing;
    switch (choice) {
      case _Choice.photo:
        await _photo(context);
      case _Choice.writeIn:
        _writeIn(context);
      case _Choice.buyReady:
        final removed = viewModel.editParts((parts) {
          missing.buyReady(parts, part);
          return null;
        });
        if (removed != null) return;
        SnackBarUtils.showUndo(
          context,
          context.l10n.missingPartBoughtSnack(part.heading.trim()),
          onUndo: () => viewModel.editParts((_) {
            missing.restore(part);
            return null;
          }),
        );
      case _Choice.later:
        break;
    }
  }

  void _writeIn(BuildContext context) {
    final dish = EmbeddedPartFlow.dishHeading(context, viewModel);
    final failure = viewModel.editParts(
      (_) => viewModel.parts.missing.writeIn(part, dishHeading: dish),
    );
    EmbeddedPartFlow.report(context, failure);
  }

  /// "Fota sidan". Leaving the photo screen without an answer leaves the
  /// part missing.
  Future<void> _photo(BuildContext context) async {
    final dish = EmbeddedPartFlow.dishHeading(context, viewModel);
    final outcome = await PhotoPartHandback.open(
      context,
      PhotoPartRouteArgs(name: part.heading.trim(), dish: dish),
    );
    if (outcome == null || !context.mounted) return;
    switch (outcome) {
      case PhotoPartRead(:final recipe):
        final failure = viewModel.editParts(
          (parts) => parts.missing.photographed(
            parts,
            part,
            recipe,
            dishHeading: dish,
          ),
        );
        EmbeddedPartFlow.report(context, failure);
      case PhotoPartWriteIn():
        _writeIn(context);
    }
  }
}

enum _Choice { photo, writeIn, buyReady, later }

class _ChoicesSheet extends StatelessWidget {
  const _ChoicesSheet({required this.name, required this.dish});

  final String name;
  final String dish;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppDimensions.space16),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.missingPartSheetTitle(name),
              style: AppTextStyles.sectionHeader.copyWith(color: cs.onSurface),
            ),
            const SizedBox(height: AppDimensions.space4),
            Text(
              l10n.missingPartSheetBody(dish, name),
              style: AppTextStyles.bodySmall.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppDimensions.space8),
            ButlerySheetCard(
              margin: false,
              rows: [
                ButleryItemRow(
                  key: const ValueKey('missing_part_photo'),
                  padded: false,
                  title: l10n.missingPartPhoto,
                  subtitle: l10n.missingPartPhotoHint,
                  leadingIcon: ButleryIcons.camera,
                  showChevron: true,
                  onTap: () => Navigator.pop(context, _Choice.photo),
                ),
                ButleryItemRow(
                  key: const ValueKey('missing_part_write_in'),
                  padded: false,
                  title: l10n.missingPartWriteIn,
                  leadingIcon: ButleryIcons.pencil,
                  showChevron: true,
                  onTap: () => Navigator.pop(context, _Choice.writeIn),
                ),
                ButleryItemRow(
                  key: const ValueKey('missing_part_buy_ready'),
                  padded: false,
                  title: l10n.missingPartBuyReady,
                  subtitle: l10n.missingPartBuyReadyHint,
                  leadingIcon: ButleryIcons.shoppingCart,
                  showChevron: true,
                  onTap: () => Navigator.pop(context, _Choice.buyReady),
                ),
              ],
            ),
            Center(
              child: ButleryTextButton(
                key: const ValueKey('missing_part_later'),
                label: l10n.missingPartLater,
                onPressed: () => Navigator.pop(context, _Choice.later),
              ),
            ),
            const SizedBox(height: AppDimensions.space8),
          ],
        ),
      ),
    );
  }
}
