// lib/views/recipe_detail/recipe_detail_shared_widgets.dart
//
// Shared builder methods used by both mobile and tablet recipe detail layouts.
// Eliminates ~170 lines of duplication between recipe_detail_view.dart and
// recipe_detail_tablet_content.dart.

import 'dart:async';

import 'package:butlery/widgets/common/butlery_expanded_hit_area.dart';
import 'package:butlery/core/utils/external_link.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:flutter/material.dart';
import 'package:butlery/widgets/menu/party/guest_needs_notice.dart';
import 'package:butlery/widgets/recipe/missing_part_view_band.dart';
import 'package:butlery/widgets/recipe/recipe_about_section.dart';
import 'package:butlery/widgets/recipe/recipe_allergen_row.dart';
import 'package:butlery/widgets/recipe/recipe_source_card.dart';
import 'package:butlery/widgets/recipe/recipe_source_link.dart';
import 'package:butlery/widgets/recipe/recipe_head_card.dart';
import 'package:butlery/widgets/recipe/recipe_fact_row.dart';
import 'package:butlery/services/import/youtube/youtube_link.dart';
import 'package:butlery/views/mina_recept/invited_recipe_actions.dart';
import 'package:butlery/widgets/common/surfaces/butlery_card_surface.dart';
import 'package:butlery/widgets/recipe/copied_from_line.dart';
import 'package:butlery/widgets/recipe/invited_owner_line.dart';
import 'package:provider/provider.dart';
import 'package:butlery/models/recipe/recipe_origin.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/recipe/recipe_completeness.dart';
import 'package:butlery/viewmodels/recipe/recipe_choice_reading.dart';
import 'package:butlery/viewmodels/recipe_detail_viewmodel.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_actions.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_content.dart';
import 'package:butlery/views/recipe_detail/nutrition/recipe_nutrition_section.dart';
import 'package:butlery/services/tagging/swapped_rows.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_metadata.dart';
import 'package:butlery/views/recipe_detail/recipe_profile_visibility.dart';
import 'package:butlery/views/recipe_detail/recipe_tag_editing.dart';
import 'package:butlery/views/family/family_rating_breakdown.dart';
import 'package:butlery/views/recipe_detail/fullscreen_image_viewer.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/widgets/common/badges/unified_badge.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/services/tagging/swapped_dish.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/services/tagging/tagging_service.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/recipe/cooked_amount.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/constants/routes.dart';

/// Shared widget builders for recipe detail layouts (mobile + tablet).
abstract final class RecipeDetailSharedWidgets {
  static final _bareHost = RegExp(
    r'^([a-z0-9-]+\.)+([a-z]{2,}|xn--[a-z0-9-]+)$',
  );

  /// The provenance row under the title. Extracted from [buildTitleSection] so
  /// the link-vs-text decision is testable on its own: the parent composes
  /// `RecipeDetailMetadata`, which resolves services, and proving one branch
  /// should not require standing up a service locator.
  ///
  /// BUT-1819: `sourceUrl` is a PROVENANCE field, not a URL field. A dozen
  /// writers put a sentence in it — `'Butlerys receptsamling'` on the seeds,
  /// `'Från Butlerys arkiv'` on an archive import. `recipeCopiedFrom(title)`
  /// is written only by `RecipeFactory.createPersonalCopy`, which nothing calls
  /// today — the realtime copy uses a different sentence and copy-on-write
  /// keeps the original value, so no live path produces it.
  /// Accounts seeded before this ticket still hold the English
  /// `'Butlery recipe collection'`; nothing backfills them.
  /// Drawing all of them as links produced two dead affordances: a bare
  /// "Från " (empty host) and a doubled "Från Kopierat från: X" (`tryParse`
  /// returns null, so the `?? url` fallback prints the whole sentence — the
  /// SPACE before the colon breaks the parse, not the colon itself).
  ///
  /// Gating on the value BEING a link also makes a hostile `javascript:` source
  /// untappable rather than tappable-and-refused — the real protection for
  /// anything stored before the repository sanitizer started running.
  static Widget buildSourceRow(
    BuildContext context,
    Recipe recipe, {
    required VoidCallback onCompare,
  }) {
    final cs = Theme.of(context).colorScheme;
    final url = recipe.sourceUrl;
    if (url == null || url.isEmpty) return const SizedBox.shrink();

    // A link's answer may name the site without an address to open, and a
    // saved copy of it keeps that name.
    final siteOnly =
        recipe.createdBy == RecipeOrigin.linkCreator || _bareHost.hasMatch(url);
    if (!isSafeExternalUrl(url)) {
      // Plain text: no link semantics, no tap target, no icon, and NOT wrapped
      // in `recipeSourceFrom` — the raw value already reads as a sentence, and
      // that wrapper is what produced "Från ".
      return Text(
        siteOnly ? context.l10n.recipeSourceFrom(url) : url,
        style: AppTextStyles.bodyMedium.copyWith(color: cs.onSurfaceVariant),
      );
    }

    return RecipeSourceLink(
      sourceUrl: url,
      sourceAuthor: recipe.sourceAuthor,
      onTap: onCompare,
    );
  }

  /// Whether the page draws "Från {site}", which opens the comparison; a
  /// recipe without it needs the way in from the menu.
  static bool hasSourceLink(Recipe recipe) =>
      isSafeExternalUrl(recipe.sourceUrl) && !_isVideoCard(recipe);

  /// YouTube's own logo and "Öppna videon" keep their card (R-48); every other
  /// source is a line of its own in the head.
  static bool _isVideoCard(Recipe recipe) =>
      isSafeExternalUrl(recipe.sourceUrl) &&
      YouTubeLink.isYouTube(recipe.sourceUrl!);

  /// The block under the head: the facts, the allergen tags, the source, then
  /// the card with the waiting row.
  static Widget buildTitleSection({
    required BuildContext context,
    required Recipe recipe,
    required RecipeDetailViewModel viewModel,
    required RecipeDetailActions actions,
    required VoidCallback onCompare,
    bool canAddPhoto = false,
    bool publicCopy = false,
    bool receivedCopy = false,
    Widget? waitingRow,
  }) {
    final videoCard = _isVideoCard(recipe);
    final invitation = recipe.invitation;
    final copiedFrom = recipeInvitationsOn()
        ? recipe.core.origin?.copiedFromUserId
        : null;
    final hasSource = recipe.sourceUrl?.isNotEmpty ?? false;

    return Container(
      width: double.infinity,
      // The facts sit close under the head; their touch room is the first
      // child below.
      padding: AppDimensions.responsiveContentPadding(
        context,
      ).copyWith(top: 0, bottom: 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(height: RecipeFactRow.factReach.top),
          if (invitation != null)
            InvitedOwnerLine(ownerName: invitation.ownerDisplayName),
          if (copiedFrom != null) CopiedFromLine(userId: copiedFrom),
          // BUT-643: the calories or the nutrition link is the last fact. The
          // reach wraps the section, or its column would swallow a touch just
          // above the facts.
          ButleryExpandedHitArea(
            reach: RecipeFactRow.factReach,
            child: RecipeNutritionSection(
              // Counted on the rows the page lists, a week's swaps made.
              recipe: SwappedRows.shown(
                recipe,
                viewModel.weekVariants ?? const [],
              ),
              portions: actions.currentPortions,
              canAnswerFoods: canAnswerFoods(
                recipe,
                publicCopy: publicCopy,
                receivedCopy: receivedCopy,
              ),
              factRow: (nutritionFact) => RecipeDetailMetadata(
                publicCopy: publicCopy,
                viewModel: viewModel,
                amount: CookedAmount(
                  portions: actions.currentPortions,
                  batch: actions.batch,
                ),
                nutritionFact: nutritionFact,
              ),
            ),
          ),
          SizedBox(height: RecipeFactRow.factReach.bottom),
          _allergenTags(recipe, viewModel),
          GuestNeedsNotice(
            viewModel.guestVerdict,
            padding: const EdgeInsets.only(
              top: AppDimensions.space4,
              bottom: AppDimensions.space8,
            ),
          ),
          if (hasSource && !videoCard)
            buildSourceRow(context, recipe, onCompare: onCompare),
          if (recipe.isOwnerCopy)
            Padding(
              padding: const EdgeInsets.only(top: AppDimensions.space8),
              child: UnifiedBadge.status(
                label: context.l10n.recipeOwnerCopyLabel,
              ),
            ),
          RecipeProfileVisibilityPill(recipe: recipe),
          if (videoCard)
            Padding(
              padding: const EdgeInsets.only(top: AppDimensions.space12),
              child: RecipeSourceCard(
                sourceUrl: recipe.sourceUrl!,
                sourceAuthor: recipe.sourceAuthor,
              ),
            ),
          RecipeHeadCard(children: [?waitingRow]),
          if (!publicCopy && invitation == null)
            FamilyRatingBreakdown(recipe: recipe),
          if (recipe.hasMissingParts &&
              (canAddPhoto || recipe.createdBy == RecipeOrigin.linkCreator))
            MissingPartViewBand(
              parts: recipe.core.embeddedParts ?? const [],
              onAddNow: canAddPhoto ? () => actions.editRecipe(context) : null,
              onManageTags: canAddPhoto
                  ? () => unawaited(manageRecipeTags(context, viewModel))
                  : null,
            ),
        ],
      ),
    );
  }

  static Widget _allergenTags(
    Recipe recipe,
    RecipeDetailViewModel viewModel,
  ) => Selector<UserService, UserAllergenPreferences>(
    selector: (_, svc) => svc.allergenPreferences,
    builder: (context, allergenPrefs, _) {
      final cooked = _cooked(recipe, viewModel);
      final reading = _choiceReading(cooked, viewModel, allergenPrefs);
      return RecipeAllergenRow(
        recipe: cooked,
        prefs: allergenPrefs,
        onOpenAssessment: RecipeAboutScope.maybeOf(context)?.reveal,
        freeWithChoice: reading?.allergensFreeWithChoice ?? const {},
        choiceOf: reading?.choiceOf,
      );
    },
  );

  /// [recipe] as the week's dish the page was opened from is cooked.
  static Recipe _cooked(Recipe recipe, RecipeDetailViewModel viewModel) =>
      SwappedDish.asCooked(recipe, viewModel.weekVariants ?? const []).recipe;

  static RecipeChoiceReading? _choiceReading(
    Recipe recipe,
    RecipeDetailViewModel viewModel,
    UserAllergenPreferences prefs,
  ) => recipe.tagResult == null
      ? null
      : RecipeChoiceReading.of(
          recipe,
          weekVariants: viewModel.weekVariants,
          allergens: prefs.trackedAllergens,
          diets: prefs.trackedDietary,
        );

  /// The "Om receptet" row below the lists, which opens the sheet with the
  /// allergen assessment, the description and the tags. Both layouts place
  /// it inside the page's [RecipeAboutScope], so the allergen tags open the
  /// same sheet. [canAnswerFoods] and [canManageTags] as in the sheet.
  static Widget buildAboutSection({
    required Recipe recipe,
    required RecipeDetailViewModel viewModel,
    bool canAnswerFoods = false,
    bool canManageTags = false,
  }) {
    final cooked = _cooked(recipe, viewModel);
    return Selector<UserService, UserAllergenPreferences>(
      selector: (_, svc) => svc.allergenPreferences,
      builder: (context, allergenPrefs, _) => RecipeAboutSection(
        recipe: cooked,
        prefs: allergenPrefs,
        choices: _choiceReading(cooked, viewModel, allergenPrefs),
        // A question about a food swapped in would be answered on the recipe.
        canAnswerFoods: canAnswerFoods && identical(cooked, recipe),
        onManageTags: canManageTags
            ? (context) => manageRecipeTags(context, viewModel)
            : null,
        // An invited recipe's corrections are its owner's.
        onResetAllergenOverride: recipe.invitation != null
            ? null
            : viewModel.resetAllergenOverride,
        onConfirmAllergen: (key, {required confirmed}) async {
          final stored = await viewModel.setAllergenConfirmed(
            key,
            confirmed: confirmed,
          );
          if (stored || !context.mounted) return;
          SnackBarUtils.showFailure(
            context,
            what: context.l10n.commonErrorOccurred,
          );
        },
        isTaggingDegraded:
            ServiceLocator.tryGet<TaggingService>()?.isInDegradedMode ?? false,
      ),
    );
  }

  /// The household is asked about its own food, not about a recipe somebody
  /// only shows them.
  static bool canAnswerFoods(
    Recipe recipe, {
    required bool publicCopy,
    required bool receivedCopy,
  }) => recipe.invitation == null && !publicCopy && !receivedCopy;

  /// Completeness banner, recipe content and "Om receptet": the run of
  /// children both layouts place in a column, in this order. [onChanged]
  /// rebuilds the caller after a portion change.
  static List<Widget> buildBodyBlock({
    required BuildContext context,
    required Recipe recipe,
    required RecipeDetailViewModel viewModel,
    required RecipeDetailActions actions,
    required VoidCallback onChanged,
    bool tabbed = true,
    bool publicCopy = false,
    bool receivedCopy = false,
    bool canManageTags = false,
  }) {
    return [
      if (showsCompletenessBanner(recipe, receivedCopy: receivedCopy))
        buildCompletenessBanner(context, recipe),
      Selector<UserService, UserAllergenPreferences>(
        selector: (_, svc) => svc.allergenPreferences,
        builder: (context, allergenPrefs, _) {
          actions.syncWithRecipe(viewModel.recipe);
          return RecipeDetailContent(
            viewModel: viewModel,
            scaledIngredients: actions.scaledIngredients,
            currentPortions: actions.currentPortions,
            batch: actions.batch,
            onBatchChanged: (batch, ingredients) {
              actions.onBatchChanged(batch, ingredients);
              onChanged();
            },
            onPortionChanged: (portions, ingredients) {
              actions.onPortionChanged(portions, ingredients);
              onChanged();
            },
            userAllergenPrefs: allergenPrefs.showOnDetail
                ? allergenPrefs.trackedAllergens
                : null,
            userDietaryPrefs: allergenPrefs.showOnDetail
                ? allergenPrefs.trackedDietary
                : null,
            showCoverage: allergenPrefs.showCoverage,
            tabbed: tabbed,
          );
        },
      ),
      buildAboutSection(
        recipe: recipe,
        viewModel: viewModel,
        canManageTags: canManageTags,
        canAnswerFoods: canAnswerFoods(
          recipe,
          publicCopy: publicCopy,
          receivedCopy: receivedCopy,
        ),
      ),
    ];
  }

  static bool showsCompletenessBanner(
    Recipe recipe, {
    required bool receivedCopy,
  }) =>
      !receivedCopy &&
      recipe.invitation == null &&
      recipe.completenessScore < incompleteThreshold;

  /// Completeness banner: shows missing fields and an edit button.
  static Widget buildCompletenessBanner(BuildContext context, Recipe recipe) {
    final cs = Theme.of(context).colorScheme;
    final missing = recipe.missingFields;
    final missingLabels = missing.map(
      (f) => switch (f) {
        RecipeField.title => context.l10n.recipeImproveMissingTitle,
        RecipeField.ingredients => context.l10n.recipeImproveMissingIngredients,
        RecipeField.instructions =>
          context.l10n.recipeImproveMissingInstructions,
        RecipeField.portions => context.l10n.recipeImproveMissingPortions,
        RecipeField.time => context.l10n.recipeImproveMissingTime,
        RecipeField.image => context.l10n.recipeImproveMissingImage,
      },
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppDimensions.space16,
        0,
        AppDimensions.space16,
        AppDimensions.space16,
      ),
      child: ButleryCardSurface(
        padding: const EdgeInsets.symmetric(
          horizontal: AppDimensions.space16,
          vertical: AppDimensions.space12,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ButleryIcon(
                  ButleryIcons.info,
                  size: AppDimensions.iconSize18,
                  color: cs.onSurface,
                ),
                const SizedBox(width: AppDimensions.space8),
                // Flexible: the title must wrap at narrow widths (BUT-1230 —
                // an unbounded Text here overflowed the Row at <=420px).
                Flexible(
                  child: Text(
                    context.l10n.recipeImproveTitle,
                    style: AppTextStyles.titleBold.copyWith(
                      color: cs.onSurface,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppDimensions.space8),
            Text(
              missingLabels.join(', '),
              style: AppTextStyles.bodySmall.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppDimensions.space8),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: ButleryTextButton(
                onPressed: () => Navigator.pushNamed(
                  context,
                  Routes.editRecipe,
                  arguments: recipe,
                ),
                label: context.l10n.commonEdit,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Opens fullscreen image viewer for the given image URLs.
  static void showFullscreenImage(
    BuildContext context,
    List<String> imageUrls,
    int initialIndex,
  ) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => FullscreenImageViewer(
          imageUrls: imageUrls,
          initialIndex: initialIndex,
        ),
      ),
    );
  }
}
