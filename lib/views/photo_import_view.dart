/// Photo import view for OCR-based recipe extraction from images.

// lib/views/photo_import_view.dart

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:butlery/core/utils/unsaved_changes_guard.dart';
import 'package:butlery/widgets/common/dialogs/base_dialog.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog.dart';
import 'package:butlery/widgets/common/layout/butlery_page.dart';
import 'package:butlery/widgets/common/buttons/hero_button.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:flutter/semantics.dart';
import 'package:provider/provider.dart';
import 'package:butlery/viewmodels/photo_import_viewmodel.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/recipe/heirloom_draft.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/import/batch_import_preview.dart';
import 'package:butlery/views/smart_import/import_result_handler.dart';
import 'package:butlery/services/import/heirloom_bridge.dart';
import 'package:butlery/widgets/common/utility_components.dart';
import 'package:butlery/widgets/common/state_widget.dart';
import 'package:butlery/widgets/common/layout_components.dart';
import 'package:butlery/widgets/common/content_cards/text_display_card.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/router/shared_import_route.dart';
import 'package:butlery/core/router/photo_part_route.dart';
import 'package:butlery/widgets/import/photo_part_handback.dart';
import 'package:butlery/services/import/gap_text_reader.dart';
import 'package:butlery/widgets/recipe/recipe_form/import_gap_fill.dart';
import 'package:butlery/core/keyboard/app_actions.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/views/photo_import/heirloom_section.dart';
import 'package:butlery/widgets/import/confidence_indicator.dart';
import 'package:butlery/views/photo_import/image_preview.dart';
import 'package:butlery/views/photo_import/photo_ai_offer_card.dart';
import 'package:butlery/views/photo_import/photo_page_strip.dart';
import 'package:butlery/views/photo_import/photo_permission_notice_card.dart';
import 'package:butlery/views/photo_import/photo_quality_warning.dart';
import 'package:butlery/widgets/common/buttons/image_source_buttons.dart';
import 'package:butlery/widgets/common/layout/layout_containers.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/core/utils/os_permission_helper.dart';
import 'package:butlery/services/image_picker_service.dart';
import 'package:image_picker/image_picker.dart' show ImageSource;
import 'package:butlery/widgets/guest/guest_import_limit_listener.dart';
export 'package:butlery/views/photo_import/photo_permission_notice_card.dart';

/// Photo import view with OCR processing for recipe extraction.
class PhotoImportView extends StatefulWidget {
  const PhotoImportView({
    super.key,
    this.initialImagePaths,
    this.part,
    this.gap,
    this.continuesImport = false,
    this.sourceUrl,
  });

  /// The video a screenshot is taken from. The recipe gets it as its source.
  final String? sourceUrl;

  /// Set when the photo is the next step of a link import that found no
  /// recipe: the two are one of a guest's imports.
  final bool continuesImport;

  /// Set when the screen reads one missing part of a dish: the answer goes
  /// back to the recipe form instead of opening the form with a new recipe.
  final PhotoPartRouteArgs? part;

  /// Set when the screen reads one gap of the recipe under review: the reading
  /// goes back to that form.
  final ImportGap? gap;

  /// BUT-941: photos shared into the app via the OS share sheet. When present,
  /// they seed the import pages on open (single- and multi-photo share reuse
  /// the same multi-page OCR flow as in-app picking).
  final List<String>? initialImagePaths;

  @override
  State<PhotoImportView> createState() => _PhotoImportViewState();
}

class _PhotoImportViewState extends State<PhotoImportView> {
  late final PhotoImportViewModel _viewModel;

  // BUT-1201: ensures the OCR-complete announcement fires once per extraction,
  // not on every VM notification while the result is on screen.
  bool _announcedOcr = false;

  late final String? _videoUrl;

  @override
  void initState() {
    super.initState();
    _videoUrl =
        widget.sourceUrl ??
        (widget.initialImagePaths?.isNotEmpty ?? false
            ? AwaitedScreenshot.take()
            : null);
    _viewModel = ServiceLocator.get<PhotoImportViewModel>();
    _viewModel.permissionResolver = _resolvePermission;
    // The part's or gap's photo must not overwrite, or offer, a draft of an
    // ordinary import.
    final fillsForm = widget.part != null || widget.gap != null;
    if (fillsForm) _viewModel.disableDraftPersistence();
    _viewModel.addListener(_announceOcrCompletion);
    final shared = widget.initialImagePaths;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // BUT-941: a share-launched open seeds the shared photos and skips the
      // draft-restore prompt (the share is the explicit intent this time).
      if (fillsForm) {
        unawaited(_viewModel.pickImageFromCamera());
      } else if (shared != null && shared.isNotEmpty) {
        _seedSharedImages(shared);
      } else if (widget.sourceUrl != null) {
        unawaited(_viewModel.pickImageFromGallery());
      } else {
        _maybeOfferDraftRestore();
      }
    });
  }

  /// Flow 07 for camera and photos: our explanation,
  /// before the system prompt; the OS is asked only after
  /// Tillåt. "Fråga igen" goes straight to the system
  /// prompt.
  Future<OsPermissionOutcome> _resolvePermission(
    ImageSource source,
    bool askAgain,
  ) {
    final service = ServiceLocator.get<ImagePickerService>();
    return service.resolvePermission(
      source,
      skipRationale: askAgain,
      rationale: (src) async {
        if (!mounted) return false;
        final l10n = context.l10n;
        final camera = src == ImageSource.camera;
        return OsPermissionHelper.presentExplanation(
          context,
          title: camera
              ? l10n.permImportCameraTitle
              : l10n.permImportPhotosTitle,
          body: camera ? l10n.permImportCameraBody : l10n.permImportPhotosBody,
          consequence: l10n.permImportConsequence,
          grantLabel: l10n.permAllow,
          declineLabel: l10n.permNotNow,
          icon: camera ? ButleryIcons.camera : ButleryIcons.image,
        );
      },
    );
  }

  /// BUT-941: load OS-shared photos into the import pipeline, then surface the
  /// over-cap note (if any) via a snackbar — never a silent truncation.
  Future<void> _seedSharedImages(List<String> paths) async {
    await _viewModel.loadImagesFromPaths(paths);
    if (!mounted) return;
    final info = _viewModel.consumeInfoMessage();
    if (info != null) {
      // The ink snackbar (PQ-09 = A); a note without a follow-up gets
      // "Stäng" (content-style-guide.md:96-98).
      SnackBarUtils.showInfo(context, info);
    }
  }

  /// BUT-910: when a previous session left an OCR draft behind (nav-away or
  /// backgrounding after a completed extraction), offer to continue with it.
  /// The dialog forces a choice — declining drops the draft so it doesn't
  /// re-prompt forever.
  Future<void> _maybeOfferDraftRestore() async {
    if (_viewModel.hasImage || _viewModel.hasOcrResult) return;
    final draft = await _viewModel.loadPersistedDraft();
    if (draft == null || !mounted) return;
    final restore = await showButleryDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => ButleryDialog(
        title: context.l10n.draftRecovery,
        message: context.l10n.photoDraftRecoverySubtitle,
        actions: [
          DialogCancelButton(
            label: context.l10n.draftStartFresh,
            onPressed: () => Navigator.of(context).pop(false),
          ),
          ButleryDialogPrimary(
            label: context.l10n.draftRestore,
            icon: ButleryIcons.history,
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    );
    if (restore == true) {
      await _viewModel.restoreDraft();
    } else if (restore == false) {
      // Only an explicit "start fresh" discards. A system back-press pops the
      // dialog with null — the draft survives and re-offers next visit, so a
      // reflexive back can't destroy the artefact this feature protects.
      await _viewModel.discardPersistedDraft();
    }
  }

  /// BUT-1201: announce the extracting→review transition to screen readers.
  /// The visual appearance of the interpreted-text card isn't read otherwise.
  void _announceOcrCompletion() {
    // A gallery pick over the page cap is trimmed; say so instead of dropping
    // photos silently.
    final info = _viewModel.consumeInfoMessage();
    if (info != null && mounted) SnackBarUtils.showInfo(context, info);
    if (_viewModel.hasOcrResult && !_viewModel.isProcessing) {
      if (!_announcedOcr && mounted) {
        _announcedOcr = true;
        SemanticsService.sendAnnouncement(
          View.of(context),
          context.l10n.a11yOcrComplete,
          TextDirection.ltr,
        );
      }
    } else {
      // Reset so a subsequent extraction (retry / new photo) announces again.
      _announcedOcr = false;
    }
  }

  @override
  void dispose() {
    _viewModel.removeListener(_announceOcrCompletion);
    _viewModel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider.value(
      value: _viewModel,
      child: ListenableBuilder(
        listenable: _viewModel,
        // A finished reading is kept as a draft (BUT-910); only pages not yet
        // read, or a reading in progress, are lost by going back.
        builder: (context, child) => UnsavedChangesGuard(
          isDirty: _viewModel.unreadPageCount > 0 || _viewModel.isProcessing,
          child: child!,
        ),
        child: GuestImportLimitListener(
          startsImport: !widget.continuesImport && _videoUrl == null,
          child: _PhotoImportViewContent(
            part: widget.part,
            gap: widget.gap,
            videoUrl: _videoUrl,
          ),
        ),
      ),
    );
  }
}

class _PhotoImportViewContent extends StatelessWidget {
  const _PhotoImportViewContent({this.part, this.gap, this.videoUrl});

  final PhotoPartRouteArgs? part;
  final ImportGap? gap;
  final String? videoUrl;

  Recipe _withVideoAsSource(Recipe recipe) =>
      videoUrl == null ? recipe : recipe.copyWith(sourceUrl: videoUrl);

  void _navigateToTextImport(
    BuildContext context,
    PhotoImportViewModel viewModel,
  ) {
    if (!viewModel.hasOcrResult) return;
    final gap = this.gap;
    if (gap != null) {
      unawaited(
        PhotoPartHandback.finishGap(
          context,
          viewModel,
          importGapPart(context.l10n, gap),
        ),
      );
      return;
    }
    final part = this.part;
    if (part != null) {
      unawaited(PhotoPartHandback.finish(context, viewModel, part));
      return;
    }
    final recipes = viewModel.parsedRecipes;
    if (recipes.length == 1) {
      // The reading already produced the recipe, with line joining and step
      // numbers handled; parsing its text again would lose both and count the
      // import twice.
      unawaited(
        ImportResultHandler.openInForm(
          context,
          _withVideoAsSource(recipes.first),
          replace: false,
          relatedRecipeNames: viewModel.relatedRecipeNames,
          prepareUpdate: viewModel.withHeirloomScan,
          beforeOpen: () {
            _stashHeirloomDraftIfActive(viewModel);
            ServiceLocator.tryGet<HeirloomBridge>()?.bindToAll([
              recipes.first.id,
            ]);
          },
        ),
      );
      return;
    }
    _stashHeirloomDraftIfActive(viewModel);
    // Reading failed to give a recipe: let the user fix the text by hand.
    // BUT-928: carry the OCR confidence across the handoff so the badge
    // the user saw on the preview step doesn't vanish on the next screen.
    Navigator.pushNamed(
      context,
      Routes.smartImport,
      arguments: SmartImportRouteArgs(
        viewModel.ocrText,
        sourceUrl: videoUrl,
        ocrConfidence: viewModel.confidence,
        continuesImport: true,
      ),
    );
  }

  /// Multi-recipe page → let the user tick which recipes to add, reusing the
  /// existing [BatchImportPreview] picker (same pattern as file import), then
  /// save the selection.
  Future<void> _navigateToMultiRecipePicker(
    BuildContext context,
    PhotoImportViewModel viewModel,
  ) async {
    final selected = await Navigator.push<List<Recipe>>(
      context,
      MaterialPageRoute(
        builder: (_) => BatchImportPreview(
          recipes: [
            for (final r in viewModel.parsedRecipes) _withVideoAsSource(r),
          ],
          backTo: context.l10n.importFromPhoto,
          readByAi: viewModel.recipesReadByAi,
        ),
      ),
    );
    if (!context.mounted || selected == null || selected.isEmpty) return;

    final wrote = await ImportResultHandler.saveTicked(
      context,
      ticked: selected,
      parsed: [for (final r in viewModel.parsedRecipes) _withVideoAsSource(r)],
      save: viewModel.saveSelectedRecipes,
      failedSaves: () => viewModel.lastSaveFailureCount,
      prepareUpdate: viewModel.withHeirloomScan,
      saveError: () => context.l10n.importBatchSaveFailed,
    );
    if (context.mounted && wrote) {
      viewModel.clearPhoto();
      // BUT-900 follow-on: land on the recipe list so the user sees the batch
      // they just imported, instead of bouncing back to the import screen.
      AppActions.returnToHome(Navigator.of(context, rootNavigator: true));
    }
  }

  /// BUT-953: capture the heirloom form into the bridge so the save flow in
  /// the import box can upload + attach metadata to the parsed recipe.
  /// No-op when heirloom is off or no image is present.
  void _stashHeirloomDraftIfActive(PhotoImportViewModel viewModel) {
    if (!viewModel.isHeirloom || !viewModel.hasImage) return;
    final bytes = viewModel.imageBytes;
    if (bytes == null) return;
    final bridge = ServiceLocator.get<HeirloomBridge>();
    bridge.setDraft(
      HeirloomDraft(
        imageBytes: bytes,
        writerName: viewModel.heirloomWriterName.isEmpty
            ? null
            : viewModel.heirloomWriterName,
        year: viewModel.heirloomYear,
        note: viewModel.heirloomNote.isEmpty ? null : viewModel.heirloomNote,
      ),
    );
  }

  /// Navigation escape route for OCR failures (Issue #029).
  void _navigateToManualEntry(
    BuildContext context,
    PhotoImportViewModel viewModel,
  ) {
    if (part != null) {
      PhotoPartHandback.writeIn(context);
      return;
    }
    if (gap != null) {
      PhotoPartHandback.writeInGap(context);
      return;
    }
    _stashHeirloomDraftIfActive(viewModel);
    // Navigate even without OCR success - critical escape route
    Navigator.pushNamed(
      context,
      Routes.smartImport,
      arguments: SmartImportRouteArgs(
        viewModel.ocrText,
        sourceUrl: videoUrl,
        // BUT-928: only meaningful when OCR actually produced text.
        ocrConfidence: viewModel.ocrText.isEmpty ? null : viewModel.confidence,
        continuesImport: true,
      ),
    );
  }

  /// The top buttons begin a fresh import, so staged pages go; asking first
  /// keeps a stray tap from dropping several photographed pages (BUT-954,
  /// hard-destructive class).
  Future<void> _startOver(
    BuildContext context,
    PhotoImportViewModel viewModel,
    Future<void> Function() pick,
  ) async {
    final staged = viewModel.pageCount;
    if (staged > 0) {
      final ok = await ConfirmationDialog.show(
        context,
        title: context.l10n.importPhotoRestartTitle,
        message: context.l10n.importPhotoRestartMessage,
        primaryActionText: context.l10n.importPhotoRestartAction,
      );
      if (ok != true || !context.mounted) return;
    }
    await pick();
  }

  @override
  Widget build(BuildContext context) {
    final viewModel = context.watch<PhotoImportViewModel>();
    final readPages = viewModel.unreadPageCount > 0 && !viewModel.hasError;

    final gapPart = gap == null ? null : importGapPart(context.l10n, gap!);
    return ButleryPage.undersida(
      title:
          part?.name ??
          (gapPart == null
              ? context.l10n.importFromPhoto
              : context.l10n.a11yImportGapPhoto(gapPart)),
      body: Column(
        children: [
          LayoutComponents.offlineIndicator(),
          Expanded(
            child: SingleChildScrollView(
              padding: AppDimensions.responsiveContentPadding(context),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ImageSourceButtons(
                    cameraLabel: context.l10n.importPhotoCameraButton,
                    libraryLabel: context.l10n.importPhotoLibraryButton,
                    busy: viewModel.isProcessing,
                    onCamera: () => _startOver(
                      context,
                      viewModel,
                      viewModel.pickImageFromCamera,
                    ),
                    onLibrary: () => _startOver(
                      context,
                      viewModel,
                      viewModel.pickImageFromGallery,
                    ),
                  ),
                  const SizedBox(height: AppDimensions.space16),

                  // Flow 07: what the permission answer means here, and the
                  // way on.
                  if (viewModel.permissionNotice != null) ...[
                    PhotoPermissionNoticeCard(
                      notice: viewModel.permissionNotice!,
                      onAskAgain: viewModel.askPermissionAgain,
                      onOpenSettings: () => OsPermissionHelper.openSettings(),
                      // A refused add-page keeps the pages already taken.
                      onChooseFromGallery: viewModel.chooseFromGalleryInstead,
                      onWriteYourself: () {
                        viewModel.clearPermissionNotice();
                        if (part != null) {
                          PhotoPartHandback.writeIn(context);
                          return;
                        }
                        if (gap != null) {
                          PhotoPartHandback.writeInGap(context);
                          return;
                        }
                        Navigator.pushNamed(context, Routes.manualEntry);
                      },
                    ),
                    const SizedBox(height: AppDimensions.space16),
                  ],

                  ImagePreview(viewModel: viewModel),
                  if (viewModel.hasImage || viewModel.isProcessing)
                    const SizedBox(height: AppDimensions.space16),

                  // BUT-903: multi-page strip — thumbnails of every photo
                  // combined into one recipe, plus the "add page" tile.
                  if (viewModel.hasImage) ...[
                    PhotoPageStrip(viewModel: viewModel),
                    const SizedBox(height: AppDimensions.space16),
                  ],

                  if (viewModel.aiOffer != null) ...[
                    PhotoAiOfferCard(
                      reason: viewModel.aiOffer!,
                      consented: viewModel.aiConsentAlreadyGiven,
                      busy: viewModel.isProcessing,
                      onAccept: viewModel.acceptAiOffer,
                      onDecline: viewModel.declineAiOffer,
                    ),
                    const SizedBox(height: AppDimensions.space16),
                  ],

                  // After a decline the phone may have read no text, so
                  // neither the error block nor the OCR result shows; this is
                  // the way on to typing the recipe.
                  if (viewModel.hasImage &&
                      !viewModel.hasOcrResult &&
                      viewModel.aiOffer == null &&
                      viewModel.unreadPageCount == 0 &&
                      !viewModel.hasError &&
                      !viewModel.isProcessing) ...[
                    UtilityComponents.secondaryButton(
                      context,
                      label: context.l10n.importContinueWithoutOcr,
                      icon: ButleryIcons.pencil,
                      onPressed: () =>
                          _navigateToManualEntry(context, viewModel),
                      isExpanded: true,
                    ),
                    const SizedBox(height: AppDimensions.space16),
                  ],

                  // BUT-684: handwritten-recipe opt-in. It appears once a
                  // picture is chosen (Malin, del 16 A) so the start has only
                  // the two ways to pick; it routes the read through the
                  // handwriting-tuned OCR instead of the printed-text OCR.
                  if (viewModel.hasImage) ...[
                    ButleryListSection(
                      rows: [
                        ButleryListRow.toggle(
                          label: context.l10n.importHandwrittenToggle,
                          subtitle:
                              context.l10n.importHandwrittenToggleSubtitle,
                          checked: viewModel.isHandwritten,
                          // BUT-1460: switchable except while an import is
                          // processing, and it cannot be switched on while
                          // more than one page is staged (the handwriting
                          // path reads one image; see canToggleHandwritten).
                          enabled: viewModel.canToggleHandwritten,
                          onChanged: viewModel.setHandwritten,
                        ),
                      ],
                    ),
                    const SizedBox(height: AppDimensions.space16),
                  ],

                  // BUT-410: heirloom toggle + form, only when an image
                  // exists, so the user sees it as a property of the photo.
                  if (part != null)
                    Text(
                      context.l10n.missingPartPhotoExplain(
                        part!.name,
                        part!.dish,
                      ),
                      style: AppTextStyles.bodyMedium.copyWith(
                        color: Theme.of(
                          context,
                        ).colorScheme.onSurfaceVariant,
                      ),
                    )
                  else if (gapPart != null)
                    Text(
                      context.l10n.importGapPhotoExplain(gapPart),
                      style: AppTextStyles.bodyMedium.copyWith(
                        color: Theme.of(
                          context,
                        ).colorScheme.onSurfaceVariant,
                      ),
                    )
                  else if (viewModel.hasImage)
                    HeirloomSection(viewModel: viewModel)
                  else
                    Text(
                      context.l10n.importPhotoHeirloomHint,
                      style: AppTextStyles.bodyMedium.copyWith(
                        color: Theme.of(
                          context,
                        ).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  const SizedBox(height: AppDimensions.space16),

                  if (viewModel.hasImage &&
                      viewModel.qualityScore != null &&
                      viewModel.qualityScore! < 0.6 &&
                      !viewModel.hasError) ...[
                    PhotoQualityWarning(viewModel: viewModel),
                    const SizedBox(height: AppDimensions.space16),
                  ],

                  // Error container with recovery options
                  if (viewModel.hasError) ...[
                    StateWidget.error(
                      message: viewModel.error!,
                      preserved: context.l10n.errorPreservedPhoto,
                      onAction: viewModel.canRetryOcr
                          ? null // Don't show clear button when retry is available
                          : () => viewModel.clearError(),
                    ),
                    const SizedBox(height: AppDimensions.space8),

                    // Error recovery buttons (only shown when image is available)
                    if (viewModel.hasImage) ...[
                      UtilityComponents.primaryButton(
                        context,
                        label: context.l10n.commonRetry,
                        icon: ButleryIcons.refreshCw,
                        onPressed: viewModel.isProcessing
                            ? null
                            : () => viewModel.retryOcr(),
                        isExpanded: true,
                      ),
                      const SizedBox(height: AppDimensions.space8),

                      // Continue without OCR button (escape route)
                      UtilityComponents.secondaryButton(
                        context,
                        label: context.l10n.importContinueWithoutOcr,
                        icon: ButleryIcons.pencil,
                        onPressed: viewModel.isProcessing
                            ? null
                            : () => _navigateToManualEntry(
                                context,
                                viewModel,
                              ),
                        isExpanded: true,
                      ),
                    ],

                    const SizedBox(height: AppDimensions.space16),
                  ],

                  // OCR-resultat
                  if (viewModel.hasOcrResult) ...[
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            context.l10n.importInterpretedText,
                            style: AppTextStyles.headlineSmall,
                          ),
                        ),
                        const SizedBox(width: AppDimensions.space8),
                        // Confidence indicator (Phase 2 Enhancement)
                        if (viewModel.confidence != null)
                          ConfidenceIndicator(
                            confidence: viewModel.confidence!,
                          ),
                      ],
                    ),
                    const SizedBox(height: AppDimensions.space8),
                    TextDisplayCard(text: viewModel.ocrText),
                    const SizedBox(height: AppDimensions.space16),
                    if (viewModel.hasMultipleRecipes && gap == null)
                      UtilityComponents.primaryButton(
                        context,
                        label: context.l10n.importMultipleRecipesFound(
                          viewModel.parsedRecipes.length,
                        ),
                        icon: ButleryIcons.list,
                        onPressed: viewModel.isProcessing
                            ? null
                            : () => part != null
                                  ? PhotoPartHandback.finish(
                                      context,
                                      viewModel,
                                      part!,
                                    )
                                  : _navigateToMultiRecipePicker(
                                      context,
                                      viewModel,
                                    ),
                        isExpanded: true,
                      )
                    else
                      UtilityComponents.primaryButton(
                        context,
                        label: gap != null
                            ? context.l10n.importGapPhotoUse
                            : part != null
                            ? context.l10n.missingPartPhotoPutIn(part!.dish)
                            : context.l10n.importProceedToEdit,
                        icon: ButleryIcons.arrowRight,
                        onPressed: viewModel.isProcessing
                            ? null
                            : () => _navigateToTextImport(context, viewModel),
                        isExpanded: true,
                      ),
                    // Its offers save recipes of their own, which a gap's
                    // photo does not.
                    if (gap == null) PhotoAiExtrasSection(viewModel: viewModel),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
      // Q4-04 = A: the pages are taken or
      // chosen first and the text is read only here, the view's one primary
      // action.
      bottomNavigationBar: readPages
          ? BottomActionContainer(
              child: FormButton(
                key: const ValueKey('photo-import-read-pages'),
                label: context.l10n.importReadPages(viewModel.unreadPageCount),
                expand: true,
                onPressed: viewModel.canReadPages ? viewModel.readPages : null,
              ),
            )
          : null,
    );
  }
}
