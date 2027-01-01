// lib/widgets/recipe/recipe_form/recipe_form_fields.dart
//
// The one ordered field column of the recipe form, for a new recipe, a
// template, an import review, an edit and a suggestion: Titel, bild,
// Portioner | Tid, Måltidstyp, Beskrivning, Ingredienser, Gör så här, then
// the folded "Fler uppgifter".
library;

import 'package:flutter/material.dart';
import 'package:butlery/services/import/youtube/youtube_link.dart';
import 'package:butlery/widgets/recipe/recipe_source_card.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/core/validators/form_validators.dart';
import 'package:butlery/services/import/gap_text_reader.dart';
import 'package:butlery/models/recipe/recipe_line_limits.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/cooking/shown_swaps.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/recipe_form/portion_amounts.dart';
import 'package:butlery/viewmodels/recipe_form_viewmodel.dart';
import 'package:butlery/widgets/common/input/styled_input.dart';
import 'package:butlery/widgets/common/menus/butlery_menu.dart';
import 'package:butlery/widgets/common/navigation/underline_tabs.dart';
import 'package:butlery/widgets/image/universal_image_manager.dart';
import 'package:butlery/widgets/import/import_original_panel.dart';
import 'package:butlery/widgets/import/import_review_summary.dart';
import 'package:butlery/widgets/recipe/recipe_form/embedded_part_sheets.dart';
import 'package:butlery/widgets/recipe/recipe_form/import_gap_section.dart';
import 'package:butlery/widgets/recipe/recipe_form/missing_part_banners.dart';
import 'package:butlery/widgets/recipe/recipe_form/portion_amounts_row.dart';
import 'package:butlery/widgets/recipe/recipe_form/recipe_dictation_button.dart';
import 'package:butlery/widgets/recipe/recipe_form/recipe_image_removal.dart';
import 'package:butlery/widgets/recipe/recipe_form/recipe_more_details_section.dart';
import 'package:butlery/widgets/recipe/recipe_form/related_from_import_banners.dart';
import 'package:butlery/widgets/recipe/recipe_form/sectioned_ingredient_list_builder.dart';
import 'package:butlery/widgets/recipe/recipe_form/step_merge_link.dart';
import 'package:butlery/widgets/recipe/recipe_form/step_swap_notes.dart';
import 'package:butlery/widgets/recipe/recipe_form/suggestion_fields.dart';
import 'package:butlery/widgets/recipe/recipe_image_permission_notice.dart';
import 'package:butlery/widgets/recipe/recipe_image_picker.dart';
import 'package:butlery/widgets/recipe/related_recipes_editor.dart';
import 'package:butlery/widgets/recipe/recipe_form/portions_and_time_fields.dart';

String? _hostOf(String? url) {
  final host = url == null ? null : Uri.tryParse(url.trim())?.host;
  if (host == null || host.isEmpty) return null;
  return host.startsWith('www.') ? host.substring(4) : host;
}

class RecipeFormFields extends StatelessWidget {
  const RecipeFormFields({
    super.key,
    required this.viewModel,
    required this.recipe,
    required this.isEdit,
    this.isVoice = false,
    required this.importedWithoutIngredients,
    this.reviewAction,
    required this.currentUserId,
    required this.titleController,
    required this.descriptionController,
    required this.titleKey,
    required this.titleFocusNode,
    required this.timeMinutesController,
    required this.yieldController,
    required this.ratingController,
    required this.sourceUrlController,
    required this.ingredientsKey,
    required this.stepsKey,
    this.stepsNote,
    this.stepSwaps = const [],
    required this.moreDetailsKey,
    required this.showOriginal,
    required this.onShowOriginalChanged,
    required this.moreDetailsOpen,
    required this.onToggleMoreDetails,
  });

  final RecipeFormViewModel viewModel;

  /// The stored recipe being edited; null for a new recipe.
  final Recipe? recipe;
  final bool isEdit;

  /// The Tala in entry: the title field gets its own microphone too.
  final bool isVoice;
  final bool importedWithoutIngredients;
  final Widget? reviewAction;
  final String currentUserId;
  final TextEditingController? titleController;
  final TextEditingController? descriptionController;
  final TextEditingController? timeMinutesController;
  final TextEditingController? yieldController;
  final TextEditingController? ratingController;
  final TextEditingController? sourceUrlController;

  /// Where a save without a usable title scrolls back to.
  final GlobalKey titleKey;
  final FocusNode titleFocusNode;
  final GlobalKey ingredientsKey;
  final GlobalKey stepsKey;

  /// Said above the steps; null says nothing.
  final String? stepsNote;

  /// The week's swaps, told beside the steps that name the food.
  final List<ShownSwap> stepSwaps;
  final GlobalKey moreDetailsKey;
  final bool showOriginal;
  final ValueChanged<bool> onShowOriginalChanged;
  final bool moreDetailsOpen;
  final VoidCallback onToggleMoreDetails;

  // Only a review of an import marks gaps, never a recipe written from scratch
  // or an edit.
  bool get _marksGaps =>
      !isEdit && (viewModel.isImportReview || importedWithoutIngredients);

  Widget _gap(ImportGap gap, Widget child, {String? heading}) =>
      ImportGapSection(
        key: ValueKey('importGapSection.${gap.name}'),
        gap: gap,
        viewModel: viewModel,
        active: _marksGaps,
        heading: heading,
        titleController: titleController,
        yieldController: yieldController,
        titleFocusNode: titleFocusNode,
        child: child,
      );

  bool get _hasOriginal =>
      viewModel.isImportReview &&
      (viewModel.originalSourceText?.trim().isNotEmpty ?? false);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    // Q6-08 = A: a member's suggestion carries the recipe's text content only
    // (RecipeSuggestionService.contentFields). Controls whose edits it would
    // not carry, or that write the owner's recipe at once (related recipes),
    // are not offered, so nothing the member does here is dropped silently
    // and no picked photo is uploaded for nothing.
    final suggests = isEdit && viewModel.suggestsChange;
    // Someone invited to the recipe can suggest more than its text (BUT-2660).
    final invited = isEdit ? viewModel.suggestion : null;
    final showingOriginal = _hasOriginal && showOriginal;
    // BUT-1845: read the stored meal type ONCE per build; the dropdown's items
    // and its selected value must both come from this.
    final mealTypeOptions = RecipeFormViewModel.mealTypeOptions(
      viewModel.mealType,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isVoice && !showingOriginal) ...[
          Text(
            l10n.recipeFormVoiceHint,
            style: AppTextStyles.bodyMedium.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppDimensions.formBlockGap),
        ],
        MissingPartBanners(viewModel: viewModel),
        if (!isEdit) RelatedFromImportBanners(viewModel: viewModel),
        if (invited != null)
          SuggestionBand(
            ownerName: invited.original.invitation?.ownerDisplayName,
          )
        else if (suggests)
          ..._suggestionBanner(context),
        if (viewModel.isImportReview)
          ImportReviewSummary(
            sourceHost: _hostOf(viewModel.sourceUrl),
            ingredientCount: viewModel.ingredients
                .where((i) => i.trim().isNotEmpty)
                .length,
            stepCount: viewModel.instructions
                .where((i) => i.trim().isNotEmpty)
                .length,
            fieldsToCheck: viewModel.importFieldsToCheck,
          ),
        ?reviewAction,
        if (_hasOriginal)
          UnderlineTabs<bool>(
            key: const ValueKey('importReviewTabs'),
            values: const [false, true],
            labelOf: (original) =>
                original ? l10n.importTabOriginal : l10n.importTabRecipe,
            selected: showOriginal,
            onChanged: onShowOriginalChanged,
          ),
        if (showingOriginal)
          ImportOriginalPanel(
            sourceText: viewModel.originalSourceText!,
            uncertainLines: viewModel.uncertainSourceLines,
          ),
        if (!showingOriginal) ...[
          KeyedSubtree(
            key: titleKey,
            child: _gap(
              ImportGap.title,
              StyledInput(
                focusNode: titleFocusNode,
                controller: titleController,
                label: l10n.recipeTitle,
                textInputAction: TextInputAction.next,
                suffixIcon: isVoice
                    ? RecipeTitleDictationButton(
                        viewModel: viewModel,
                        controller: titleController,
                      )
                    : null,
                onChanged: viewModel.setTitle,
                showWarning: viewModel.fieldsNeedingImprovement.contains(
                  'title',
                ),
                validator: FormValidators.combine([
                  FormValidators.required(l10n.recipeTitle),
                  FormValidators.minLength(
                    RecipeLineLimits.titleMin,
                    l10n.recipeTitle,
                  ),
                  FormValidators.maxLength(
                    RecipeLineLimits.title,
                    l10n.recipeTitle,
                  ),
                  viewModel.state.recipeTextCheck(l10n.recipeTitle),
                ]),
              ),
            ),
          ),
          const SizedBox(height: AppDimensions.formBlockGap),
          if (viewModel.sourceUrl case final source?
              when !isEdit && YouTubeLink.isYouTube(source)) ...[
            RecipeSourceCard(sourceUrl: source),
            const SizedBox(height: AppDimensions.formBlockGap),
          ],
          if (invited != null) SuggestionPhotoField(suggestion: invited),
          if (!suggests) ..._imageSection(context),
          // The box for missing servings takes the whole width, below the row.
          _gap(
            ImportGap.portions,
            PortionsAndTimeFields(
              viewModel: viewModel,
              timeMinutesController: timeMinutesController,
              yieldController: yieldController,
            ),
          ),
          if (isEdit) ..._portionAmounts(),
          const SizedBox(height: AppDimensions.formBlockGap),
          ButleryDropdown<String>(
            label: l10n.recipeMealType,
            semanticLabel: l10n.recipeMealType,
            value: mealTypeOptions.selected,
            options: [
              for (final mt in mealTypeOptions.values)
                ButleryDropdownOption<String>(value: mt, label: mt),
            ],
            onChanged: viewModel.setMealType,
          ),
          const SizedBox(height: AppDimensions.formBlockGap),
          StyledInput(
            controller: descriptionController,
            label: l10n.recipeDescriptionOptional,
            maxLines: 2,
            minLines: 2,
            textInputAction: TextInputAction.next,
            onChanged: viewModel.setDescription,
            validator: FormValidators.combine([
              FormValidators.maxLength(
                RecipeLineLimits.description,
                l10n.recipeDescription,
              ),
              viewModel.state.recipeTextCheck(l10n.recipeDescription),
            ]),
          ),
          const SizedBox(height: AppDimensions.formBlockGap),
          KeyedSubtree(
            key: ingredientsKey,
            child: _gap(
              ImportGap.ingredients,
              _ingredients(context),
              heading: l10n.recipeIngredient,
            ),
          ),
          if (invited != null) const SuggestionNutritionNote(),
          const SizedBox(height: AppDimensions.formBlockGap),
          KeyedSubtree(
            key: stepsKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (stepsNote case final note?)
                  Padding(
                    padding: const EdgeInsets.only(
                      bottom: AppDimensions.space12,
                    ),
                    child: Text(
                      note,
                      style: AppTextStyles.bodyMedium.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                if (stepSwaps.isNotEmpty)
                  StepSwapNotes.unplaced(
                    swaps: stepSwaps,
                    controllers: viewModel.instructionControllers,
                  ),
                _gap(
                  ImportGap.steps,
                  _steps(context),
                  heading: l10n.recipeMethodHeading,
                ),
              ],
            ),
          ),
          const SizedBox(height: AppDimensions.formBlockGap),
          if (invited != null)
            SuggestionSourceAndTags(
              viewModel: viewModel,
              suggestion: invited,
              sourceUrlController: sourceUrlController,
            ),
          // BUT-1057: link/unlink other recipes; a stored recipe only.
          if (!suggests && viewModel.originalRecipe != null) ...[
            RelatedRecipesEditor(
              currentRecipeId: viewModel.originalRecipe!.id,
              relatedRecipes: viewModel.relatedRecipes,
              onLink: viewModel.linkRelatedRecipe,
              onUnlink: viewModel.unlinkRelatedRecipe,
            ),
            const SizedBox(height: AppDimensions.formBlockGap),
          ],
          if (!suggests)
            KeyedSubtree(
              key: moreDetailsKey,
              child: RecipeMoreDetailsSection(
                viewModel: viewModel,
                expanded: moreDetailsOpen,
                onToggle: onToggleMoreDetails,
                ratingController: ratingController,
                sourceUrlController: sourceUrlController,
                showManageTags: isEdit,
              ),
            ),
        ],
      ],
    );
  }

  List<Widget> _suggestionBanner(BuildContext context) => [
    Text(
      context.l10n.recipeSuggestionBannerTitle,
      style: AppTextStyles.bodyBold,
    ),
    const SizedBox(height: AppDimensions.space4),
    Text(
      context.l10n.recipeSuggestionCoversText,
      style: AppTextStyles.bodySmall.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
    const SizedBox(height: AppDimensions.formBlockGap),
  ];

  List<Widget> _imageSection(BuildContext context) => [
    UniversalImageManager.recipeEdit(
      imageUrls: viewModel.imageUrls,
      onRemoveImage: (index) =>
          removeRecipeImageWithUndo(context, viewModel, index),
      onReorder: viewModel.reorderImages,
      onSetPrimary: (index) {
        if (index < viewModel.imageUrls.length) {
          viewModel.setPrimaryImage(viewModel.imageUrls[index]);
        }
      },
      userId: currentUserId,
      onPickImage: () =>
          RecipeImagePicker.showAndPick(context: context, viewModel: viewModel),
      maxImages: 5,
      isLoading: viewModel.isUploadingImage,
      uploadStatuses: viewModel.imageUploadStatuses,
      onRetryUpload: viewModel.retryImageUpload,
      onCancelUpload: (pathOrUrl) async {
        // BUT-932: wrap remove with undo SnackBar. The VM defers Storage
        // deletion until save, so undo restores the image without
        // re-uploading.
        await viewModel.cancelImageUpload(pathOrUrl);
        if (!context.mounted) return;
        if (!viewModel.hasPendingImageDeletion) return;
        SnackBarUtils.showUndo(
          context,
          context.l10n.imageRemovedUndoMessage,
          onUndo: viewModel.restoreLastImageDeletion,
        );
      },
      uploadQueueStatus: viewModel.uploadQueueStatusText,
      uploadManagementSummary: viewModel.uploadManagementSummary,
      onRetryAllFailed: viewModel.retryAllFailedUploads,
      onCancelAllActive: viewModel.cancelAllActiveUploads,
      onClearAllFailed: viewModel.clearAllFailedUploads,
    ),
    RecipeImagePermissionNotice(viewModel: viewModel),
    const SizedBox(height: AppDimensions.formBlockGap),
  ];

  List<Widget> _portionAmounts() {
    final status = viewModel.state.portionAmountsStatus;
    if (status == PortionAmountsStatus.hidden) return const [];
    return [
      const SizedBox(height: AppDimensions.space12),
      PortionAmountsRow(
        status: status,
        amountsPortions: viewModel.state.portionAmounts.basis!,
        portions: viewModel.portions!,
        onRecalculate: viewModel.state.recalculateAmounts,
        onUndo: viewModel.state.undoRecalculation,
      ),
    ];
  }

  Widget _ingredients(BuildContext context) {
    final sections = viewModel.state.ingredientSectionState;
    return SectionedIngredientListBuilder(
      label: context.l10n.recipeIngredient,
      rows: sections.rows,
      lineControllers: viewModel.ingredientControllers,
      headingControllerFor: sections.headingController,
      onLineChanged: viewModel.updateIngredient,
      onAddLine: viewModel.addIngredient,
      onLastLineFilled: viewModel.ensureTrailingIngredientLine,
      onRemoveLine: viewModel.removeIngredient,
      onReorder: viewModel.moveIngredientRow,
      onAddHeading: viewModel.addIngredientHeading,
      onRemoveHeading: viewModel.removeIngredientHeading,
      onMoveLineToSection: viewModel.moveIngredientLineToSection,
      canAddHeading: sections.canAddHeading,
      asksAboutSlips: true,
      headingSubtitleFor: (id) =>
          EmbeddedPartFlow.subtitle(context, viewModel, id),
      headingTrailingFor: (id) => EmbeddedPartFlow.menu(viewModel, id),
      footer: EmbeddedPartFlow.addButton(
        context,
        viewModel,
        showRelatedHint:
            !(isEdit && viewModel.suggestsChange) &&
            viewModel.originalRecipe != null,
      ),
      headerTrailing: RecipeDictationButton(
        viewModel: viewModel,
        part: RecipeDictationPart.ingredients,
      ),
    );
  }

  Widget _steps(BuildContext context) {
    final sections = viewModel.state.instructionSectionState;
    return SectionedIngredientListBuilder(
      title: context.l10n.recipeMethodHeading,
      label: context.l10n.recipeInstruction,
      keyPrefix: 'step_',
      removeLineLabel: context.l10n.commonRemoveLabel(
        context.l10n.recipeInstruction,
      ),
      rows: sections.rows,
      lineControllers: viewModel.instructionControllers,
      headingControllerFor: sections.headingController,
      onLineChanged: viewModel.updateInstruction,
      onAddLine: viewModel.addInstruction,
      // No auto-grow: a new empty step popping in mid-type was jarring;
      // "+ Lägg till" adds one.
      onLastLineFilled: () {},
      onRemoveLine: viewModel.removeInstruction,
      onReorder: viewModel.moveInstructionRow,
      onAddHeading: viewModel.addInstructionHeading,
      onRemoveHeading: viewModel.removeInstructionHeading,
      onMoveLineToSection: viewModel.moveInstructionLineToSection,
      canAddHeading: sections.canAddHeading,
      noteUnderLine: stepSwaps.isEmpty
          ? null
          : (line) => StepSwapNotes.under(
              line,
              swaps: stepSwaps,
              controllers: viewModel.instructionControllers,
            ),
      onMergeWithNext: (i) =>
          StepMergeLink.mergeWithUndo(context, viewModel, i),
      headerTrailing: RecipeDictationButton(
        viewModel: viewModel,
        part: RecipeDictationPart.steps,
      ),
    );
  }
}
