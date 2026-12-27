import 'package:flutter/material.dart';

import 'package:butlery/widgets/common/layout/butlery_divider.dart';
import 'package:butlery/widgets/common/search_note_row.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/widgets/common/search_unclear_text.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/recipe/embedded_part_baker.dart';
import 'package:butlery/services/search/recipe_search_matcher.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/recipe_form/embedded_part_form_state.dart';
import 'package:butlery/viewmodels/recipe_form_viewmodel.dart';
import 'package:butlery/widgets/common/butlery_search_box.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/chips/butlery_action_chip.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/input/butlery_checkbox.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/recipe/recipe_form/embedded_part_heading_menu.dart';

/// "½ sats", "1 sats" or "2 satser".
String partScaleLabel(BuildContext context, double scale) => switch (scale) {
  0.5 => context.l10n.recipePartScaleHalf,
  2 => context.l10n.recipePartScaleTwo,
  _ => context.l10n.recipePartScaleOne,
};

/// Baking one of the user's own recipes into the dish being edited
/// (BUT-2518/2519 del 4): pick, choose the amount and rows, bake in.
class EmbeddedPartFlow {
  EmbeddedPartFlow._();

  /// The user's own recipes, from the list the app loaded at start: no read.
  static List<Recipe> ownRecipes([UnifiedRecipeService? from]) {
    final service = from ?? ServiceLocator.get<UnifiedRecipeService>();
    final uid = service.currentUserId;
    if (uid == null) return const [];
    return [
      for (final r in service.personalRecipes)
        if (r.createdBy == uid) r,
    ]..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
  }

  static Future<void> addPart(
    BuildContext context,
    RecipeFormViewModel viewModel, {
    bool showRelatedHint = false,
  }) async {
    final picked = await showButlerySheet<Recipe>(
      context: context,
      maxHeightFraction: 0.9,
      builder: (_) => PickPartSheet(
        recipes: ownRecipes(),
        editingRecipeId: viewModel.originalRecipe?.id,
        bakedSourceIds: viewModel.parts.bakedSourceIds,
        showRelatedHint: showRelatedHint,
      ),
    );
    if (picked == null || !context.mounted) return;
    final choice = await showButlerySheet<BakeChoice>(
      context: context,
      maxHeightFraction: 0.92,
      builder: (_) => BakeInSheet(original: picked),
    );
    if (choice == null || !context.mounted) return;
    final failure = viewModel.editParts(
      (parts) => parts.bakeIn(
        picked,
        scale: choice.scale,
        excluded: choice.excluded,
        dishHeading: dishHeading(context, viewModel),
      ),
    );
    report(context, failure);
  }

  /// "från ditt recept · 1 sats" under a part's ingredient heading.
  static String? subtitle(
    BuildContext context,
    RecipeFormViewModel viewModel,
    String headingId,
  ) {
    final part = viewModel.parts.partAt(headingId);
    if (part == null) return null;
    return context.l10n.recipePartFromOwn(partScaleLabel(context, part.scale));
  }

  /// The part's menu in place of the heading's delete button.
  static Widget? menu(RecipeFormViewModel viewModel, String headingId) =>
      viewModel.parts.partAt(headingId) == null
      ? null
      : EmbeddedPartHeadingMenu(
          key: ValueKey('part_menu_$headingId'),
          headingId: headingId,
          viewModel: viewModel,
        );

  /// "Lägg till del från recept", under the ingredients.
  static Widget addButton(
    BuildContext context,
    RecipeFormViewModel viewModel, {
    bool showRelatedHint = false,
  }) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: ButleryTextButton(
      key: const ValueKey('add_part_from_recipe'),
      icon: ButleryIcons.plus,
      label: context.l10n.recipeAddPartFromRecipe,
      onPressed: () =>
          addPart(context, viewModel, showRelatedHint: showRelatedHint),
    ),
  );

  /// The heading the dish's own rows get when a part goes in above them.
  static String dishHeading(BuildContext context, RecipeFormViewModel vm) =>
      vm.title.trim().isEmpty
      ? context.l10n.recipePartDishHeadingFallback
      : vm.title.trim();

  static void report(BuildContext context, PartEditFailure? failure) {
    final message = switch (failure) {
      PartEditFailure.headingCap => context.l10n.recipePartHeadingCap,
      PartEditFailure.lineCap => context.l10n.recipePartLineCap,
      PartEditFailure.sourceHasMissingPart =>
        context.l10n.recipePartSourceMissing,
      PartEditFailure.sourceHasUnreadLine =>
        context.l10n.recipePartPhotoUnreadLine,
      _ => null,
    };
    if (message != null) SnackBarUtils.showInfo(context, message);
  }
}

/// The list of the user's own recipes to bake in, with a search box.
class PickPartSheet extends StatefulWidget {
  const PickPartSheet({
    required this.recipes,
    required this.bakedSourceIds,
    this.editingRecipeId,
    this.showRelatedHint = false,
    this.startQuery = '',
    super.key,
  });

  final String startQuery;
  final List<Recipe> recipes;
  final String? editingRecipeId;
  final Set<String> bakedSourceIds;
  final bool showRelatedHint;

  @override
  State<PickPartSheet> createState() => _PickPartSheetState();
}

class _PickPartSheetState extends State<PickPartSheet> {
  late final _search = TextEditingController(text: widget.startQuery);
  late final List<(Recipe, PartEligibility)> _candidates =
      [
            for (final r in widget.recipes)
              (
                r,
                EmbeddedPartBaker.eligibility(
                  r,
                  editingRecipeId: widget.editingRecipeId,
                  bakedSourceIds: widget.bakedSourceIds,
                ),
              ),
          ]
          .where(
            (c) =>
                c.$2 != PartEligibility.self && c.$2 != PartEligibility.empty,
          )
          .toList();
  late String _query = widget.startQuery;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final found = RecipeSearchMatcher.filter([
      for (final c in _candidates) c.$1,
    ], _query).toSet();
    final shown = [
      for (final c in _candidates)
        if (found.contains(c.$1)) c,
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppDimensions.space16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            context.l10n.recipeAddPartFromRecipe,
            style: AppTextStyles.sectionHeader.copyWith(
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: AppDimensions.space8),
          if (_candidates.isEmpty)
            const ButlerySearchBox.nothingToSearch()
          else
            ButlerySearchBox(
              controller: _search,
              hintText: context.l10n.commonSearch,
              onChanged: (q) => setState(() => _query = q),
            ),
          const SizedBox(height: AppDimensions.space4),
          SearchNoteRow(_query),
          Flexible(
            child: shown.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppDimensions.space24,
                    ),
                    child: Text(
                      _candidates.isEmpty
                          ? context.l10n.recipePartPickNoRecipes
                          : searchUnclearText(context, _query) ??
                                context.l10n.recipePartPickNoMatch,
                      textAlign: TextAlign.center,
                      style: AppTextStyles.bodyMedium.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  )
                : ButlerySheetListCard(
                    margin: false,
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: shown.length,
                      separatorBuilder: (_, _) =>
                          const ButleryDivider(spacing: 1),
                      itemBuilder: (context, i) => _row(context, shown[i]),
                    ),
                  ),
          ),
          if (widget.showRelatedHint)
            Padding(
              padding: const EdgeInsets.only(
                top: AppDimensions.space8,
                bottom: AppDimensions.space16,
              ),
              child: Text(
                context.l10n.recipePartPickRelatedHint,
                style: AppTextStyles.bodySmall.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            )
          else
            const SizedBox(height: AppDimensions.space16),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, (Recipe, PartEligibility) candidate) {
    final (recipe, eligibility) = candidate;
    final ok = eligibility == PartEligibility.ok;
    final subtitle = switch (eligibility) {
      PartEligibility.alreadyBaked => context.l10n.recipePartAlreadyBaked,
      PartEligibility.hasMissingPart => context.l10n.recipePartSourceMissing,
      _ =>
        recipe.portions == null || recipe.portions! <= 0
            ? recipe.mealType
            : context.l10n.recipePartPortions(
                recipe.mealType,
                recipe.portions!,
              ),
    };
    return ButleryItemRow(
      key: ValueKey('part_pick_${recipe.id}'),
      padded: false,
      titleMaxLines: 1,
      enabled: ok,
      showChevron: ok,
      title: recipe.title,
      subtitle: subtitle,
      onTap: ok ? () => Navigator.pop(context, recipe) : null,
    );
  }
}

/// What the user chose in [BakeInSheet].
typedef BakeChoice = ({double scale, Set<int> excluded});

/// The amount and the rows that come along, for one original.
class BakeInSheet extends StatefulWidget {
  const BakeInSheet({
    required this.original,
    this.startExcluded = const {},
    this.struckPhrase,
    this.replacesLine,
    super.key,
  });

  final Recipe original;

  /// Rows that start left out, because the recipe that named this one says so.
  final Set<int> startExcluded;
  final String? struckPhrase;
  final String? replacesLine;

  @override
  State<BakeInSheet> createState() => _BakeInSheetState();
}

class _BakeInSheetState extends State<BakeInSheet> {
  double _scale = 1;
  late final Set<int> _excluded = Set.of(widget.startExcluded);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final muted = AppTextStyles.bodySmall.copyWith(color: cs.onSurfaceVariant);
    final original = widget.original;
    final lines = EmbeddedPartBaker.sourceIngredients(original);
    final shown = EmbeddedPartBaker.scaleLines(lines, from: 1, to: _scale);
    final portions = original.portions;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppDimensions.space16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            context.l10n.recipePartBakeTitle(original.title.trim()),
            style: AppTextStyles.sectionHeader.copyWith(
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: AppDimensions.space4),
          Text(
            context.l10n.recipePartBakeExplain(original.title.trim()),
            style: muted,
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                const SizedBox(height: AppDimensions.space16),
                Text(
                  context.l10n.recipePartAmount,
                  style: AppTextStyles.labelLarge,
                ),
                const SizedBox(height: AppDimensions.space8),
                Wrap(
                  spacing: AppDimensions.space8,
                  runSpacing: AppDimensions.space8,
                  children: [
                    for (final s in EmbeddedPartBaker.scales)
                      ButleryChoiceChip(
                        key: ValueKey('part_scale_$s'),
                        label: partScaleLabel(context, s),
                        selected: _scale == s,
                        onSelected: (_) => setState(() => _scale = s),
                      ),
                  ],
                ),
                const SizedBox(height: AppDimensions.space8),
                Text(
                  portions != null && portions > 0
                      ? context.l10n.recipePartOneBatchPortions(portions)
                      : context.l10n.recipePartOneBatch,
                  style: muted,
                ),
                const SizedBox(height: AppDimensions.space16),
                Text(
                  context.l10n.recipePartIngredientsIncluded,
                  style: AppTextStyles.labelLarge,
                ),
                ButlerySheetCard(
                  margin: false,
                  rows: [
                    for (var i = 0; i < shown.length; i++)
                      ButleryCheckboxTile(
                        key: ValueKey('part_line_$i'),
                        boxFirst: true,
                        dense: true,
                        value: !_excluded.contains(i),
                        onChanged: (on) => setState(
                          () => on ? _excluded.remove(i) : _excluded.add(i),
                        ),
                        title: Text(shown[i]),
                      ),
                  ],
                ),
                if (widget.struckPhrase != null) ...[
                  const SizedBox(height: AppDimensions.space8),
                  Text(
                    context.l10n.missingPartBakeStruck(
                      _clip(widget.struckPhrase!),
                    ),
                    style: muted,
                  ),
                ],
                if (widget.replacesLine != null) ...[
                  const SizedBox(height: AppDimensions.space8),
                  Text(
                    context.l10n.missingPartReplacesRow(
                      _clip(widget.replacesLine!),
                    ),
                    style: muted,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppDimensions.space16),
          ActionButtons.actionButton(
            context,
            key: const ValueKey('part_bake_in'),
            label: context.l10n.recipePartBakeIn,
            isExpanded: true,
            onPressed: _excluded.length >= lines.length
                ? null
                : () => Navigator.pop<BakeChoice>(context, (
                    scale: _scale,
                    excluded: Set.of(_excluded),
                  )),
          ),
          Center(
            child: ButleryTextButton(
              label: context.l10n.commonCancel,
              onPressed: () => Navigator.pop(context),
            ),
          ),
          const SizedBox(height: AppDimensions.space8),
        ],
      ),
    );
  }
}

String _clip(String text) =>
    text.length <= 60 ? text : '${text.substring(0, 59)}…';
