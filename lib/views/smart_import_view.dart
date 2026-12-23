/// Unified Smart Import View for recipe imports.
///
/// A single entry point for all recipe imports supporting:
/// - URL paste (YouTube, TikTok, Instagram, websites)
/// - Text paste (copied recipe text)
/// - Automatic platform detection
/// - Simple 3-step progress (Fetching → Analyzing → Creating)
/// - User-assisted fallback for difficult imports
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/router/photo_part_route.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/parsing/parse_metadata.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/services/import/models/import_result_v2.dart'
    show ImportErrorCode;
import 'package:butlery/services/import/youtube/youtube_link.dart';
import 'package:butlery/viewmodels/smart_import_viewmodel.dart';
import 'package:butlery/widgets/common/layout/butlery_page.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/import/ai_not_read_dialog.dart';
import 'package:butlery/widgets/import/import_progress_widget.dart';
import 'package:butlery/widgets/import/platform_badge_widget.dart';
import 'package:butlery/widgets/import/youtube_import_outcomes.dart';
import 'package:butlery/widgets/import/assisted_import_dialog.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog.dart';
import 'package:butlery/widgets/common/dialogs/rate_limit_dialog.dart';
import 'package:butlery/services/import/models/rate_limit_models.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/views/smart_import/import_widgets.dart';
import 'package:butlery/views/smart_import/import_result_handler.dart';
import 'package:butlery/widgets/guest/guest_import_limit_listener.dart';

/// Main view for unified recipe imports.
class SmartImportView extends StatelessWidget {
  /// When set it prefills the import field and takes precedence over the
  /// clipboard check.
  final String? initialUrl;

  final bool autoStart;

  const SmartImportView({super.key, this.initialUrl, this.autoStart = false});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => SmartImportViewModel(
        importManager: ServiceLocator.get<ImportManager>(),
      ),
      child: GuestImportLimitListener(
        child: _SmartImportViewContent(
          initialUrl: initialUrl,
          autoStart: autoStart,
        ),
      ),
    );
  }
}

class _SmartImportViewContent extends StatefulWidget {
  final String? initialUrl;
  final bool autoStart;

  const _SmartImportViewContent({this.initialUrl, this.autoStart = false});

  @override
  State<_SmartImportViewContent> createState() =>
      _SmartImportViewContentState();
}

class _SmartImportViewContentState extends State<_SmartImportViewContent> {
  final _inputController = TextEditingController();
  final _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      _focusNode.requestFocus();

      final viewModel = context.read<SmartImportViewModel>();

      // A URL wins over the clipboard. Prefill
      // the field and sync the VM (programmatic text doesn't fire onChanged).
      final shared = widget.initialUrl;
      if (shared != null && shared.isNotEmpty) {
        _inputController.text = shared;
        viewModel.updateInput(shared);
        if (widget.autoStart) await _handleImport(context, viewModel);
        return;
      }

      // Auto-check clipboard for recipe URLs
      await viewModel.checkClipboardForUrl();
      if (!mounted) return;
      final url = viewModel.clipboardUrl;
      if (url != null) {
        _showClipboardSuggestion(url, viewModel);
      }
    });
  }

  @override
  void dispose() {
    _inputController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final viewModel = context.watch<SmartImportViewModel>();

    return PopScope(
      canPop: !viewModel.isImporting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && viewModel.isImporting) {
          SnackBarUtils.showWarning(
            context,
            context.l10n.importWaitForCompletion,
          );
        }
      },
      child: ButleryPage.undersida(
        title: context.l10n.importRecipeTitle,
        body:
            _youTubeOutcome(context, viewModel) ??
            GestureDetector(
              onTap: () => FocusScope.of(context).unfocus(),
              behavior: HitTestBehavior.translucent,
              // Tapping outside a field closes the keyboard; it is not a control,
              // so a screen reader must not announce the whole page as one.
              excludeFromSemantics: true,
              child: Padding(
                padding: const EdgeInsets.all(AppDimensions.space16),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    return SingleChildScrollView(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: constraints.maxHeight,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                // Pending import retry banner
                                if (viewModel.hasPendingImport &&
                                    viewModel.isOnline)
                                  PendingImportBanner(
                                    onRetry: viewModel.retryPendingImport,
                                    onDismiss: viewModel.dismissPendingImport,
                                  ),

                                // Input section
                                ImportInputSection(
                                  controller: _inputController,
                                  focusNode: _focusNode,
                                  viewModel: viewModel,
                                  onChanged: viewModel.updateInput,
                                ),

                                // Platform badge
                                if (viewModel.detection != null &&
                                    viewModel.detection!.input.isNotEmpty) ...[
                                  const SizedBox(
                                    height: AppDimensions.space12,
                                  ),
                                  PlatformBadgeWidget(
                                    detection: viewModel.detection,
                                  ),
                                ],

                                // Progress indicator
                                if (viewModel.isImporting ||
                                    viewModel.phase ==
                                        ImportPhase.complete) ...[
                                  const SizedBox(
                                    height: AppDimensions.space24,
                                  ),
                                  ImportProgressWidget(
                                    currentStep: viewModel.currentStep,
                                    message: viewModel.progressMessage,
                                    analyzingLabel:
                                        YouTubeLink.isYouTube(viewModel.input)
                                        ? context
                                              .l10n
                                              .importStepReadingVideoText
                                        : null,
                                    isLoading: viewModel.isImporting,
                                    isVisible: true,
                                    elapsed: viewModel.isImporting
                                        ? viewModel.elapsed
                                        : null,
                                    onCancel: viewModel.isImporting
                                        ? viewModel.cancelImport
                                        : null,
                                  ),
                                ],

                                // Error message
                                if (viewModel.error != null &&
                                    viewModel.phase == ImportPhase.error) ...[
                                  const SizedBox(
                                    height: AppDimensions.space16,
                                  ),
                                  ImportErrorMessage(
                                    message: viewModel.error!,
                                    preserved: viewModel.failurePreserved,
                                    routes: viewModel.failureRoutes,
                                    onRoute: (route) =>
                                        _openRoute(context, viewModel, route),
                                  ),
                                ],
                              ],
                            ),

                            // Action buttons
                            ImportActionSection(
                              viewModel: viewModel,
                              onImport: () => _handleImport(context, viewModel),
                              onManualImport: () =>
                                  _handleManualImport(context, viewModel),
                              onPaste: () => _handlePaste(viewModel),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
      ),
    );
  }

  /// The page a YouTube link that gave no recipe ends on, or null for every
  /// other state.
  Widget? _youTubeOutcome(
    BuildContext context,
    SmartImportViewModel viewModel,
  ) {
    final videoUrl = viewModel.youTubeNeedingScreenshot;
    if (videoUrl != null) {
      return YouTubeScreenshotHelp(
        videoUrl: videoUrl,
        onPickScreenshot: () => _openPhotoImport(context, videoUrl: videoUrl),
      );
    }
    return switch (viewModel.failureCode) {
      ImportErrorCode.videoNotFound => YouTubeImportError.videoMissing(
        onAction: () => Navigator.of(context).maybePop(),
      ),
      ImportErrorCode.youtubeUnavailable => YouTubeImportError.unavailable(
        onAction: () => unawaited(_handleImport(context, viewModel)),
      ),
      _ => null,
    };
  }

  void _openPhotoImport(BuildContext context, {String? videoUrl}) => unawaited(
    Navigator.of(context).pushReplacementNamed(
      Routes.photoImport,
      arguments: PhotoContinuesImportRouteArgs(sourceUrl: videoUrl),
    ),
  );

  void _showClipboardSuggestion(String url, SmartImportViewModel viewModel) {
    SnackBarUtils.showInfo(
      context,
      context.l10n.importClipboardUrlDetected,
      actionLabel: context.l10n.importClipboardUseUrl,
      onAction: () {
        if (!mounted) return;
        _inputController.text = url;
        viewModel.updateInput(url);
        viewModel.clearClipboardSuggestion();
      },
      duration: SnackBarConfig.normalDuration,
    );
  }

  /// P5-U06: the error's other ways to the same recipe
  void _openRoute(
    BuildContext context,
    SmartImportViewModel viewModel,
    ImportRoute route,
  ) {
    switch (route) {
      case ImportRoute.photo:
        unawaited(Navigator.pushNamed(context, Routes.photoImport));
      case ImportRoute.pasteText:
        unawaited(_handlePaste(viewModel));
      case ImportRoute.manual:
        unawaited(Navigator.pushNamed(context, Routes.manualEntry));
    }
  }

  Future<void> _handlePaste(SmartImportViewModel viewModel) async {
    final clipboardData = await Clipboard.getData(Clipboard.kTextPlain);
    if (clipboardData?.text != null) {
      _inputController.text = clipboardData!.text!;
      viewModel.updateInput(clipboardData.text!);
    }
  }

  Future<void> _handleImport(
    BuildContext context,
    SmartImportViewModel viewModel,
  ) async {
    FocusScope.of(context).unfocus();

    final result = await viewModel.startImport();
    if (!context.mounted) return;
    await _handleResult(context, viewModel, result);
  }

  Future<void> _handleResult(
    BuildContext context,
    SmartImportViewModel viewModel,
    SmartImportResult result,
  ) async {
    switch (result) {
      case ImportSucceeded(:final recipe, :final relatedNames):
        await ImportResultHandler.openInEditor(
          context,
          recipe,
          relatedNames: relatedNames,
        );

      case ImportSucceededMultiple(:final recipes):
        await ImportResultHandler.pickAndSaveMultiple(
          context,
          viewModel,
          recipes,
        );

      case ImportNeedsUserHelp():
        await _showAssistedImportDialog(context, viewModel, result);

      case ImportAiNotRead(:final reason):
        final readWithAi = await askAboutAiReading(context, reason);
        if (!context.mounted) return;
        final next = readWithAi
            ? await viewModel.readWithAi()
            : await viewModel.goOnWithoutAi();
        if (!context.mounted) return;
        await _handleResult(context, viewModel, next);

      case ImportRateLimited(:final rateLimitResult):
        await _showRateLimitDialog(context, viewModel, rateLimitResult);

      case ImportFailed():
        // Error is shown in UI — no additional action needed
        break;
    }
  }

  Future<void> _handleManualImport(
    BuildContext context,
    SmartImportViewModel viewModel,
  ) async {
    if (!viewModel.canImport) return;

    final isUrl = viewModel.detection?.isUrl == true;
    final recipe = await showAssistedImportDialog(
      context: context,
      extractedText: viewModel.input,
      sourceUrl: isUrl ? viewModel.input : null,
      source: isUrl ? ImportSource.url : ImportSource.text,
    );

    if (!context.mounted || recipe == null) return;
    await _saveAssisted(context, viewModel, recipe);
  }

  Future<void> _showAssistedImportDialog(
    BuildContext context,
    SmartImportViewModel viewModel,
    ImportNeedsUserHelp helpResult,
  ) async {
    // The page itself shows how: [_youTubeOutcome].
    if (viewModel.youTubeNeedingScreenshot != null) return;

    // With no text there is nothing to finish by hand, whatever the reason.
    if (helpResult.needsScreenshot || helpResult.extractedText.trim().isEmpty) {
      await _showNeedsScreenshotDialog(context, helpResult);
      return;
    }

    final recipe = await showAssistedImportDialog(
      context: context,
      extractedText: helpResult.extractedText,
      suggestedTitle: helpResult.suggestedTitle,
      thumbnailUrl: helpResult.thumbnailUrl,
      sourceUrl: helpResult.sourceUrl,
      // The needs-help fallback fires from the URL/video/social pipeline: a
      // present sourceUrl means a URL-origin import; its absence means the
      // extracted text came from a non-URL strategy (e.g. pasted text).
      source: helpResult.sourceUrl != null
          ? ImportSource.url
          : ImportSource.text,
      preDetectedIngredientLines: helpResult.likelyIngredientLines,
    );

    if (!context.mounted || recipe == null) return;
    await _saveAssisted(context, viewModel, recipe);
  }

  /// Saves an assisted import. A refused save is a failure snackbar whose
  /// Försök igen saves the same recipe again (P5-U06;
  /// content-style-guide.md:87-97).
  Future<void> _saveAssisted(
    BuildContext context,
    SmartImportViewModel viewModel,
    Recipe recipe, {
    bool askAboutDuplicate = true,
  }) async {
    // Asked before the save, after which the recipe would match itself.
    if (askAboutDuplicate &&
        !await ImportResultHandler.checkForDuplicates(context, recipe)) {
      return;
    }
    if (!context.mounted) return;
    final result = await viewModel.handleAssistedRecipe(recipe);
    if (!context.mounted) return;
    switch (result) {
      case ImportSucceeded(:final recipe):
        ImportResultHandler.navigateToRecipeEditor(context, recipe);
      case ImportFailed(:final message):
        SnackBarUtils.showFailure(
          context,
          what: message,
          action: FailureAction.retry(
            () => unawaited(
              _saveAssisted(
                context,
                viewModel,
                recipe,
                askAboutDuplicate: false,
              ),
            ),
          ),
        );
      case ImportNeedsUserHelp() ||
          ImportAiNotRead() ||
          ImportRateLimited() ||
          ImportSucceededMultiple():
        break;
    }
  }

  Future<void> _showNeedsScreenshotDialog(
    BuildContext context,
    ImportNeedsUserHelp helpResult,
  ) async {
    final action = await showButleryDialog<String>(
      context: context,
      builder: (dialogContext) => ButleryDialog.confirm(
        title: context.l10n.importPostNoRecipe,
        message: context.l10n.importPostNoRecipeDescription,
        primaryLabel: context.l10n.importPhotoImport,
        primaryIcon: ButleryIcons.camera,
        onPrimary: () => Navigator.of(dialogContext).pop('photo'),
      ),
    );

    if (!context.mounted || action != 'photo') return;

    _openPhotoImport(context);
  }

  Future<void> _showRateLimitDialog(
    BuildContext context,
    SmartImportViewModel viewModel,
    rateLimitResult,
  ) async {
    final action = await RateLimitDialog.show(
      context,
      rateLimitResult: rateLimitResult,
      onTryWithoutAi: () {},
      onManualImport: () {},
    );

    if (!context.mounted || action == null) return;

    switch (action) {
      case FallbackAction.skipLlm:
        final result = await viewModel.retryWithoutLlm();
        if (context.mounted && result is ImportSucceeded) {
          await ImportResultHandler.openInEditor(
            context,
            result.recipe,
            relatedNames: result.relatedNames,
          );
        }

      case FallbackAction.useUserAssisted:
        await _handleManualImport(context, viewModel);

      case FallbackAction.retryLater:
      case FallbackAction.useCache:
        // User chose to retry later or use cache — nothing to do
        break;
    }
  }
}
