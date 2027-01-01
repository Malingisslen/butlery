// lib/views/recipe_form/recipe_form_page.dart

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:butlery/services/cooking/shown_swaps.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/core/utils/reduced_motion.dart';
import 'package:butlery/core/utils/swedish_decimal_input.dart';
import 'package:butlery/theme/app_motion.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/upload/upload_models.dart';
import 'package:butlery/viewmodels/recipe_form_viewmodel.dart';
import 'package:butlery/views/recipe_form/recipe_form_mode.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/keyboard/keyboard_submittable_form.dart';
import 'package:butlery/core/responsive/breakpoints.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/views/recipe_form/recipe_form_access_lost.dart';
import 'package:butlery/views/recipe_form/recipe_form_save_flow.dart';
import 'package:butlery/views/smart_import/import_result_handler.dart';
import 'package:butlery/widgets/common/buttons/butlery_close_button.dart';
import 'package:butlery/widgets/common/layout/butlery_page.dart';
import 'package:butlery/widgets/common/layout_components.dart';
import 'package:butlery/widgets/common/state_widget.dart';
import 'package:butlery/widgets/import/read_with_ai_button.dart';
import 'package:butlery/widgets/realtime/conflict_banner.dart';
import 'package:butlery/widgets/recipe/recipe_draft_recovery_handler.dart';
import 'package:butlery/widgets/recipe/recipe_form/draft_save_indicator.dart';
import 'package:butlery/widgets/recipe/recipe_form/recipe_form_bottom_bar.dart';
import 'package:butlery/widgets/recipe/recipe_form/recipe_form_collab_banners.dart';
import 'package:butlery/widgets/recipe/recipe_form/recipe_form_fields.dart';
import 'package:butlery/widgets/recipe/unsaved_changes_dialog.dart';
import 'package:butlery/widgets/recipe/recipe_form/recipe_more_details_section.dart';

/// The shared page. State is public to this feature so the layout, the fields
/// and the save flows, kept in their own files as extensions, can reach it.
class RecipeFormPage extends StatefulWidget {
  const RecipeFormPage({
    super.key,
    required this.entry,
    required this.recipe,
    required this.importedWithoutIngredients,
    required this.navigateToDetailOnSave,
    this.adjustSteps = false,
    this.stepSwaps = const [],
  });

  final bool adjustSteps;
  final List<ShownSwap> stepSwaps;

  final RecipeFormEntry entry;
  final Recipe? recipe;
  final bool importedWithoutIngredients;
  final bool navigateToDetailOnSave;

  @override
  State<RecipeFormPage> createState() => RecipeFormPageState();
}

class RecipeFormPageState extends State<RecipeFormPage> {
  final formKey = GlobalKey<FormState>();
  final ingredientsKey = GlobalKey();
  final stepsKey = GlobalKey();

  bool get isEdit => widget.entry.isEdit;

  // Track save operation to prevent navigation race conditions (new recipe).
  bool isSaving = false;

  // Spara is never locked; a tap on an unfinished recipe lists what is missing.
  bool triedIncompleteSave = false;
  bool showOriginal = false;

  // Edit only. P6-U05: set once the drop to read-only has been handled, so a
  // rebuild never offers the copy twice.
  bool editAccessLossHandled = false;
  String get currentUserId =>
      ServiceLocator.get<PermissionService>().currentUserId.orEmpty();

  // "Fler uppgifter" (rating, source, tags). Opens by itself once when
  // something there holds a value; a user who closes it keeps it closed.
  bool moreDetailsOpen = false;
  bool moreDetailsUserClosed = false;
  final moreDetailsKey = GlobalKey();
  final titleKey = GlobalKey();
  final titleFocusNode = FocusNode(debugLabel: 'recipe-title');
  final scrollController = ScrollController();

  StreamSubscription<UploadNotificationEvent>? _uploadNotificationSubscription;

  // Kept in State: new controllers on every build reset the cursor to 0. They
  // also belong to the page, not to "Fler uppgifter", so a closed section
  // still has its text to validate.
  TextEditingController? titleController;
  TextEditingController? descriptionController;
  TextEditingController? yieldController;
  TextEditingController? timeMinutesController;
  TextEditingController? ratingController;
  TextEditingController? sourceUrlController;
  bool _controllersInitialized = false;
  int _syncedRestoreRevision = 0;

  /// "Läs med AI", on a review of a page AI could have read.
  Widget? aiReading;

  void update(VoidCallback fn) => setState(fn);

  @override
  void initState() {
    super.initState();
    if (isEdit) return;
    aiReading = ReadWithAiButton.forReview(
      widget.recipe?.id,
      onRead: (result) => ImportResultHandler.showAiReading(context, result),
      hasOwnEdits: () => context.read<RecipeFormViewModel>().hasOwnEdits,
    );
    _setupUploadNotifications();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final steps = widget.adjustSteps ? stepsKey.currentContext : null;
      if (steps != null) await Scrollable.ensureVisible(steps);
      if (mounted) {
        await RecipeDraftRecoveryHandler.checkAndShowDraftRecovery(context);
      }
    });
  }

  bool hasOriginal(RecipeFormViewModel viewModel) =>
      viewModel.isImportReview &&
      (viewModel.originalSourceText?.trim().isNotEmpty ?? false);

  void initializeControllersIfNeeded(RecipeFormViewModel viewModel) {
    if (_controllersInitialized) return;

    titleController = TextEditingController(text: viewModel.title);
    descriptionController = TextEditingController(text: viewModel.description);
    yieldController = TextEditingController(text: viewModel.yieldText);
    timeMinutesController = TextEditingController(
      text: (viewModel.timeMinutes?.toString()).orEmpty(),
    );
    ratingController = TextEditingController(
      // BUT-1910: `toString()` seeds "4.5" with a PERIOD, which is the same
      // cross-screen inconsistency `PantryItem.formattedQuantity` was changed
      // to remove. Harmless to the stored value — an untouched field never
      // re-enters `onChanged` — but the user reads it.
      text: viewModel.rating == null
          ? ''
          : formatSwedishDecimal(viewModel.rating!),
    );
    sourceUrlController = TextEditingController(
      text: viewModel.sourceUrl.orEmpty(),
    );
    _controllersInitialized = true;
  }

  // A restored draft changes the view model behind the controllers' backs;
  // without this the fields look empty while the form is valid.
  void resyncControllersAfterRestore(RecipeFormViewModel viewModel) {
    if (_syncedRestoreRevision == viewModel.restoreRevision) return;
    _syncedRestoreRevision = viewModel.restoreRevision;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      titleController?.text = viewModel.title;
      descriptionController?.text = viewModel.description;
      yieldController?.text = viewModel.yieldText;
      timeMinutesController?.text = (viewModel.timeMinutes?.toString())
          .orEmpty();
      ratingController?.text = viewModel.rating == null
          ? ''
          : formatSwedishDecimal(viewModel.rating!);
      sourceUrlController?.text = viewModel.sourceUrl.orEmpty();
    });
  }

  void openMoreDetailsWhenFilled(RecipeFormViewModel viewModel) {
    if (moreDetailsOpen ||
        moreDetailsUserClosed ||
        (isEdit && viewModel.suggestsChange)) {
      return;
    }
    moreDetailsOpen = moreDetailsOpens(
      rating: viewModel.rating,
      sourceUrl: viewModel.sourceUrl,
      tags: viewModel.tags,
      hasStoredSourceText: viewModel.hasStoredSourceText,
    );
  }

  void toggleMoreDetails() => update(() {
    moreDetailsOpen = !moreDetailsOpen;
    moreDetailsUserClosed = !moreDetailsOpen;
  });

  /// A folded section builds no fields, so the form key cannot see a bad
  /// rating or source in it. When one is bad the section opens, the page
  /// scrolls to it and the form validates again with the fields built. True
  /// means: do not save.
  Future<bool> blockSaveOnMoreDetailsProblem() async {
    if (isEdit && context.read<RecipeFormViewModel>().suggestsChange) {
      return false;
    }
    if (!moreDetailsHasProblems(
      ratingText: (ratingController?.text).orEmpty(),
      sourceText: (sourceUrlController?.text).orEmpty(),
    )) {
      return false;
    }
    update(() {
      moreDetailsOpen = true;
      moreDetailsUserClosed = false;
    });
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return true;
    if (scrollController.hasClients) {
      await scrollController.animateTo(
        scrollController.position.maxScrollExtent,
        duration: AppMotion.micro.respectingMotion(context),
        curve: AppMotion.curve,
      );
    }
    if (!mounted) return true;
    await WidgetsBinding.instance.endOfFrame;
    formKey.currentState?.validate();
    return true;
  }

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
              'NOTIFICATION: Error in upload notification stream: $error',
            );
          },
        );
  }

  void _handleUploadNotification(UploadNotificationEvent event) {
    AppLogger.info(
      'NOTIFICATION: Received ${event.trigger.name}: ${event.message}',
    );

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

  @override
  Widget build(BuildContext context) {
    final viewModel = context.watch<RecipeFormViewModel>();
    return buildRecipeForm(context, viewModel);
  }

  @override
  void dispose() {
    _uploadNotificationSubscription?.cancel();

    titleController?.dispose();
    descriptionController?.dispose();
    yieldController?.dispose();
    titleFocusNode.dispose();
    timeMinutesController?.dispose();
    ratingController?.dispose();
    sourceUrlController?.dispose();
    scrollController.dispose();

    AppLogger.debug('RecipeFormPage disposed (${widget.entry.name})');
    super.dispose();
  }
}

extension RecipeFormLayout on RecipeFormPageState {
  bool _busy(RecipeFormViewModel viewModel) => isSaving || viewModel.isSaving;

  Widget buildRecipeForm(BuildContext context, RecipeFormViewModel viewModel) {
    initializeControllersIfNeeded(viewModel);
    resyncControllersAfterRestore(viewModel);
    openMoreDetailsWhenFilled(viewModel);
    if (viewModel.isValid) triedIncompleteSave = false;

    if (isEdit && viewModel.editAccessLost && !editAccessLossHandled) {
      editAccessLossHandled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) onEditAccessLost(viewModel);
      });
    }

    return PopScope(
      // An edit always asks first; a new recipe closes at once (its draft is
      // kept) except while a save runs.
      canPop: !isEdit && !_busy(viewModel),
      onPopInvokedWithResult: (bool didPop, Object? result) async {
        if (didPop) return;
        if (!isEdit) {
          if (context.mounted) {
            SnackBarUtils.showWarning(
              context,
              context.l10n.recipeWaitWhileSaving,
            );
          }
          return;
        }
        if (viewModel.hasUnsavedChanges) {
          final shouldPop = await showUnsavedChangesDialog(context) ?? false;
          if (shouldPop && context.mounted) Navigator.of(context).pop();
        } else {
          Navigator.of(context).pop();
        }
      },
      child: _buildPage(context, viewModel),
    );
  }

  void onSavePressed(BuildContext context, RecipeFormViewModel viewModel) {
    if (isEdit) {
      editOnSavePressed(context, viewModel);
    } else {
      createOnSavePressed();
    }
  }

  Widget _buildPage(BuildContext context, RecipeFormViewModel viewModel) {
    final cs = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    final recipe = widget.recipe;
    final suggests = isEdit && viewModel.suggestsChange;
    // `isEditing` (a stored recipe is loaded), not `isEditMode`, which is the
    // edit permission and is true for a new recipe too.
    final title = widget.adjustSteps
        ? l10n.adaptAdjustSteps
        : suggests
        ? l10n.recipeSuggestChange
        : viewModel.isImportReview
        ? l10n.importReviewTitle
        : (isEdit || viewModel.isEditing)
        ? l10n.recipeEdit
        : widget.entry.isVoice
        ? l10n.recipeVoiceImport
        : l10n.recipeWriteNew;

    return ButleryPage.undersida(
      title: title,
      // A form is closed with X, never a back arrow; it goes through the same
      // PopScope as the system back gesture.
      leading: ButleryCloseButton(
        key: const ValueKey('recipe-form-close'),
        semanticLabel: l10n.recipeEditorClose,
      ),
      showTabBar: false,
      width: PageWidth.text,
      actions: [
        DraftSaveIndicator(
          isSaving: viewModel.isAutoSaving,
          hasRecentSave: viewModel.hasRecentAutoSave,
          hasFailed: viewModel.hasAutoSaveFailed,
          failurePeriod: viewModel.autoSaveFailurePeriod,
          color: cs.onSurface,
        ),
        if (isEdit && recipe != null) RecipeFormCollabStatus(recipe: recipe),
      ],
      // iOS has no key to put the keyboard away, and it covers Spara in the
      // bottom bar: a tap outside a field or a drag of the list does.
      body: GestureDetector(
        behavior: HitTestBehavior.translucent,
        excludeFromSemantics: true,
        onTap: () => FocusScope.of(context).unfocus(),
        child: Stack(
          children: [
            Column(
              children: [
                LayoutComponents.offlineIndicator(),
                if (isEdit && recipe != null) ...[
                  RecipeFormCollabBanners(recipe: recipe),
                  // BUT-1162: surface silent collaborative-edit conflict
                  // resolutions on this recipe (collapses when idle).
                  ConflictBanner(filterDocId: recipe.id),
                ],
                Expanded(
                  child: Padding(
                    padding: AppDimensions.responsiveContentPadding(context),
                    child: KeyboardSubmittableForm(
                      formKey: formKey,
                      onSubmit: () {
                        if (_busy(viewModel)) return;
                        onSavePressed(context, viewModel);
                      },
                      // BUT-701: scope keyboard tab-order to this form so Tab
                      // walks the fields in visual order.
                      child: FocusTraversalGroup(
                        child: ListView(
                          controller: scrollController,
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          children: [
                            RecipeFormFields(
                              viewModel: viewModel,
                              recipe: isEdit ? recipe : null,
                              isEdit: isEdit,
                              isVoice: widget.entry.isVoice,
                              importedWithoutIngredients:
                                  widget.importedWithoutIngredients,
                              reviewAction: aiReading,
                              currentUserId: currentUserId,
                              titleController: titleController,
                              descriptionController: descriptionController,
                              yieldController: yieldController,
                              titleKey: titleKey,
                              titleFocusNode: titleFocusNode,
                              timeMinutesController: timeMinutesController,
                              ratingController: ratingController,
                              sourceUrlController: sourceUrlController,
                              ingredientsKey: ingredientsKey,
                              stepsKey: stepsKey,
                              stepsNote: widget.adjustSteps
                                  ? l10n.adaptStepsNote
                                  : null,
                              stepSwaps: widget.stepSwaps,
                              moreDetailsKey: moreDetailsKey,
                              showOriginal: showOriginal,
                              onShowOriginalChanged: (v) =>
                                  update(() => showOriginal = v),
                              moreDetailsOpen: moreDetailsOpen,
                              onToggleMoreDetails: toggleMoreDetails,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (_busy(viewModel))
              // An opaque surface, never a veil.
              ColoredBox(
                color: cs.surface,
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: Breakpoints.pageMaxWidth(
                        context,
                        PageWidth.compact,
                      ),
                    ),
                    child: StateWidget.loading(
                      message: suggests
                          ? l10n.recipeSuggestionSending
                          : isEdit
                          ? l10n.recipeUpdating
                          : l10n.recipeSaving,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
      bottomNavigationBar: RecipeFormBottomBar(
        viewModel: viewModel,
        isEdit: isEdit,
        busy: _busy(viewModel),
        triedIncompleteSave: triedIncompleteSave,
        onSave: () => onSavePressed(context, viewModel),
        onFork: () => editForkRecipe(context),
        onDiscardImport: () async {
          final navigator = Navigator.of(context);
          await viewModel.discardCurrentDraft();
          if (mounted) navigator.pop(RecipeFormExit.discarded);
        },
      ),
    );
  }
}
