/// What the import box does with what it reads: recipe text (pasted, shared or
/// from a photo) and the answers a link import gives.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import 'package:butlery/core/bootstrap/handlers/recipe_link_handler.dart';
import 'package:butlery/core/bootstrap/handlers/short_link.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/router/photo_part_route.dart';
import 'package:butlery/core/utils/external_link.dart';
import 'package:butlery/services/persistence/auto_save_manager.dart';
import 'package:butlery/services/auth/local_user_data_registry.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/parsing/parse_metadata.dart';
import 'package:butlery/services/import/models/import_result_v2.dart'
    show ImportErrorCode;
import 'package:butlery/services/import/models/rate_limit_models.dart';
import 'package:butlery/services/import/waiting_links_store.dart';
import 'package:butlery/viewmodels/import/background_import.dart';
import 'package:butlery/viewmodels/smart_import_viewmodel.dart';
import 'package:butlery/widgets/common/dialogs/rate_limit_dialog.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/import/assisted_import_dialog.dart';
import 'package:butlery/widgets/import/post_no_recipe_page.dart';
import 'package:butlery/widgets/import/youtube_import_outcomes.dart';
import 'package:butlery/core/keyboard/app_actions.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/analytics_service.dart';
import 'package:butlery/services/import/heirloom_bridge.dart';
import 'package:butlery/services/import/heirloom_uploader.dart';
import 'package:butlery/services/parsing/recipe_text_heuristic.dart';
import 'package:butlery/viewmodels/text_import_viewmodel.dart';
import 'package:butlery/views/smart_import/import_result_handler.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog.dart';
import 'package:butlery/widgets/import/ai_not_read_dialog.dart';
import 'package:butlery/widgets/import/batch_import_preview.dart';

/// Parses the recipe text in [viewModel] and takes the user on to the recipe.
abstract final class PastedTextImport {
  /// Typed text survives leaving the box (BUT-915), without any recipe link.
  static AutoSaveManager<String> draft() => AutoSaveManager<String>(
    storageKey: LocalUserDataRegistry.textImportDraftKey,
    encode: withoutRecipeLinks,
    decode: (raw) => raw,
    logLabel: 'SmartImportView',
  );

  /// [onParsed] runs once the text has given a recipe, before the user is
  /// taken on, so the box can drop its saved draft.
  ///
  /// [confirmNonRecipe] is false for text that arrived from outside the box,
  /// which the user did not type.
  static Future<void> run(
    BuildContext context,
    TextImportViewModel viewModel, {
    required Future<void> Function() onParsed,
    bool confirmNonRecipe = true,
  }) async {
    // A cheap recipe-likeness gate. The user can always go on anyway.
    if (confirmNonRecipe &&
        !RecipeTextHeuristic.looksLikeRecipe(viewModel.inputText)) {
      final proceed = await _confirmNonRecipe(context);
      if (!proceed) {
        ServiceLocator.tryGet<AnalyticsService>()?.import
            .logWarnDialogCancelled(source: 'text_paste');
        return;
      }
      if (!context.mounted) return;
    }

    var success = await viewModel.parseText();
    if (!context.mounted) return;
    success = await _askAboutAi(context, viewModel) ?? success;
    if (!context.mounted) return;

    // The box shows the view model's error itself.
    if (!success) return;
    await onParsed();
    if (!context.mounted) return;

    if (viewModel.hasMultipleParsedRecipes) {
      await _pickAndSaveMultiple(context, viewModel);
      return;
    }

    await ImportResultHandler.openInForm(
      context,
      viewModel.parsedRecipe,
      relatedRecipeNames: viewModel.relatedRecipeNames,
      prepareUpdate: _pendingScan([?viewModel.parsedRecipe?.id]),
    );
  }

  /// Asks when the text needed AI and AI did not read it. Null when there was
  /// nothing to ask about, otherwise whether the text gave a recipe in the end.
  static Future<bool?> _askAboutAi(
    BuildContext context,
    TextImportViewModel viewModel,
  ) async {
    bool? success;
    while (true) {
      final reason = viewModel.aiNotRead;
      if (reason == null || !context.mounted) break;
      final readWithAi = await askAboutAiReading(context, reason);
      if (!context.mounted) break;
      success = readWithAi
          ? await viewModel.readWithAi()
          : viewModel.goOnWithoutAi();
      if (viewModel.hasError) break;
    }
    return success;
  }

  static Future<void> _pickAndSaveMultiple(
    BuildContext context,
    TextImportViewModel viewModel,
  ) async {
    final selected = await Navigator.push<List<Recipe>>(
      context,
      MaterialPageRoute(
        builder: (_) => BatchImportPreview(
          recipes: viewModel.parsedRecipes,
          backTo: context.l10n.importRecipeTitle,
        ),
      ),
    );
    if (!context.mounted || selected == null || selected.isEmpty) return;

    final wrote = await ImportResultHandler.saveTicked(
      context,
      ticked: selected,
      parsed: viewModel.parsedRecipes,
      save: viewModel.saveSelectedRecipes,
      prepareUpdate: _pendingScan(viewModel.parsedRecipes.map((r) => r.id)),
      saveError: () => viewModel.error ?? context.l10n.recipeSaveFailed,
    );
    // Land on the recipe list, where the batch just saved shows.
    if (context.mounted && wrote) {
      AppActions.returnToHome(Navigator.of(context, rootNavigator: true));
    }
  }

  /// Attaches a heirloom scan handed over by the photo screen to a stored
  /// recipe that the import replaces or is merged into. It is bound to the
  /// parsed ids, so it is looked up by those and not by the stored one.
  static Future<Recipe?> Function(Recipe)? _pendingScan(
    Iterable<String> parsedIds,
  ) {
    final pending = ServiceLocator.tryGet<HeirloomBridge>()?.draftFor(
      parsedIds,
    );
    if (pending == null) return null;
    return (recipe) async =>
        ServiceLocator.tryGet<HeirloomUploader>()?.attachTo(
          recipe,
          pending.draft,
        );
  }

  static Future<bool> _confirmNonRecipe(BuildContext context) async {
    final result = await showButleryDialog<bool>(
      context: context,
      builder: (dialogContext) => ButleryDialog.confirm(
        title: dialogContext.l10n.importNotRecipeTitle,
        message: dialogContext.l10n.importNotRecipeBody,
        primaryLabel: dialogContext.l10n.importNotRecipeConfirm,
      ),
    );
    return result ?? false;
  }
}

/// The answers a link import gives, and what the box does with each.
abstract final class LinkImportFlow {
  /// The page a link that gave no recipe ends on, or null for every other
  /// state. [onPasteText] and [onSaved] act on the field of the box.
  static Widget? outcomePage(
    BuildContext context,
    SmartImportViewModel viewModel, {
    required VoidCallback onRetry,
    required ValueChanged<String> onPasteText,
    required VoidCallback onSaved,
    ValueChanged<String>? onPickScreenshot,
    VoidCallback? onDismiss,
  }) {
    void pick(String url) {
      if (onPickScreenshot != null) {
        onPickScreenshot(url);
      } else {
        openPhotoImport(context, videoUrl: url);
      }
    }

    final post = viewModel.postWithoutRecipe;
    if (post != null) {
      return PostWithoutRecipePage(
        url: post.url,
        site: post.site,
        onPickScreenshot: () => pick(post.url),
        onPasteText: () => onPasteText(post.url),
        onOpenPost: () => unawaited(_openPost(context, post.url)),
        onSaveForLater: () =>
            unawaited(_holdLink(context, post.given, onSaved)),
      );
    }
    final videoUrl = viewModel.youTubeNeedingScreenshot;
    if (videoUrl != null) {
      return YouTubeScreenshotHelp(
        videoUrl: videoUrl,
        onPickScreenshot: () => pick(videoUrl),
      );
    }
    return switch (viewModel.failureCode) {
      ImportErrorCode.videoNotFound => YouTubeImportError.videoMissing(
        onAction: onDismiss ?? () => Navigator.of(context).maybePop(),
      ),
      ImportErrorCode.youtubeUnavailable => YouTubeImportError.unavailable(
        onPickScreenshot: () => pick(viewModel.input.trim()),
        onAction: onRetry,
      ),
      _ => null,
    };
  }

  static Future<void> _openPost(BuildContext context, String url) async {
    final uri = Uri.tryParse(url);
    if (uri != null && await openExternalLink(uri)) return;
    if (!context.mounted) return;
    SnackBarUtils.showFailure(
      context,
      what: context.l10n.errorCouldNotOpenLink,
    );
  }

  static Future<void> _holdLink(
    BuildContext context,
    String url,
    VoidCallback onSaved,
  ) async {
    final added = await WaitingLinksStore().add(url, held: true);
    if (!context.mounted) return;
    switch (added) {
      case WaitingLinkAdd.added || WaitingLinkAdd.alreadyWaiting:
        onSaved();
        SnackBarUtils.showInfo(context, context.l10n.importPostLinkSaved);
      case WaitingLinkAdd.full:
        SnackBarUtils.showWarning(context, context.l10n.importWaitingFull);
      case WaitingLinkAdd.notALink || WaitingLinkAdd.notSaved:
        SnackBarUtils.showFailure(
          context,
          what: context.l10n.importPostLinkNotSaved,
        );
    }
  }

  static void openPhotoImport(BuildContext context, {String? videoUrl}) =>
      unawaited(
        Navigator.of(context).pushReplacementNamed(
          Routes.photoImport,
          arguments: PhotoContinuesImportRouteArgs(sourceUrl: videoUrl),
        ),
      );

  /// P5-U06: the error's other ways to the same recipe
  static void openRoute(
    BuildContext context,
    ImportRoute route, {
    required VoidCallback onPaste,
  }) {
    switch (route) {
      case ImportRoute.photo:
        unawaited(Navigator.pushNamed(context, Routes.photoImport));
      case ImportRoute.pasteText:
        onPaste();
      case ImportRoute.manual:
        unawaited(Navigator.pushNamed(context, Routes.manualEntry));
    }
  }

  /// One link is fetched at a time: [link] goes to "Väntar" to wait its turn.
  static Future<void> queueLink(BuildContext context, String link) async {
    if (openPastedRecipeLink(context, link)) return;
    final added = await WaitingLinksStore().add(link);
    if (!context.mounted) return;
    switch (added) {
      case WaitingLinkAdd.added || WaitingLinkAdd.alreadyWaiting:
        SnackBarUtils.showInfo(context, context.l10n.importWaitingQueued);
      case WaitingLinkAdd.full:
        SnackBarUtils.showWarning(context, context.l10n.importWaitingFull);
      case WaitingLinkAdd.notALink || WaitingLinkAdd.notSaved:
        break;
    }
  }

  static Future<void> offerClipboard(
    BuildContext context,
    SmartImportViewModel viewModel,
    ValueChanged<String> onUse,
  ) async {
    await viewModel.checkClipboardForUrl();
    final url = viewModel.clipboardUrl;
    if (url == null || !context.mounted) return;
    SnackBarUtils.showInfo(
      context,
      context.l10n.importClipboardUrlDetected,
      actionLabel: context.l10n.importClipboardUseUrl,
      onAction: () {
        if (!context.mounted) return;
        onUse(url);
        viewModel.clearClipboardSuggestion();
      },
      duration: SnackBarConfig.normalDuration,
    );
  }

  static Future<void> handleResult(
    BuildContext context,
    BackgroundImport job,
    SmartImportResult result, {
    required Future<void> Function() onRead,
    required VoidCallback forgetInput,
  }) async {
    final viewModel = job.viewModel;
    switch (result) {
      case ImportSucceeded(:final recipe, :final relatedNames):
        await onRead();
        if (!context.mounted) return;
        if (result.commentsOmitted) {
          SnackBarUtils.showInfo(
            context,
            context.l10n.importReaderCommentsOmitted,
          );
        }
        await ImportResultHandler.openInEditor(
          context,
          recipe,
          relatedNames: relatedNames,
        );
      case ImportRecipeLink(:final code):
        forgetInput();
        openLinkedRecipe(Navigator.of(context), code);
      case ImportSucceededMultiple(:final recipes):
        await ImportResultHandler.pickAndSaveMultiple(
          context,
          viewModel,
          recipes,
        );
      case ImportNeedsUserHelp():
        await askForHelp(context, viewModel, result);
      case ImportAiNotRead(:final reason):
        final readWithAi = await askAboutAiReading(context, reason);
        if (!context.mounted) return;
        // The next answer comes back as this one did.
        await (readWithAi ? job.readWithAi() : job.goOnWithoutAi());
      case ImportRateLimited(:final rateLimitResult):
        await showRateLimitDialog(context, job, rateLimitResult);
      case ImportSavedForLater():
        forgetInput();
        SnackBarUtils.showInfo(context, context.l10n.importWaitingSaved);
      case ImportFailed():
        // Error is shown in UI — no additional action needed
        break;
    }
  }

  static Future<void> handleManualImport(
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
    await saveAssisted(context, viewModel, recipe);
  }

  static Future<void> askForHelp(
    BuildContext context,
    SmartImportViewModel viewModel,
    ImportNeedsUserHelp helpResult,
  ) async {
    // The page itself shows how: [outcomePage].
    if (viewModel.youTubeNeedingScreenshot != null ||
        viewModel.postWithoutRecipe != null) {
      return;
    }
    // With no text there is nothing to finish by hand, whatever the reason.
    if (helpResult.needsScreenshot || helpResult.extractedText.trim().isEmpty) {
      await showNeedsScreenshotDialog(context, helpResult);
      return;
    }

    final recipe = await finishByHand(context, helpResult);
    if (!context.mounted || recipe == null) return;
    await saveAssisted(context, viewModel, recipe);
  }

  /// In onboarding the result goes to the form before any save.
  static Future<Recipe?> finishByHand(
    BuildContext context,
    ImportNeedsUserHelp helpResult,
  ) => showAssistedImportDialog(
    context: context,
    extractedText: helpResult.extractedText,
    suggestedTitle: helpResult.suggestedTitle,
    thumbnailUrl: helpResult.thumbnailUrl,
    sourceUrl: helpResult.sourceUrl,
    // The needs-help fallback fires from the URL/video/social pipeline: a
    // present sourceUrl means a URL-origin import; its absence means the
    // extracted text came from a non-URL strategy (e.g. pasted text).
    source: helpResult.sourceUrl != null ? ImportSource.url : ImportSource.text,
    preDetectedIngredientLines: helpResult.likelyIngredientLines,
  );

  /// Saves an assisted import. A refused save is a failure snackbar whose
  /// Försök igen saves the same recipe again (P5-U06;
  /// content-style-guide.md, errors).
  static Future<void> saveAssisted(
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
              saveAssisted(
                context,
                viewModel,
                recipe,
                askAboutDuplicate: false,
              ),
            ),
          ),
        );
      case ImportNeedsUserHelp() ||
          ImportRecipeLink() ||
          ImportSavedForLater() ||
          ImportAiNotRead() ||
          ImportRateLimited() ||
          ImportSucceededMultiple():
        break;
    }
  }

  static Future<void> showNeedsScreenshotDialog(
    BuildContext context,
    ImportNeedsUserHelp helpResult, {
    VoidCallback? onPhoto,
  }) async {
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

    if (onPhoto != null) {
      onPhoto();
    } else {
      openPhotoImport(context);
    }
  }

  static Future<void> showRateLimitDialog(
    BuildContext context,
    BackgroundImport job,
    RateLimitDenied rateLimitResult,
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
        // The answer comes back through the job, which outlives the box.
        await job.retryWithoutLlm();

      case FallbackAction.useUserAssisted:
        await handleManualImport(context, job.viewModel);

      case FallbackAction.retryLater:
      case FallbackAction.useCache:
        // User chose to retry later or use cache — nothing to do
        break;
    }
  }
}
