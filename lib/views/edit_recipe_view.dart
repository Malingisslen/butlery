/// Comprehensive recipe editing view with all components inlined for maintainability.
/// This view provides complete recipe editing interface following MVVM architecture,
/// specializing in recipe editing, collaborative features, and comprehensive form management.
/// **Single Responsibility Focus:**
/// - Recipe Editing Interface Excellence with form validation
/// - Collaborative Status Integration with permission management
/// - Multi-Provider Coordination with service integration
/// - Loading Overlay Management with user feedback
/// **Components Inlined** (all previously separate files):
/// - edit_recipe_actions.dart: Save and fork functionality
/// - edit_recipe_app_bar.dart: AppBar with collaborative status
/// - edit_recipe_banners.dart: Smart banners for status display
/// - edit_recipe_bottom_bar.dart: Permissions-based action buttons
/// - edit_recipe_form_fields.dart: All form fields and inputs
/// - edit_recipe_image_picker.dart: Image picker modal
/// - edit_recipe_dynamic_list.dart: Dynamic list builder
/// **Multi-Provider Architecture:**
/// - AuthService for user authentication and permission management
/// - RecipeFormViewModel for recipe editing state and form coordination
/// - CollaborativeStatusViewModel for collaborative editing awareness

// lib/views/edit_recipe_view.dart

import 'package:flutter/material.dart';
import 'package:butlery/widgets/recipe/recipe_form/missing_part_banners.dart';
import 'package:butlery/widgets/recipe/recipe_form/save_part_as_own_prompt.dart';
import 'package:butlery/viewmodels/recipe_form/missing_part_resolution.dart';
import 'package:butlery/widgets/common/menus/butlery_menu.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_save_blocker.dart';
import 'package:butlery/widgets/recipe/recipe_form/recipe_dictation_button.dart';
import 'package:butlery/widgets/recipe/recipe_form/recipe_image_removal.dart';
import 'package:butlery/widgets/recipe/recipe_form/save_blocked_hint.dart';
import 'package:butlery/widgets/recipe/recipe_form/stored_source_text_row.dart';
import 'package:butlery/widgets/common/buttons/hero_button.dart';
import 'package:butlery/widgets/recipe/recipe_form/draft_save_indicator.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/realtime/conflict_banner.dart';
import 'package:provider/provider.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/viewmodels/recipe_form_viewmodel.dart';
import 'package:butlery/viewmodels/collaborative_status_viewmodel.dart';
import 'package:butlery/widgets/common/state_widget.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/widgets/recipe/recipe_form/step_merge_link.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/recipe/unsaved_changes_dialog.dart';
import 'package:butlery/widgets/common/buttons/butlery_close_button.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog.dart';
import 'package:butlery/widgets/common/utility_components.dart';
import 'package:butlery/widgets/social/collaborative/collaborative_indicators.dart';
import 'package:butlery/models/permissions/edit_mode.dart';
import 'package:butlery/core/validators/form_validators.dart';
import 'package:butlery/core/utils/swedish_decimal_input.dart';
import 'package:butlery/widgets/image/universal_image_manager.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/core/responsive/breakpoints.dart';
import 'package:butlery/widgets/common/layout/butlery_page.dart';
import 'package:butlery/widgets/common/layout/layout_containers.dart';
import 'package:butlery/widgets/common/layout_components.dart';
import 'package:butlery/widgets/recipe/recipe_image_picker.dart';
import 'package:butlery/widgets/recipe/recipe_image_permission_notice.dart';
import 'package:butlery/widgets/recipe/recipe_form/sectioned_ingredient_list_builder.dart';
import 'package:butlery/widgets/recipe/recipe_form/embedded_part_sheets.dart';
import 'package:butlery/widgets/common/input/portion_scaler.dart';
import 'package:butlery/widgets/tagging/tag_editor_dialog.dart';
import 'package:butlery/widgets/tagging/personal_tag_selector.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/keyboard/keyboard_submittable_form.dart';
import 'package:butlery/widgets/recipe/related_recipes_editor.dart';
import 'package:butlery/widgets/common/input/field_error_line.dart';
import 'package:butlery/widgets/common/input/labeled_field.dart';
import 'package:butlery/widgets/common/input/styled_input.dart';

/// Comprehensive recipe editing view with all components inlined.
class EditRecipeView extends StatefulWidget {
  final Recipe recipe;

  const EditRecipeView({super.key, required this.recipe});

  @override
  State<EditRecipeView> createState() => _EditRecipeViewState();
}

class _EditRecipeViewState extends State<EditRecipeView> {
  late final CollaborativeStatusViewModel _collaborativeStatusViewModel;

  @override
  void initState() {
    super.initState();
    _collaborativeStatusViewModel =
        ServiceLocator.get<CollaborativeStatusViewModel>();
  }

  @override
  void dispose() {
    _collaborativeStatusViewModel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthService>.value(
          value: ServiceLocator.get<AuthService>(),
        ),
        ChangeNotifierProvider<RecipeFormViewModel>(
          create: (_) => RecipeFormViewModel(
            recipeService: ServiceLocator.get(),
            initialRecipe: widget.recipe,
          ),
        ),
        ChangeNotifierProvider<CollaborativeStatusViewModel>.value(
          value: _collaborativeStatusViewModel,
        ),
      ],
      child: _EditRecipeViewContent(recipe: widget.recipe),
    );
  }
}

/// Recipe editing view content managing form state and component lifecycle.
class _EditRecipeViewContent extends StatefulWidget {
  final Recipe recipe;

  const _EditRecipeViewContent({required this.recipe});

  @override
  State<_EditRecipeViewContent> createState() => _EditRecipeViewContentState();
}

/// Recipe editing view content state with all inlined components.
class _EditRecipeViewContentState extends State<_EditRecipeViewContent> {
  final _formKey = GlobalKey<FormState>();

  // Spara is never locked; a tap on an unfinished recipe lists what is missing.
  bool _triedIncompleteSave = false;
  late final String _currentUserId;

  @override
  void initState() {
    super.initState();
    _currentUserId = ServiceLocator.get<PermissionService>().currentUserId
        .orEmpty();
  }

  /// P6-U05: set once the drop to read-only has been handled, so a rebuild
  /// never offers the copy twice.
  bool _editAccessLossHandled = false;

  @override
  Widget build(BuildContext context) {
    final viewModel = context.watch<RecipeFormViewModel>();
    if (viewModel.editAccessLost && !_editAccessLossHandled) {
      _editAccessLossHandled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _onEditAccessLost(viewModel);
      });
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) async {
        if (!didPop) {
          if (viewModel.hasUnsavedChanges) {
            final shouldPop = await showUnsavedChangesDialog(context) ?? false;
            if (shouldPop && context.mounted) {
              Navigator.of(context).pop();
            }
          } else {
            Navigator.of(context).pop();
          }
        }
      },
      child: _buildPage(context, viewModel),
    );
  }

  Widget _buildPage(BuildContext context, RecipeFormViewModel viewModel) {
    final bar = _barParts(context, widget.recipe);
    return ButleryPage.undersida(
      title: bar.title,
      leading: bar.leading,
      actions: bar.actions,
      showTabBar: false,
      width: PageWidth.text,
      bottomNavigationBar: _buildBottomBar(context, viewModel),
      body: Stack(
        children: [
          Column(
            children: [
              LayoutComponents.offlineIndicator(),
              _buildSmartBanners(context, widget.recipe),
              // BUT-1162: surface silent collaborative-edit conflict
              // resolutions on this recipe (drop-in; collapses when idle).
              ConflictBanner(filterDocId: widget.recipe.id),
              Expanded(
                child: Padding(
                  padding: AppDimensions.responsiveContentPadding(context),
                  child: KeyboardSubmittableForm(
                    formKey: _formKey,
                    onSubmit: () {
                      if (viewModel.isSaving) return;
                      _onSavePressed(context, viewModel);
                    },
                    // BUT-701: scope keyboard tab-order to this form so
                    // Tab walks the fields in visual order. No visual
                    // change.
                    child: FocusTraversalGroup(
                      child: ListView(
                        children: _buildFormFields(context, viewModel),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (viewModel.isSaving)
            // An opaque surface, never a veil.
            ColoredBox(
              color: Theme.of(context).colorScheme.surface,
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: Breakpoints.pageMaxWidth(
                      context,
                      PageWidth.compact,
                    ),
                  ),
                  child: StateWidget.loading(
                    message: viewModel.suggestsChange
                        ? context.l10n.recipeSuggestionSending
                        : context.l10n.recipeUpdating,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Mönster 4 · Modal
  /// : the editor is a modal with X, never a back arrow. The
  /// bar is light, with the title in 14/700 and the draft state to the
  /// right. Closing goes through the same unsaved-changes guard as the
  /// system back gesture (PopScope above).
  ({String title, Widget leading, List<Widget> actions}) _barParts(
    BuildContext context,
    Recipe recipe,
  ) {
    final cs = Theme.of(context).colorScheme;
    final isCollaborative = context.select<CollaborativeStatusViewModel, bool>(
      (vm) =>
          vm.getRecipeCollaborativeStatus(recipe.id, recipe).isCollaborative,
    );
    final (
      isAutoSaving,
      hasRecentAutoSave,
      hasAutoSaveFailed,
      failurePeriod,
    ) = context.select<RecipeFormViewModel, (bool, bool, bool, int)>(
      (vm) => (
        vm.isAutoSaving,
        vm.hasRecentAutoSave,
        vm.hasAutoSaveFailed,
        vm.autoSaveFailurePeriod,
      ),
    );
    // Q6-08 = A: someone else's recipe is not edited, a change is suggested
    // (the menu item's own words).
    final suggests = context.select<RecipeFormViewModel, bool>(
      (vm) => vm.suggestsChange,
    );
    return (
      title: suggests
          ? context.l10n.recipeSuggestChange
          : context.l10n.recipeEdit,
      leading: ButleryCloseButton(
        key: const ValueKey('edit-recipe-close'),
        semanticLabel: context.l10n.recipeEditorClose,
      ),
      actions: [
        DraftSaveIndicator(
          isSaving: isAutoSaving,
          hasRecentSave: hasRecentAutoSave,
          hasFailed: hasAutoSaveFailed,
          failurePeriod: failurePeriod,
          color: cs.onSurface,
        ),
        // Shared editing is carried by the badge and the banner below, not
        // by a tinted bar (tokens.json:40-53).
        if (isCollaborative)
          CollaborativeIndicators.collaborativeStatusBadge(
            text: context.l10n.socialShared,
            icon: ButleryIcons.users,
          ),
      ],
    );
  }

  Widget _buildSmartBanners(BuildContext context, Recipe recipe) {
    return Column(
      children: [
        _buildCollaborativeBanner(context, recipe),
        Selector<RecipeFormViewModel, String?>(
          selector: (_, vm) => vm.editMode,
          builder: (context, _, __) {
            final recipeViewModel = context.read<RecipeFormViewModel>();
            return CollaborativeIndicators.smartPermissionsBanner(
              context: context,
              viewModel: recipeViewModel,
            );
          },
        ),
      ],
    );
  }

  Widget _buildCollaborativeBanner(BuildContext context, Recipe recipe) {
    return Selector<CollaborativeStatusViewModel, bool>(
      selector: (_, vm) =>
          vm.getRecipeCollaborativeStatus(recipe.id, recipe).isCollaborative,
      builder: (context, isCollaborative, child) {
        if (!isCollaborative) return const SizedBox.shrink();

        return CollaborativeIndicators.collaborativeBanner(
          title: context.l10n.socialEditingTogether,
          subtitle: context.l10n.socialChangesSyncAutomatically,
          context: context,
          contentId: recipe.id,
          contentType: 'recipe',
        );
      },
    );
  }

  void _onSavePressed(BuildContext context, RecipeFormViewModel viewModel) {
    if (viewModel.isValid) {
      _saveRecipe(context);
      return;
    }
    setState(() => _triedIncompleteSave = true);
    _formKey.currentState?.validate();
  }

  Widget _buildBottomBar(BuildContext context, RecipeFormViewModel viewModel) {
    if (viewModel.isValid) _triedIncompleteSave = false;
    // Your own recipe (no edit mode, owner or plain edit) saves with the one
    // primary button. Shared modes keep the permission row, which pairs
    // save with fork.
    final mode = viewModel.editModeEnum;
    if (viewModel.editMode == null ||
        mode == EditMode.owner ||
        mode == EditMode.edit) {
      // Busy keeps the name and draws the plate line.
      final blockers = viewModel.isValid
          ? const <RecipeSaveBlocker>[]
          : viewModel.saveBlockers;
      return BottomActionContainer(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_triedIncompleteSave && blockers.isNotEmpty)
              SaveBlockedHint(blockers: blockers),
            FormButton(
              key: const ValueKey('edit-recipe-save'),
              label: viewModel.suggestsChange
                  ? context.l10n.recipeSuggestionSend
                  : context.l10n.commonSaveChanges,
              busy: viewModel.isSaving,
              onPressed: () => _onSavePressed(context, viewModel),
            ),
          ],
        ),
      );
    }

    return BottomActionContainer(
      child: UtilityComponents.permissionsActionButtons(
        context: context,
        editMode: viewModel.editModeEnum ?? EditMode.noAccess,
        onSave: viewModel.isSaving || !viewModel.isValid
            ? null
            : () => _saveRecipe(context),
        onFork: viewModel.isForking || !viewModel.isValid
            ? null
            : () => _forkRecipe(context),
        isSaving: viewModel.isSaving,
        isForking: viewModel.isForking,
        isExpanded: true,
      ),
    );
  }

  List<Widget> _buildFormFields(
    BuildContext context,
    RecipeFormViewModel viewModel,
  ) {
    // BUT-1845: read the stored meal type ONCE per build; the dropdown's items
    // and its selected value must both come from this.
    final mealTypeOptions = RecipeFormViewModel.mealTypeOptions(
      viewModel.mealType,
    );
    // Q6-08 = A: a suggestion carries the recipe's text content only
    // (RecipeSuggestionService.contentFields). Controls whose edits it would
    // not carry, or that write the owner's recipe at once (related recipes),
    // are not offered, so nothing the member does here is dropped silently
    // and no picked photo is uploaded for nothing.
    final suggests = viewModel.suggestsChange;

    return [
      MissingPartBanners(viewModel: viewModel),
      if (suggests) ...[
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
      ],
      // BUT-1845: options and value must come from ONE read of the
      // stored value — the dropdown's constructor assert re-checks the
      // match on every build.
      ButleryDropdown<String>(
        label: context.l10n.recipeMealType,
        semanticLabel: context.l10n.recipeMealType,
        value: mealTypeOptions.selected,
        options: [
          for (final mt in mealTypeOptions.values)
            ButleryDropdownOption<String>(value: mt, label: mt),
        ],
        onChanged: viewModel.setMealType,
      ),
      const SizedBox(height: AppDimensions.formBlockGap),

      // Image management
      if (!suggests) ...[
        UniversalImageManager.recipeEdit(
          imageUrls: viewModel.imageUrls,
          onRemoveImage: (index) =>
              removeRecipeImageWithUndo(context, viewModel, index),
          onReorder: viewModel.reorderImages,
          onSetPrimary: (index) {
            if (index < viewModel.imageUrls.length) {
              final imageUrl = viewModel.imageUrls[index];
              viewModel.setPrimaryImage(imageUrl);
            }
          },
          userId: _currentUserId,
          onPickImage: () => RecipeImagePicker.showAndPick(
            context: context,
            viewModel: viewModel,
          ),
          maxImages: 5,
          isLoading: viewModel.isUploadingImage,
        ),
        RecipeImagePermissionNotice(viewModel: viewModel),
        const SizedBox(height: AppDimensions.formBlockGap),
      ],

      // Title field
      LabeledField(
        label: context.l10n.recipeTitle,
        child: TextFormField(
          initialValue: viewModel.title,
          errorBuilder: FieldErrorLine.builder,
          style: AppTextStyles.bodyMedium,
          textInputAction: TextInputAction.next,
          onChanged: viewModel.setTitle,
          validator: FormValidators.combine([
            FormValidators.required(context.l10n.recipeTitle),
            FormValidators.minLength(3, context.l10n.recipeTitle),
            FormValidators.maxLength(100, context.l10n.recipeTitle),
            // BUT-517: block profanity at validator level (BEFORE the API call).
            FormValidators.contentFilter(context.l10n.recipeTitle),
          ]),
        ),
      ),
      const SizedBox(height: AppDimensions.formBlockGap),

      // Description field
      LabeledField(
        label: context.l10n.recipeDescription,
        child: TextFormField(
          initialValue: viewModel.description,
          maxLines: 2,
          errorBuilder: FieldErrorLine.builder,
          style: AppTextStyles.bodyMedium,
          textInputAction: TextInputAction.next,
          onChanged: viewModel.setDescription,
          validator: FormValidators.combine([
            FormValidators.maxLength(500, context.l10n.recipeDescription),
            // BUT-517
            FormValidators.contentFilter(context.l10n.recipeDescription),
          ]),
        ),
      ),
      const SizedBox(height: AppDimensions.formBlockGap),

      // Portions field
      LabeledField(
        label: context.l10n.recipePortions,
        child: TextFormField(
          initialValue: (viewModel.portions?.toString()).orEmpty(),
          errorBuilder: FieldErrorLine.builder,
          style: AppTextStyles.bodyMedium,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.next,
          onChanged: (value) => viewModel.setPortions(int.tryParse(value)),
          validator: FormValidators.portions(),
        ),
      ),
      const SizedBox(height: AppDimensions.formBlockGap),

      // Time field
      LabeledField(
        label: context.l10n.recipeTimeMinutes,
        child: TextFormField(
          initialValue: (viewModel.timeMinutes?.toString()).orEmpty(),
          errorBuilder: FieldErrorLine.builder,
          style: AppTextStyles.bodyMedium,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.next,
          onChanged: (value) => viewModel.setTimeMinutes(int.tryParse(value)),
          validator: FormValidators.cookingTime(),
        ),
      ),
      const SizedBox(height: AppDimensions.formBlockGap),

      // Portion scaler — scale ingredients when portions change.
      // Uses immutable original recipe data as base to prevent compounding
      // rounding errors on repeated scaling.
      if (viewModel.portions != null &&
          viewModel.portions! > 0 &&
          widget.recipe.core.portions != null &&
          widget.recipe.core.portions! > 0)
        Padding(
          padding: const EdgeInsets.only(bottom: AppDimensions.formBlockGap),
          child: PortionScaler(
            originalPortions: widget.recipe.core.portions!,
            originalIngredients: widget.recipe.ingredients
                .where((i) => i.trim().isNotEmpty)
                .toList(),
            onPortionChanged: viewModel.scaleIngredientsToPortions,
          ),
        ),

      // Ingredients — sectioned editor (headings + lines, PR #211)
      SectionedIngredientListBuilder(
        label: context.l10n.recipeIngredient,
        rows: viewModel.state.ingredientSectionState.rows,
        lineControllers: viewModel.ingredientControllers,
        headingControllerFor:
            viewModel.state.ingredientSectionState.headingController,
        onLineChanged: viewModel.updateIngredient,
        onAddLine: viewModel.addIngredient,
        onLastLineFilled: viewModel.ensureTrailingIngredientLine,
        onRemoveLine: viewModel.removeIngredient,
        onReorder: viewModel.moveIngredientRow,
        onAddHeading: viewModel.addIngredientHeading,
        onRemoveHeading: viewModel.removeIngredientHeading,
        onMoveLineToSection: viewModel.moveIngredientLineToSection,
        canAddHeading: viewModel.state.ingredientSectionState.canAddHeading,
        headingSubtitleFor: (id) =>
            EmbeddedPartFlow.subtitle(context, viewModel, id),
        headingTrailingFor: (id) => EmbeddedPartFlow.menu(viewModel, id),
        footer: EmbeddedPartFlow.addButton(
          context,
          viewModel,
          showRelatedHint: !suggests && viewModel.originalRecipe != null,
        ),
        headerTrailing: RecipeDictationButton(
          viewModel: viewModel,
          part: RecipeDictationPart.ingredients,
        ),
      ),
      const SizedBox(height: AppDimensions.formBlockGap),

      // Instructions, with step headings (BUT-2518)
      SectionedIngredientListBuilder(
        label: context.l10n.recipeInstruction,
        keyPrefix: 'step_',
        removeLineLabel: context.l10n.commonRemoveLabel(
          context.l10n.recipeInstruction,
        ),
        rows: viewModel.state.instructionSectionState.rows,
        lineControllers: viewModel.instructionControllers,
        headingControllerFor:
            viewModel.state.instructionSectionState.headingController,
        onLineChanged: viewModel.updateInstruction,
        onAddLine: viewModel.addInstruction,
        onLastLineFilled: viewModel.ensureTrailingInstructionLine,
        onRemoveLine: viewModel.removeInstruction,
        onReorder: viewModel.moveInstructionRow,
        onAddHeading: viewModel.addInstructionHeading,
        onRemoveHeading: viewModel.removeInstructionHeading,
        onMoveLineToSection: viewModel.moveInstructionLineToSection,
        canAddHeading: viewModel.state.instructionSectionState.canAddHeading,
        onMergeWithNext: (i) =>
            StepMergeLink.mergeWithUndo(context, viewModel, i),
        headerTrailing: RecipeDictationButton(
          viewModel: viewModel,
          part: RecipeDictationPart.steps,
        ),
      ),
      const SizedBox(height: AppDimensions.formBlockGap),

      // Personal tags selector (select from predefined tags)
      // Users can create new tags via the "Hantera" button
      if (!suggests) ...[
        PersonalTagSelector(
          selectedTagIds: viewModel.tags.where((t) => t.isNotEmpty).toList(),
          onChanged: viewModel.setPersonalTagNames,
          title: context.l10n.recipePersonalTags,
          showManageButton: true,
        ),
        const SizedBox(height: AppDimensions.space8),

        // Auto-generated tags management (allergens, dietary, etc.)
        _buildManageTagsButton(context, viewModel),
        const SizedBox(height: AppDimensions.formBlockGap),

        // Rating field
        LabeledField(
          label: context.l10n.recipeRating,
          child: TextFormField(
            // BUT-1910. The TWIN of the field in `skriv_sjalv_recept_view.dart`.
            // Fixing one without the other leaves the bug on the other screen, and
            // this is the one reached by editing a saved recipe.
            initialValue: viewModel.rating == null
                ? ''
                : formatSwedishDecimal(viewModel.rating!),
            errorBuilder: FieldErrorLine.builder,
            style: AppTextStyles.bodyMedium,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: const [SwedishDecimalInputFormatter()],
            textInputAction: TextInputAction.next,
            onChanged: (value) =>
                viewModel.setRating(parseSwedishDecimal(value)),
            validator: FormValidators.rating(),
          ),
        ),
        const SizedBox(height: AppDimensions.formBlockGap),

        // Source URL field
        StyledInput(
          label: context.l10n.recipeSourceUrl,
          initialValue: viewModel.sourceUrl.orEmpty(),
          hint: context.l10n.recipeSourceUrlHint,
          helperText: viewModel.sourceUrl == context.l10n.recipeSharedFromApp
              ? context.l10n.recipeImportedFromShare
              : context.l10n.recipeSourceUrlHelper,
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

        // BUT-1057: Related recipes section — link/unlink other recipes.
        // Only shown when editing an existing recipe (originalRecipe != null).
        if (viewModel.originalRecipe != null)
          RelatedRecipesEditor(
            currentRecipeId: viewModel.originalRecipe!.id,
            relatedRecipes: viewModel.relatedRecipes,
            onLink: viewModel.linkRelatedRecipe,
            onUnlink: viewModel.unlinkRelatedRecipe,
          ),
      ],
    ];
  }

  Widget _buildManageTagsButton(
    BuildContext context,
    RecipeFormViewModel viewModel,
  ) {
    final hasAutoTags = viewModel.recipe?.tagResult?.tags.isNotEmpty ?? false;

    return ActionButtons.outlinedButton(
      context,
      label: hasAutoTags
          ? context.l10n.recipeManageAllTags
          : context.l10n.recipeAddTags,
      icon: ButleryIcons.tag,
      onPressed: () => _openTagEditor(context, viewModel),
    );
  }

  Future<void> _openTagEditor(
    BuildContext context,
    RecipeFormViewModel viewModel,
  ) async {
    final recipe = viewModel.recipe;
    if (recipe == null) return;

    final result = await TagEditorDialog.show(context, recipe);
    if (result != null) {
      viewModel.setTagOverrides(result);
      if (context.mounted) {
        SnackBarUtils.showSuccess(context, context.l10n.recipeTagsUpdated);
      }
    }
  }

  Future<void> _saveRecipe(BuildContext context) async {
    final currentState = _formKey.currentState;
    if (currentState == null || !currentState.validate()) {
      AppLogger.warning('Form validation failed for recipe save');
      return;
    }

    AppLogger.info('Form validation passed, proceeding with recipe save');
    final viewModel = context.read<RecipeFormViewModel>();
    final typedParts = viewModel.suggestsChange
        ? const <TypedPartDraft>[]
        : viewModel.typedPartDrafts();
    final savedRecipe = await viewModel.saveRecipe();

    if (context.mounted && savedRecipe != null && typedParts.isNotEmpty) {
      await SavePartAsOwnPrompt.ask(
        context,
        viewModel,
        savedRecipe,
        typedParts,
      );
    }

    if (context.mounted) {
      if (savedRecipe != null && viewModel.suggestsChange) {
        // Q6-08 = A: nothing was written to the recipe, so recipe detail has
        // nothing to refresh; its suggestion line now shows the pending one.
        // Q6-12 = B: when it replaced the waiting one, the member is told.
        SnackBarUtils.showSuccess(
          context,
          viewModel.lastSuggestionReplaced
              ? context.l10n.recipeSuggestionReplaced
              : context.l10n.recipeSuggestionSent,
        );
        Navigator.pop(context);
      } else if (savedRecipe != null) {
        final collaborativeViewModel = context
            .read<CollaborativeStatusViewModel>();
        collaborativeViewModel.invalidateRecipeStatus(widget.recipe.id);

        SnackBarUtils.showSuccess(context, context.l10n.recipeChangesSaved);
        Navigator.pop(context, true);
      } else {
        // A failure stays until tapped; a second one replaces it.
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        // P5-U12: the view stays open with the edits, and says so
        // (content-style-guide.md:90-93). A cause that trying again cannot
        // fix is named and gets Stäng; otherwise Försök igen saves again.
        // The kind comes from the view model, never from the error text.
        final l10n = context.l10n;
        final failure = viewModel.lastSaveFailure;
        SnackBarUtils.showFailure(
          context,
          what: switch (failure) {
            RecipeSaveFailure.incomplete => l10n.recipeSaveIncomplete,
            RecipeSaveFailure.noPermission => l10n.recipeSaveNoPermission,
            _ when viewModel.suggestsChange => l10n.recipeSuggestionSendFailed,
            _ => l10n.recipeSaveFailed,
          },
          preserved: l10n.errorPreservedRecipeEdits,
          action: _canRetry(failure)
              ? FailureAction.retry(() => _saveRecipe(context))
              : null,
        );
      }
    }
  }

  /// Försök igen only where trying again can help: not for an incomplete
  /// recipe, a missing permission or nothing to copy.
  static bool _canRetry(RecipeSaveFailure? failure) =>
      failure == null || failure == RecipeSaveFailure.failed;

  /// Fork recipe functionality for collaborative editing (inlined from edit_recipe_actions.dart)
  Future<void> _forkRecipe(BuildContext context) async {
    final currentState = _formKey.currentState;
    if (currentState == null || !currentState.validate()) {
      AppLogger.warning('Form validation failed for recipe fork');
      return;
    }

    AppLogger.info('Form validation passed, proceeding with recipe fork');
    final viewModel = context.read<RecipeFormViewModel>();
    final forkedRecipe = await viewModel.forkRecipe();

    if (context.mounted) {
      if (forkedRecipe != null) {
        SnackBarUtils.showSuccess(context, context.l10n.recipeCopySaved);
        Navigator.pop(context, true);
      } else {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        // P5-U12: as for a save; Försök igen saves the copy again.
        final failure = viewModel.lastSaveFailure;
        SnackBarUtils.showFailure(
          context,
          what: context.l10n.recipeCopySaveFailed,
          preserved: context.l10n.errorPreservedRecipeEdits,
          action: _canRetry(failure)
              ? FailureAction.retry(() => _forkRecipe(context))
              : null,
        );
      }
    }
  }

  /// P6-U05
  ///
  /// Nothing unsaved: the editor closes and a snackbar says why, with Stäng
  /// (content-style-guide.md:96-97). Unsaved edits: a dialog that cannot be
  /// dismissed says why and offers them as the user's own copy, or to discard
  /// them by name; either way the editor then closes. The copy goes to the
  /// user's own library ([RecipeFormViewModel.forkRecipe]); nothing is written
  /// to the shared recipe, whose saves the permission manager now refuses. A
  /// failed copy says so, keeps the edits, and asks again.
  Future<void> _onEditAccessLost(RecipeFormViewModel viewModel) async {
    final l10n = context.l10n;
    // A sheet, picker or dialog the user had opened from the editor edits
    // something that can no longer be saved. Close it first, so the notice is
    // over the editor and every pop below closes the editor, not that route.
    final editorRoute = ModalRoute.of(context);
    if (editorRoute != null && !editorRoute.isCurrent) {
      Navigator.of(context).popUntil((route) => route == editorRoute);
    }
    if (!viewModel.hasUnsavedChanges) {
      // Shown before the pop: the app's messenger carries the snackbar to the
      // screen underneath.
      SnackBarUtils.showFailure(context, what: l10n.roleLoweredRecipeClosed);
      Navigator.of(context).pop();
      return;
    }
    while (mounted) {
      final keepCopy = await _showRoleLoweredDialog(context);
      if (!mounted) return;
      if (keepCopy != true) {
        Navigator.of(context).pop();
        return;
      }
      final copy = await viewModel.forkRecipe();
      if (!mounted) return;
      if (copy != null) {
        SnackBarUtils.showSuccess(context, l10n.recipeCopySaved);
        Navigator.of(context).pop(true);
        return;
      }
      SnackBarUtils.showFailure(
        context,
        what: l10n.recipeCopySaveFailed,
        preserved: l10n.errorPreservedRecipeEdits,
      );
    }
  }

  /// True keeps the edits as a copy, false discards them. It cannot be
  /// dismissed any other way: the choice is what closes the editor.
  Future<bool?> _showRoleLoweredDialog(BuildContext context) {
    return showButleryDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => PopScope(
        canPop: false,
        child: ButleryDialog(
          title: context.l10n.roleLoweredRecipeTitle,
          message: context.l10n.roleLoweredRecipeBody,
          actions: [
            KeyedSubtree(
              key: const ValueKey('role-lowered-discard'),
              child: ActionButtons.secondaryButton(
                context,
                label: context.l10n.roleLoweredDiscard,
                onPressed: () => Navigator.of(context).pop(false),
              ),
            ),
            KeyedSubtree(
              key: const ValueKey('role-lowered-save-copy'),
              child: ActionButtons.primaryButton(
                context,
                label: context.l10n.roleLoweredSaveCopy,
                onPressed: () => Navigator.of(context).pop(true),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    AppLogger.debug('EditRecipeView disposed');
    super.dispose();
  }
}
