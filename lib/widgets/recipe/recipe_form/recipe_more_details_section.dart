// lib/widgets/recipe/recipe_form/recipe_more_details_section.dart
//
// "Fler uppgifter" in the recipe form: rating, source and tags, folded.
// Meal type and description stay open above it.
library;

import 'package:flutter/material.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/core/utils/swedish_decimal_input.dart';
import 'package:butlery/core/validators/form_validators.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/viewmodels/recipe_form_viewmodel.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/input/styled_input.dart';
import 'package:butlery/widgets/common/list/butlery_disclosure_row.dart';
import 'package:butlery/widgets/recipe/recipe_form/stored_source_text_row.dart';
import 'package:butlery/widgets/tagging/personal_tag_selector.dart';
import 'package:butlery/widgets/tagging/tag_editor_sheet.dart';

/// Whether the section starts open: something in it already holds a value.
/// A rating of 0 counts, it is a value the user will see in the field.
bool moreDetailsOpens({
  required double? rating,
  required String? sourceUrl,
  required Iterable<String> tags,
  required bool hasStoredSourceText,
}) =>
    rating != null ||
    (sourceUrl?.trim().isNotEmpty ?? false) ||
    tags.any((t) => t.trim().isNotEmpty) ||
    hasStoredSourceText;

/// `Uri` percent-encodes å, ä and ö in a host; the raw form is kept when the
/// encoding is not valid UTF-8.
String _readableHost(String source) {
  final host = (Uri.tryParse(source)?.host).orEmpty();
  try {
    return Uri.decodeComponent(host);
  } on ArgumentError {
    return host;
  } on FormatException {
    return host;
  }
}

/// What the row says it holds, e.g. "Betyg 4,5 · ica.se · 2 taggar". A source
/// that is not a web address is named only as "Källa". Null when empty.
String? moreDetailsSummary(
  AppLocalizations l10n, {
  required double? rating,
  required String? sourceUrl,
  required Iterable<String> tags,
}) {
  final source = (sourceUrl?.trim()).orEmpty();
  final host = _readableHost(source);
  final tagCount = tags.where((t) => t.trim().isNotEmpty).length;
  final parts = [
    if (rating != null)
      l10n.recipeFormMoreDetailsRating(formatSwedishDecimal(rating)),
    if (source.isNotEmpty)
      host.isEmpty
          ? l10n.recipeFormMoreDetailsSource
          : host.replaceFirst(RegExp(r'^www\.'), ''),
    if (tagCount > 0) l10n.recipeFormMoreDetailsTags(tagCount),
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}

/// True when a field inside the section would fail its validator. Runs on the
/// controllers' text because a folded section builds no fields, so the form
/// key cannot see them.
bool moreDetailsHasProblems({
  required String ratingText,
  required String sourceText,
}) =>
    FormValidators.rating()(ratingText) != null ||
    FormValidators.recipeSourceUrl()(sourceText) != null;

class RecipeMoreDetailsSection extends StatelessWidget {
  const RecipeMoreDetailsSection({
    super.key,
    required this.viewModel,
    required this.expanded,
    required this.onToggle,
    required this.ratingController,
    required this.sourceUrlController,
    required this.showManageTags,
  });

  final RecipeFormViewModel viewModel;
  final bool expanded;
  final VoidCallback onToggle;
  final TextEditingController? ratingController;
  final TextEditingController? sourceUrlController;

  /// Auto-generated tags exist only for a stored recipe.
  final bool showManageTags;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ButleryDisclosureRow(
          key: const ValueKey('recipe-form-more-details'),
          title: l10n.recipeFormMoreDetails,
          // Open, the fields below say it themselves.
          summary: expanded
              ? null
              : moreDetailsSummary(
                  l10n,
                  rating: viewModel.rating,
                  sourceUrl: viewModel.sourceUrl,
                  tags: viewModel.tags,
                ),
          expanded: expanded,
          onTap: onToggle,
        ),
        if (expanded) ...[
          const SizedBox(height: AppDimensions.space8),
          StyledInput(
            controller: ratingController,
            label: l10n.recipeRating,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: const [SwedishDecimalInputFormatter()],
            textInputAction: TextInputAction.next,
            // BUT-1910: `double.tryParse` returns null on a comma, so "8,5"
            // set no rating at all and said nothing; `parseSwedishDecimal`
            // reads it.
            onChanged: (value) =>
                viewModel.setRating(parseSwedishDecimal(value)),
            validator: FormValidators.rating(),
          ),
          const SizedBox(height: AppDimensions.formBlockGap),
          StyledInput(
            controller: sourceUrlController,
            label: l10n.recipeSourceUrl,
            hint: l10n.recipeSourceUrlHint,
            helperText: viewModel.sourceUrl == l10n.recipeSharedFromApp
                ? l10n.recipeImportedFromShare
                : l10n.recipeSourceUrlHelper,
            prefixIcon: const ButleryIcon(
              ButleryIcons.link,
              size: AppDimensions.iconSizeM,
            ),
            keyboardType: TextInputType.url,
            onChanged: viewModel.setSourceUrl,
            validator: FormValidators.recipeSourceUrl(),
          ),
          const SizedBox(height: AppDimensions.formBlockGap),
          StoredSourceTextRow(viewModel: viewModel),
          PersonalTagSelector(
            selectedTagIds: viewModel.tags.where((t) => t.isNotEmpty).toList(),
            onChanged: viewModel.setPersonalTagNames,
            title: l10n.recipePersonalTags,
            showManageButton: true,
          ),
          if (showManageTags) ...[
            const SizedBox(height: AppDimensions.space8),
            _manageTagsButton(context),
          ],
          const SizedBox(height: AppDimensions.formBlockGap),
        ],
      ],
    );
  }

  Widget _manageTagsButton(BuildContext context) {
    final hasAutoTags = viewModel.recipe?.tagResult?.tags.isNotEmpty ?? false;
    return ActionButtons.outlinedButton(
      context,
      label: hasAutoTags
          ? context.l10n.recipeManageAllTags
          : context.l10n.recipeAddTags,
      icon: ButleryIcons.tag,
      onPressed: () => _openTagEditor(context),
    );
  }

  Future<void> _openTagEditor(BuildContext context) async {
    final recipe = viewModel.recipe;
    if (recipe == null) return;

    final result = await TagEditorSheet.show(context, recipe);
    if (result != null) {
      viewModel.setTagOverrides(result.overrides);
      if (result.mealType != recipe.core.mealType) {
        viewModel.setMealType(result.mealType);
      }
      if (context.mounted) {
        SnackBarUtils.showSuccess(context, context.l10n.recipeTagsUpdated);
      }
    }
  }
}
