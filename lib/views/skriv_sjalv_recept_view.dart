// lib/views/skriv_sjalv_recept_view.dart

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:butlery/widgets/recipe/recipe_form/missing_part_banners.dart';
import 'package:butlery/core/utils/reduced_motion.dart';
import 'package:butlery/theme/app_motion.dart';
import 'package:butlery/views/skriv_sjalv_recept/unread_lines_dialog.dart';
import 'package:butlery/widgets/import/import_original_panel.dart';
import 'package:butlery/widgets/import/import_review_summary.dart';
import 'package:butlery/widgets/common/navigation/underline_tabs.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/menus/butlery_menu.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_save_blocker.dart';
import 'package:butlery/widgets/recipe/recipe_form/recipe_dictation_button.dart';
import 'package:butlery/widgets/recipe/recipe_form/recipe_image_removal.dart';
import 'package:butlery/widgets/recipe/recipe_form/save_blocked_hint.dart';
import 'package:butlery/widgets/recipe/recipe_form/step_merge_link.dart';
import 'package:butlery/core/responsive/breakpoints.dart';
import 'package:butlery/widgets/common/layout/butlery_page.dart';
import 'package:butlery/widgets/common/buttons/hero_button.dart';
import 'package:provider/provider.dart';
import 'package:butlery/widgets/recipe/recipe_form/draft_save_indicator.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/viewmodels/recipe_form_viewmodel.dart';
import 'package:butlery/widgets/common/first_recipe_celebration_overlay.dart';
import 'package:butlery/widgets/common/state_widget.dart';
import 'package:butlery/widgets/image/universal_image_manager.dart';
import 'package:butlery/core/validators/form_validators.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/core/utils/swedish_decimal_input.dart';
import 'package:butlery/services/upload/upload_models.dart';
import 'package:butlery/widgets/recipe/unsaved_changes_dialog.dart';

import 'package:butlery/widgets/common/input/styled_input.dart';
import 'package:butlery/widgets/common/layout/layout_containers.dart';
import 'package:butlery/views/recipe_detail/recipe_save_navigation.dart';
import 'package:butlery/widgets/recipe/recipe_draft_recovery_handler.dart';
import 'package:butlery/widgets/recipe/recipe_image_picker.dart';
import 'package:butlery/widgets/recipe/recipe_image_permission_notice.dart';
import 'package:butlery/widgets/recipe/recipe_form/sectioned_ingredient_list_builder.dart';
import 'package:butlery/widgets/recipe/recipe_form/embedded_part_sheets.dart';
import 'package:butlery/widgets/recipe/recipe_form/related_from_import_banners.dart';
import 'package:butlery/widgets/recipe/recipe_form/save_part_as_own_prompt.dart';
import 'package:butlery/widgets/tagging/personal_tag_selector.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/keyboard/keyboard_submittable_form.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/widgets/common/feedback/inline_warning.dart';

class SkrivSjalvReceptView extends StatelessWidget {
  final Recipe? initialRecipe;
  final bool isTemplate;

  /// The import found no ingredient lines; the form explains the empty list.
  final bool importedWithoutIngredients;

  /// Sides and variants the import named; offered as links to own recipes.
  final List<String> relatedRecipeNames;

  /// After a successful save, navigate to the new recipe's detail page (default)
  /// so the user sees what they created. Onboarding passes false to keep its own
  /// flow — see [RecipeSaveNavigation].
  final bool navigateToDetailOnSave;

  const SkrivSjalvReceptView({
    super.key,
    this.initialRecipe,
    this.isTemplate = false,
    this.importedWithoutIngredients = false,
    this.relatedRecipeNames = const [],
    this.navigateToDetailOnSave = true,
  });

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => RecipeFormViewModel(
        recipeService: ServiceLocator.get(),
        initialRecipe: initialRecipe,
        isTemplate: isTemplate,
        relatedNames: relatedRecipeNames,
      ),
      child: _SkrivSjalvReceptViewContent(
        navigateToDetailOnSave: navigateToDetailOnSave,
        importedWithoutIngredients: importedWithoutIngredients,
      ),
    );
  }
}

class _SkrivSjalvReceptViewContent extends StatefulWidget {
  const _SkrivSjalvReceptViewContent({
    required this.navigateToDetailOnSave,
    required this.importedWithoutIngredients,
  });

  final bool navigateToDetailOnSave;
  final bool importedWithoutIngredients;

  @override
  State<_SkrivSjalvReceptViewContent> createState() =>
      _SkrivSjalvReceptViewContentState();
}

class _SkrivSjalvReceptViewContentState
    extends State<_SkrivSjalvReceptViewContent> {
  final _formKey = GlobalKey<FormState>();
  final _ingredientsKey = GlobalKey();

  // CRITICAL FIX: Track save operation to prevent navigation race conditions
  bool _isSaving = false;

  // Spara is never locked; a tap on an unfinished recipe lists what is missing.
  bool _triedIncompleteSave = false;
  bool _showOriginal = false;

  bool _hasOriginal(RecipeFormViewModel viewModel) =>
      viewModel.isImportReview &&
      (viewModel.originalSourceText?.trim().isNotEmpty ?? false);

  // Enhanced upload notification system
  StreamSubscription<UploadNotificationEvent>? _uploadNotificationSubscription;

  // CRITICAL FIX: Store TextEditingControllers in State to prevent text scrambling
  // Creating new controllers on every build causes cursor position to reset to 0
  TextEditingController? _titleController;
  TextEditingController? _descriptionController;
  TextEditingController? _portionsController;
  TextEditingController? _timeMinutesController;
  TextEditingController? _ratingController;
  TextEditingController? _sourceUrlController;
  bool _controllersInitialized = false;
  int _syncedRestoreRevision = 0;

  @override
  void initState() {
    super.initState();
    _setupUploadNotifications();

    // Check for draft recovery after widget build
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (mounted) {
        await RecipeDraftRecoveryHandler.checkAndShowDraftRecovery(context);
      }
    });
  }

  /// Initialize text controllers with ViewModel values (called once on first build)
  void _initializeControllersIfNeeded(RecipeFormViewModel viewModel) {
    if (_controllersInitialized) return;

    _titleController = TextEditingController(text: viewModel.title);
    _descriptionController = TextEditingController(text: viewModel.description);
    _portionsController = TextEditingController(
      text: (viewModel.portions?.toString()).orEmpty(),
    );
    _timeMinutesController = TextEditingController(
      text: (viewModel.timeMinutes?.toString()).orEmpty(),
    );
    _ratingController = TextEditingController(
      // BUT-1910: `toString()` seeds "4.5" with a PERIOD, which is the same
      // cross-screen inconsistency `PantryItem.formattedQuantity` was changed
      // to remove. Harmless to the stored value — an untouched field never
      // re-enters `onChanged` — but the user reads it.
      text: viewModel.rating == null
          ? ''
          : formatSwedishDecimal(viewModel.rating!),
    );
    _sourceUrlController = TextEditingController(
      text: viewModel.sourceUrl.orEmpty(),
    );
    _controllersInitialized = true;
  }

  // A restored draft changes the view model behind the controllers' backs;
  // without this the fields look empty while the form is valid.
  void _resyncControllersAfterRestore(RecipeFormViewModel viewModel) {
    if (_syncedRestoreRevision == viewModel.restoreRevision) return;
    _syncedRestoreRevision = viewModel.restoreRevision;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _titleController?.text = viewModel.title;
      _descriptionController?.text = viewModel.description;
      _portionsController?.text = (viewModel.portions?.toString()).orEmpty();
      _timeMinutesController?.text = (viewModel.timeMinutes?.toString())
          .orEmpty();
      _ratingController?.text = viewModel.rating == null
          ? ''
          : formatSwedishDecimal(viewModel.rating!);
      _sourceUrlController?.text = viewModel.sourceUrl.orEmpty();
    });
  }

  /// Setup upload notification listener for background events
  void _setupUploadNotifications() {
    _uploadNotificationSubscription = RecipeFormViewModel
        .uploadNotificationStream
        .listen(
          (event) {
            if (!mounted) return;

            _handleUploadNotification(event);
          },
          onError: (error) {
            AppLogger.error(
              '🔔 NOTIFICATION: Error in upload notification stream: $error',
            );
          },
        );
  }

  /// Handle upload notification events with appropriate UI feedback
  void _handleUploadNotification(UploadNotificationEvent event) {
    AppLogger.info(
      '🔔 NOTIFICATION: Received ${event.trigger.name}: ${event.message}',
    );

    // Show snackbar notification based on priority
    switch (event.priority) {
      case NotificationPriority.critical:
      case NotificationPriority.high:
        SnackBarUtils.showFailure(context, what: event.message);
        break;
      case NotificationPriority.medium:
        SnackBarUtils.showSuccess(context, event.message);
        break;
      case NotificationPriority.low:
        // For low priority, only show if it's a completion or success event
        if (event.trigger == UploadNotificationTrigger.allCompleted ||
            event.trigger == UploadNotificationTrigger.retrySuccess) {
          SnackBarUtils.showSuccess(context, event.message);
        }
        break;
    }
  }

  Future<void> _onSavePressed() async {
    final viewModel = context.read<RecipeFormViewModel>();
    if (_showOriginal) {
      // A save problem is shown on the form, so the form comes back first.
      setState(() => _showOriginal = false);
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
    }
    if (!viewModel.isValid) {
      setState(() => _triedIncompleteSave = true);
      final fieldsOk = _formKey.currentState?.validate() ?? false;
      final target =
          fieldsOk &&
              viewModel.saveBlockers.firstOrNull ==
                  RecipeSaveBlocker.ingredients
          ? _ingredientsKey.currentContext
          : null;
      if (target != null && target.mounted) {
        await Scrollable.ensureVisible(
          target,
          duration: AppMotion.micro.respectingMotion(context),
          alignment: 0.1,
        );
      }
      return;
    }
    await _saveAfterUnreadCheck();
  }

  Future<void> _saveAfterUnreadCheck() async {
    final unread = context
        .read<RecipeFormViewModel>()
        .unreadIngredientLinesLeft;
    if (unread > 0) {
      final saveAnyway = await confirmSaveWithUnreadLines(context, unread);
      if (!mounted) return;
      if (!saveAnyway) {
        final ingredientsContext = _ingredientsKey.currentContext;
        // The list is lazy, so the section may not be built; closing is enough.
        if (ingredientsContext != null && ingredientsContext.mounted) {
          await Scrollable.ensureVisible(
            ingredientsContext,
            duration: AppMotion.micro.respectingMotion(context),
            alignment: 0.1,
          );
        }
        return;
      }
    }
    await _saveRecipe();
  }

  Future<void> _saveRecipe() async {
    // CRITICAL FIX: Prevent multiple simultaneous save operations
    if (_isSaving) {
      AppLogger.warning('Save already in progress, ignoring duplicate request');
      return;
    }

    // CRITICAL FIX: Safe form validation to prevent null pointer crashes
    final currentState = _formKey.currentState;
    if (currentState == null || !currentState.validate()) return;

    // CRITICAL FIX: Set saving state to prevent navigation race conditions
    setState(() {
      _isSaving = true;
    });

    try {
      final viewModel = context.read<RecipeFormViewModel>();
      final typedParts = viewModel.typedPartDrafts();
      final savedRecipe = await viewModel.saveRecipe();

      if (mounted) {
        if (savedRecipe != null) {
          if (viewModel.isFirstRecipe) {
            await FirstRecipeCelebrationOverlay.show(
              context,
              recipeTitle: savedRecipe.title,
            );
          } else {
            final tagResult = savedRecipe.tagResult;

            if (tagResult != null && tagResult.hasFailed) {
              SnackBarUtils.showWarning(
                context,
                context.l10n.recipeSavedTaggingFailed,
              );
            } else if (tagResult != null && tagResult.tags.isNotEmpty) {
              final coverage = (tagResult.coverage * 100).toInt();
              SnackBarUtils.showSuccess(
                context,
                context.l10n.recipeSavedWithTags(
                  tagResult.tags.length,
                  coverage,
                ),
              );
            } else {
              SnackBarUtils.showSuccess(context, context.l10n.recipeSaved);
            }
          }
          if (mounted && typedParts.isNotEmpty) {
            await SavePartAsOwnPrompt.ask(
              context,
              viewModel,
              savedRecipe,
              typedParts,
            );
          }
          if (mounted) {
            RecipeSaveNavigation.afterSuccessfulSave(
              context,
              savedRecipe,
              navigateToDetail: widget.navigateToDetailOnSave,
            );
          }
        } else {
          // After in-helper retries are exhausted (`withRetry` in the
          // recipe-save path), surface "Försök igen" so the user can try again
          // without re-typing the form. The form stays on screen with what
          // the user wrote, so the failure says so (content-style-guide.md:92).
          SnackBarUtils.showFailure(
            context,
            what: viewModel.error ?? context.l10n.recipeCouldNotSave,
            preserved: context.l10n.errorPreservedForm,
            action: FailureAction.retry(_saveRecipe),
          );
        }
      }
    } finally {
      // CRITICAL FIX: Always clear saving state, even on error
      if (mounted) {
        setState(() {
          _isSaving = false;
        });
      }
    }
  }

  // Image picker - delegated to RecipeImagePicker
  Future<void> _pickImage(RecipeFormViewModel viewModel) async {
    await RecipeImagePicker.showAndPick(context: context, viewModel: viewModel);
  }

  // Helper method to check if there are unsaved changes
  bool _hasUnsavedChanges(RecipeFormViewModel viewModel) {
    // Consider form as having unsaved changes if any field has content
    // IMMEDIATE FIX: Safe null checking to prevent crashes
    return viewModel.title.isNotEmpty ||
        viewModel.description.isNotEmpty ||
        viewModel.ingredients.any(
          (ingredient) => ingredient.trim().isNotEmpty,
        ) ||
        viewModel.instructions.any(
          (instruction) => instruction.trim().isNotEmpty,
        ) ||
        viewModel.tags.any((tag) => tag.trim().isNotEmpty) ||
        viewModel.imageUrls.isNotEmpty ||
        (viewModel.portions ?? 0) > 0 ||
        (viewModel.timeMinutes ?? 0) > 0 ||
        (viewModel.rating ?? 0) > 0 ||
        (viewModel.sourceUrl?.isNotEmpty ?? false);
  }

  @override
  Widget build(BuildContext context) {
    final viewModel = context.watch<RecipeFormViewModel>();
    // BUT-1845: read the stored meal type ONCE per build; the dropdown's items
    // and its selected value must both come from this.
    final mealTypeOptions = RecipeFormViewModel.mealTypeOptions(
      viewModel.mealType,
    );

    // CRITICAL FIX: Initialize controllers once on first build
    _initializeControllersIfNeeded(viewModel);
    _resyncControllersAfterRestore(viewModel);
    if (viewModel.isValid) _triedIncompleteSave = false;

    return PopScope(
      canPop:
          !_isSaving &&
          !viewModel
              .isSaving, // CRITICAL FIX: Prevent navigation during save operations (check both states)
      onPopInvokedWithResult: (bool didPop, Object? result) async {
        if (!didPop) {
          // CRITICAL FIX: Block navigation if save is in progress (check both states)
          if (_isSaving || viewModel.isSaving) {
            if (context.mounted) {
              SnackBarUtils.showWarning(
                context,
                context.l10n.recipeWaitWhileSaving,
              );
            }
            return;
          }

          if (_hasUnsavedChanges(viewModel)) {
            final shouldPop = await showUnsavedChangesDialog(context) ?? false;

            // CRITICAL FIX: Re-check save state after dialog to prevent race conditions
            if (shouldPop &&
                context.mounted &&
                !_isSaving &&
                !viewModel.isSaving) {
              Navigator.of(context).pop();
            } else if (shouldPop && (_isSaving || viewModel.isSaving)) {
              // Show warning if save started during dialog
              if (context.mounted) {
                SnackBarUtils.showWarning(
                  context,
                  context.l10n.recipeSaveStartedDuringDialog,
                );
              }
            }
          } else {
            Navigator.of(context).pop();
          }
        }
      },
      child: ButleryPage.undersida(
        // `isEditing` (a stored recipe is loaded), not `isEditMode`, which is
        // the edit permission and is true for a new recipe too.
        title: viewModel.isImportReview
            ? context.l10n.importReviewTitle
            : viewModel.isEditing
            ? context.l10n.recipeEdit
            : context.l10n.recipeWriteNew,
        backTo: viewModel.isEditing ? null : context.l10n.addRecipeTitle,
        showTabBar: false,
        width: PageWidth.text,
        actions: [
          DraftSaveIndicator(
            isSaving: viewModel.isAutoSaving,
            hasRecentSave: viewModel.hasRecentAutoSave,
            hasFailed: viewModel.hasAutoSaveFailed,
            failurePeriod: viewModel.autoSaveFailurePeriod,
          ),
        ],
        // iOS has no key to put the keyboard away, and it covers Spara in
        // the bottom bar: a tap outside a field or a drag of the list does.
        body: GestureDetector(
          behavior: HitTestBehavior.translucent,
          excludeFromSemantics: true,
          onTap: () => FocusScope.of(context).unfocus(),
          child: Stack(
            children: [
              Padding(
                padding: AppDimensions.responsiveContentPadding(context),
                child: KeyboardSubmittableForm(
                  formKey: _formKey,
                  onSubmit: () {
                    if (_isSaving || viewModel.isSaving) return;
                    _onSavePressed();
                  },
                  // BUT-701: scope keyboard tab-order to this form so Tab
                  // walks the fields in visual order. No visual change.
                  child: FocusTraversalGroup(
                    child: ListView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      children: [
                        MissingPartBanners(viewModel: viewModel),
                        RelatedFromImportBanners(viewModel: viewModel),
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
                        if (_hasOriginal(viewModel))
                          UnderlineTabs<bool>(
                            key: const ValueKey('importReviewTabs'),
                            values: const [false, true],
                            labelOf: (original) => original
                                ? context.l10n.importTabOriginal
                                : context.l10n.importTabRecipe,
                            selected: _showOriginal,
                            onChanged: (v) => setState(() => _showOriginal = v),
                          ),
                        if (_hasOriginal(viewModel) && _showOriginal)
                          ImportOriginalPanel(
                            sourceText: viewModel.originalSourceText!,
                            uncertainLines: viewModel.uncertainSourceLines,
                          ),
                        // Offstage, not removed.
                        Offstage(
                          offstage: _hasOriginal(viewModel) && _showOriginal,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              // BUT-1845: options and value must come from ONE read of the
                              // stored value — the dropdown's constructor assert re-checks the
                              // match on every build.
                              ButleryDropdown<String>(
                                label: context.l10n.recipeMealType,
                                semanticLabel: context.l10n.recipeMealType,
                                value: mealTypeOptions.selected,
                                options: [
                                  for (final mt in mealTypeOptions.values)
                                    ButleryDropdownOption<String>(
                                      value: mt,
                                      label: mt,
                                    ),
                                ],
                                onChanged: viewModel.setMealType,
                              ),
                              const SizedBox(
                                height: AppDimensions.formBlockGap,
                              ),

                              // Bildhantering med UniversalImageManager
                              UniversalImageManager.recipeEdit(
                                imageUrls: viewModel.imageUrls,
                                onRemoveImage: (index) =>
                                    removeRecipeImageWithUndo(
                                      context,
                                      viewModel,
                                      index,
                                    ),
                                onReorder: viewModel.reorderImages,
                                onSetPrimary: (index) {
                                  AppLogger.debug(
                                    '🌟 RECIPE_VIEW: onSetPrimary called with index $index, imageUrls length: ${viewModel.imageUrls.length}',
                                  );
                                  if (index < viewModel.imageUrls.length) {
                                    final imageUrl = viewModel.imageUrls[index];
                                    AppLogger.debug(
                                      '🌟 RECIPE_VIEW: Setting primary image to: $imageUrl',
                                    );
                                    viewModel.setPrimaryImage(imageUrl);
                                  } else {
                                    AppLogger.warning(
                                      '⚠️ RECIPE_VIEW: Index $index out of bounds for imageUrls (length: ${viewModel.imageUrls.length})',
                                    );
                                  }
                                },
                                userId:
                                    ServiceLocator.get<PermissionService>()
                                        .currentUserId ??
                                    '',
                                onPickImage: () => _pickImage(viewModel),
                                maxImages: 5,
                                isLoading: viewModel
                                    .isUploadingImage, // Add loading indicator
                                // Enhanced Upload Progress Parameters
                                uploadStatuses: viewModel.imageUploadStatuses,
                                onRetryUpload: viewModel.retryImageUpload,
                                onCancelUpload: (pathOrUrl) async {
                                  // BUT-932: wrap remove with undo SnackBar. The
                                  // VM defers Storage deletion until save, so undo
                                  // restores the image without re-uploading.
                                  await viewModel.cancelImageUpload(pathOrUrl);
                                  if (!context.mounted) return;
                                  if (!viewModel.hasPendingImageDeletion) {
                                    return;
                                  }
                                  SnackBarUtils.showUndo(
                                    context,
                                    context.l10n.imageRemovedUndoMessage,
                                    onUndo: viewModel.restoreLastImageDeletion,
                                  );
                                },
                                uploadQueueStatus:
                                    viewModel.uploadQueueStatusText,
                                // Bulk Upload Management Parameters
                                uploadManagementSummary:
                                    viewModel.uploadManagementSummary,
                                onRetryAllFailed:
                                    viewModel.retryAllFailedUploads,
                                onCancelAllActive:
                                    viewModel.cancelAllActiveUploads,
                                onClearAllFailed:
                                    viewModel.clearAllFailedUploads,
                              ),
                              RecipeImagePermissionNotice(viewModel: viewModel),
                              const SizedBox(
                                height: AppDimensions.formBlockGap,
                              ),

                              // Titel
                              StyledInput(
                                controller: _titleController,
                                label: context.l10n.recipeTitle,
                                textInputAction: TextInputAction.next,
                                onChanged: viewModel.setTitle,
                                showWarning: viewModel.fieldsNeedingImprovement
                                    .contains('title'),
                                validator: FormValidators.combine([
                                  FormValidators.required(
                                    context.l10n.recipeTitle,
                                  ),
                                  FormValidators.minLength(
                                    3,
                                    context.l10n.recipeTitle,
                                  ),
                                  FormValidators.maxLength(
                                    100,
                                    context.l10n.recipeTitle,
                                  ),
                                  // BUT-517: block profanity at validator level
                                  // (BEFORE the API call).
                                  FormValidators.contentFilter(
                                    context.l10n.recipeTitle,
                                  ),
                                ]),
                              ),
                              const SizedBox(
                                height: AppDimensions.formBlockGap,
                              ),

                              // Beskrivning
                              StyledInput(
                                controller: _descriptionController,
                                label: context.l10n.recipeDescriptionOptional,
                                maxLines: 2,
                                minLines: 2,
                                textInputAction: TextInputAction.next,
                                onChanged: viewModel.setDescription,
                                validator: FormValidators.combine([
                                  FormValidators.maxLength(
                                    500,
                                    context.l10n.recipeDescription,
                                  ),
                                  // BUT-517
                                  FormValidators.contentFilter(
                                    context.l10n.recipeDescription,
                                  ),
                                ]),
                              ),
                              const SizedBox(
                                height: AppDimensions.formBlockGap,
                              ),

                              // Portioner och tid
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: StyledInput(
                                      controller: _portionsController,
                                      label: context.l10n.recipePortions,
                                      keyboardType: TextInputType.number,
                                      textInputAction: TextInputAction.next,
                                      onChanged: (value) =>
                                          viewModel.setPortions(
                                            int.tryParse(value),
                                          ),
                                      showWarning: viewModel
                                          .fieldsNeedingImprovement
                                          .contains('portions'),
                                      validator: FormValidators.portions(),
                                    ),
                                  ),
                                  const SizedBox(width: AppDimensions.space12),
                                  Expanded(
                                    child: StyledInput(
                                      controller: _timeMinutesController,
                                      label: context.l10n.recipeTimeMinutes,
                                      keyboardType: TextInputType.number,
                                      textInputAction: TextInputAction.next,
                                      onChanged: (value) =>
                                          viewModel.setTimeMinutes(
                                            int.tryParse(value),
                                          ),
                                      showWarning: viewModel
                                          .fieldsNeedingImprovement
                                          .contains('totalTime'),
                                      validator: FormValidators.cookingTime(),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(
                                height: AppDimensions.formBlockGap,
                              ),

                              // Explains the empty list and the greyed-out save
                              // button; gone as soon as one ingredient exists.
                              if (widget.importedWithoutIngredients &&
                                  !viewModel.ingredients.any(
                                    (i) => i.trim().isNotEmpty,
                                  )) ...[
                                InlineWarning(
                                  key: const ValueKey(
                                    'importNoIngredientsNotice',
                                  ),
                                  icon: ButleryIcons.info,
                                  color: context.modeColors.info,
                                  text: context
                                      .l10n
                                      .recipeImportNoIngredientsNotice,
                                ),
                                const SizedBox(height: AppDimensions.space8),
                              ],

                              // Ingredienser — sectioned editor (PR #211)
                              KeyedSubtree(
                                key: _ingredientsKey,
                                child: SectionedIngredientListBuilder(
                                  label: context.l10n.recipeIngredient,
                                  rows: viewModel
                                      .state
                                      .ingredientSectionState
                                      .rows,
                                  lineControllers:
                                      viewModel.ingredientControllers,
                                  headingControllerFor: viewModel
                                      .state
                                      .ingredientSectionState
                                      .headingController,
                                  onLineChanged: viewModel.updateIngredient,
                                  onAddLine: viewModel.addIngredient,
                                  onLastLineFilled:
                                      viewModel.ensureTrailingIngredientLine,
                                  onRemoveLine: viewModel.removeIngredient,
                                  onReorder: viewModel.moveIngredientRow,
                                  onAddHeading: viewModel.addIngredientHeading,
                                  onRemoveHeading:
                                      viewModel.removeIngredientHeading,
                                  onMoveLineToSection:
                                      viewModel.moveIngredientLineToSection,
                                  canAddHeading: viewModel
                                      .state
                                      .ingredientSectionState
                                      .canAddHeading,
                                  headingSubtitleFor: (id) =>
                                      EmbeddedPartFlow.subtitle(
                                        context,
                                        viewModel,
                                        id,
                                      ),
                                  headingTrailingFor: (id) =>
                                      EmbeddedPartFlow.menu(viewModel, id),
                                  footer: EmbeddedPartFlow.addButton(
                                    context,
                                    viewModel,
                                  ),
                                  headerTrailing: RecipeDictationButton(
                                    viewModel: viewModel,
                                    part: RecipeDictationPart.ingredients,
                                  ),
                                ),
                              ),

                              const SizedBox(
                                height: AppDimensions.formBlockGap,
                              ),

                              // Instruktioner, with step headings (BUT-2518)
                              SectionedIngredientListBuilder(
                                title: context.l10n.recipeMethodHeading,
                                label: context.l10n.recipeInstruction,
                                keyPrefix: 'step_',
                                removeLineLabel: context.l10n.commonRemoveLabel(
                                  context.l10n.recipeInstruction,
                                ),
                                rows: viewModel
                                    .state
                                    .instructionSectionState
                                    .rows,
                                lineControllers:
                                    viewModel.instructionControllers,
                                headingControllerFor: viewModel
                                    .state
                                    .instructionSectionState
                                    .headingController,
                                onLineChanged: viewModel.updateInstruction,
                                onAddLine: viewModel.addInstruction,
                                // No auto-grow here: a new empty step popping in
                                // mid-type was jarring; "+ Lägg till" adds one.
                                onLastLineFilled: () {},
                                onRemoveLine: viewModel.removeInstruction,
                                onReorder: viewModel.moveInstructionRow,
                                onAddHeading: viewModel.addInstructionHeading,
                                onRemoveHeading:
                                    viewModel.removeInstructionHeading,
                                onMoveLineToSection:
                                    viewModel.moveInstructionLineToSection,
                                canAddHeading: viewModel
                                    .state
                                    .instructionSectionState
                                    .canAddHeading,
                                onMergeWithNext: (i) =>
                                    StepMergeLink.mergeWithUndo(
                                      context,
                                      viewModel,
                                      i,
                                    ),
                                headerTrailing: RecipeDictationButton(
                                  viewModel: viewModel,
                                  part: RecipeDictationPart.steps,
                                ),
                              ),
                              const SizedBox(
                                height: AppDimensions.formBlockGap,
                              ),

                              // Personal tags selector
                              PersonalTagSelector(
                                selectedTagIds: viewModel.tags
                                    .where((t) => t.isNotEmpty)
                                    .toList(),
                                onChanged: viewModel.setPersonalTagNames,
                                title: context.l10n.recipePersonalTags,
                                showManageButton: true,
                              ),
                              const SizedBox(
                                height: AppDimensions.formBlockGap,
                              ),

                              // Betyg
                              StyledInput(
                                controller: _ratingController,
                                label: context.l10n.recipeRating,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                inputFormatters: const [
                                  SwedishDecimalInputFormatter(),
                                ],
                                textInputAction: TextInputAction.next,
                                // BUT-1910: `double.tryParse` returns null on a
                                // comma, so "8,5" set no rating at all and said
                                // nothing. The validator was never the problem —
                                // `FormValidators.rating()` does its own
                                // comma-aware parse, so the field looked valid
                                // while the value was silently dropped.
                                onChanged: (value) => viewModel.setRating(
                                  parseSwedishDecimal(value),
                                ),
                                validator: FormValidators.rating(),
                              ),
                              const SizedBox(
                                height: AppDimensions.formBlockGap,
                              ),

                              // Source URL field
                              StyledInput(
                                controller: _sourceUrlController,
                                label: context.l10n.recipeSourceUrl,
                                hint: context.l10n.recipeSourceUrlHint,
                                helperText:
                                    viewModel.sourceUrl ==
                                        context.l10n.recipeSharedFromApp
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
                              const SizedBox(
                                height: AppDimensions.formBlockGap,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              // CRITICAL FIX: Loading overlay for both local and ViewModel saving states
              // ✅ RESPONSIVE: Constrained loading overlay
              if (_isSaving || viewModel.isSaving)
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
                        message: context.l10n.recipeSaving,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        bottomNavigationBar: BottomActionContainer(
          // BUT-403: `btn-save-recipe` identifier for browser a11y tree.
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_triedIncompleteSave &&
                  !viewModel.isValid &&
                  viewModel.saveBlockers.isNotEmpty)
                SaveBlockedHint(blockers: viewModel.saveBlockers),
              Semantics(
                identifier: 'btn-save-recipe',
                child: SizedBox(
                  key: const ValueKey('test-skriv-sjalv-save'),
                  // The view's one primary action. Busy keeps the name and draws
                  // the plate line.
                  width: double.infinity,
                  child: FormButton(
                    label: context.l10n.recipeSave,
                    busy: _isSaving || viewModel.isSaving,
                    onPressed: _onSavePressed,
                  ),
                ),
              ),
              if (viewModel.isImportReview)
                Padding(
                  padding: const EdgeInsets.only(top: AppDimensions.space8),
                  child: ButleryTextButton(
                    key: const ValueKey('importReviewDiscard'),
                    label: context.l10n.importReviewDiscard,
                    tone: ButleryTextButtonTone.link,
                    expanded: true,
                    onPressed: (_isSaving || viewModel.isSaving)
                        ? null
                        : () async {
                            final navigator = Navigator.of(context);
                            await viewModel.discardCurrentDraft();
                            if (mounted) navigator.pop();
                          },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  static String? _hostOf(String? url) {
    final host = url == null ? null : Uri.tryParse(url.trim())?.host;
    if (host == null || host.isEmpty) return null;
    return host.startsWith('www.') ? host.substring(4) : host;
  }

  @override
  void dispose() {
    // Cancel upload notification subscription to prevent memory leaks
    _uploadNotificationSubscription?.cancel();

    // CRITICAL FIX: Dispose text controllers to prevent memory leaks
    _titleController?.dispose();
    _descriptionController?.dispose();
    _portionsController?.dispose();
    _timeMinutesController?.dispose();
    _ratingController?.dispose();
    _sourceUrlController?.dispose();

    AppLogger.debug(
      'SkrivSjalvReceptView disposed - notification subscription and controllers disposed',
    );
    super.dispose();
  }
}
