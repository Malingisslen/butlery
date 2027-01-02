/// Import first recipe page for the onboarding wizard.
/// Provides inline URL import instead of navigating to a separate screen.
import 'dart:async';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/router/photo_part_route.dart';
import 'package:butlery/core/router/shared_import_route.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/views/smart_import/import_flows.dart';
import 'package:butlery/views/smart_import/import_widgets.dart';
import 'package:butlery/views/smart_import/import_result_handler.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:butlery/viewmodels/recipe_form/clip_description.dart';
import 'package:butlery/core/bootstrap/handlers/recipe_link_handler.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/data/recipes/recipe_seeds.dart';
import 'package:butlery/services/analytics/analytics_events.dart';
import 'package:butlery/services/analytics_service.dart';
import 'package:butlery/services/import/gap_text_reader.dart'
    show isPlaceholderTitle;
import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/viewmodels/onboarding_viewmodel.dart';
import 'package:butlery/viewmodels/smart_import_viewmodel.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/theme/components/input_themes.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/input/styled_input.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/press_fill.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/widgets/common/surfaces/butlery_card_surface.dart';
import 'package:butlery/widgets/import/ai_not_read_dialog.dart';
import 'package:butlery/widgets/onboarding/onboarding_parts.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';

class OnboardingImportPage extends StatelessWidget {
  const OnboardingImportPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => SmartImportViewModel(
        importManager: ServiceLocator.get<ImportManager>(),
      ),
      child: const _OnboardingImportContent(),
    );
  }
}

class _OnboardingImportContent extends StatefulWidget {
  const _OnboardingImportContent();

  @override
  State<_OnboardingImportContent> createState() =>
      _OnboardingImportContentState();
}

class _OnboardingImportContentState extends State<_OnboardingImportContent> {
  final _urlController = TextEditingController();
  bool _fromClipboard = false;
  String? _postSource;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final viewModel = context.read<SmartImportViewModel>();
      await viewModel.checkClipboardForUrl();
      if (!mounted) return;
      final url = viewModel.clipboardUrl;
      if (url != null &&
          _urlController.text.isEmpty &&
          !viewModel.isImporting) {
        setState(() => _fromClipboard = true);
        _urlController.text = url;
        viewModel.updateInput(url);
      }
    });
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    final viewModel = context.watch<SmartImportViewModel>();
    final outcome = LinkImportFlow.outcomePage(
      context,
      viewModel,
      onRetry: () => unawaited(_handleImport(viewModel)),
      onDismiss: () => _clear(viewModel),
      onSaved: () => _clear(viewModel),
      onPickScreenshot: _openPhoto,
      onPasteText: (url) => unawaited(_pastePost(viewModel, url)),
    );
    if (outcome != null) {
      return Column(
        children: [
          Expanded(child: outcome),
          ButleryTextButton(
            label: l10n.onboardingImportOtherLink,
            onPressed: () => _clear(viewModel),
          ),
        ],
      );
    }
    final failure = viewModel.phase == ImportPhase.error
        ? viewModel.error
        : null;

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OnboardingIntro(
            title: l10n.onboardingImportTitle,
            description: l10n.onboardingImportDescription,
          ),
          const SizedBox(height: AppDimensions.space24),

          _ImportCard(
            icon: ButleryIcons.link,
            title: l10n.onboardingImportLinkCardTitle,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (viewModel.isImporting)
                  ImportRunningSection(
                    viewModel: viewModel,
                    onCancel: viewModel.cancelImport,
                    onContinue: null,
                  )
                else
                  StyledInput(
                    controller: _urlController,
                    hint: l10n.onboardingImportUrlTitle,
                    semanticLabel: l10n.onboardingImportLinkCardTitle,
                    suffixIcon: ButleryTextButton(
                      label: l10n.commonPaste,
                      dense: true,
                      onPressed: () => _pasteFromClipboard(viewModel),
                    ),
                    onChanged: (value) {
                      if (value.isEmpty || importLinkIn(value) != null) {
                        _postSource = null;
                      }
                      _fromClipboard = false;
                      viewModel.updateInput(value);
                    },
                    keyboardType: TextInputType.url,
                    textInputAction: TextInputAction.go,
                    onSubmitted: (_) => _handleImport(viewModel),
                  ),
                if (_fromClipboard) ...[
                  const SizedBox(height: AppDimensions.space8),
                  Row(
                    children: [
                      ButleryIcon(
                        ButleryIcons.info,
                        size: AppDimensions.iconSizeS,
                        color: cs.onSurfaceVariant,
                      ),
                      const SizedBox(width: AppDimensions.space8),
                      Expanded(
                        child: Text(
                          l10n.onboardingImportFromClipboard,
                          style: InputThemes.helperText.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                // The button shows once there is a link to import.
                if (viewModel.canImport && !viewModel.isImporting) ...[
                  const SizedBox(height: AppDimensions.space12),
                  ActionButtons.outlinedButton(
                    context,
                    label: l10n.importRecipeTitle,
                    loadingText: viewModel.progressMessage,
                    icon: ButleryIcons.download,
                    isLoading: viewModel.isImporting,
                    onPressed: viewModel.canImport
                        ? () => _handleImport(viewModel)
                        : null,
                    isExpanded: true,
                  ),
                ],
              ],
            ),
          ),

          // Success state
          if (viewModel.phase == ImportPhase.complete &&
              viewModel.importedRecipe != null) ...[
            const SizedBox(height: AppDimensions.space16),
            Container(
              padding: const EdgeInsets.all(AppDimensions.space12),
              decoration: BoxDecoration(
                color: context.modeColors.surfaceTintSuccess,
                borderRadius: BorderRadius.circular(AppDimensions.radiusCard),
              ),
              child: Row(
                children: [
                  ButleryIcon(
                    ButleryIcons.circleCheck,
                    color: context.modeColors.onSuccessContainer,
                  ),
                  const SizedBox(width: AppDimensions.space8),
                  Expanded(
                    child: Text(
                      isPlaceholderTitle(viewModel.importedRecipe!.title)
                          ? l10n.importedRecipeLabel
                          : viewModel.importedRecipe!.title,
                      style: AppTextStyles.titleMedium,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ],

          if (failure != null) ...[
            const SizedBox(height: AppDimensions.space16),
            Text(
              failure,
              style: AppTextStyles.bodySmall.copyWith(color: cs.error),
            ),
            const SizedBox(height: AppDimensions.space4),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: ButleryTextButton(
                label: l10n.commonRetry,
                icon: ButleryIcons.refreshCw,
                onPressed: () => _handleImport(viewModel),
              ),
            ),
          ],

          const SizedBox(height: AppDimensions.space12),

          // The photo import still navigates.
          _ImportCard(
            icon: ButleryIcons.camera,
            title: l10n.onboardingImportPhotoCardTitle,
            description: l10n.onboardingImportPhotoDescription,
            onTap: () {
              Navigator.of(context).pushNamed(Routes.photoImport);
            },
          ),

          const SizedBox(height: AppDimensions.space12),

          // Malin 2026-12-20: a new user can start with Butlery's own recipes.
          _ImportCard(
            icon: ButleryIcons.archive,
            title: l10n.onboardingImportArchiveCardTitle,
            description: l10n.onboardingImportArchiveDescription,
            onTap: () {
              Navigator.of(context).pushNamed(Routes.importFromArchive);
            },
          ),

          const SizedBox(height: AppDimensions.space16),
          Text(
            l10n.onboardingImportSkipNote(
              onboardingCountKey(RecipeSeeds.allRecipes.length),
              RecipeSeeds.allRecipes.length,
            ),
            style: AppTextStyles.bodyMedium.copyWith(
              color: cs.onSurfaceVariant,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _pasteFromClipboard(SmartImportViewModel viewModel) async {
    final clipboardData = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted || clipboardData?.text == null) return;
    setState(() => _fromClipboard = false);
    _postSource = null;
    _urlController.text = clipboardData!.text!;
    viewModel.updateInput(clipboardData.text!);
  }

  void _clear(SmartImportViewModel vm) {
    _postSource = null;
    _fromClipboard = false;
    _urlController.clear();
    vm.clearInput();
  }

  void _openPhoto(String url) {
    unawaited(
      Navigator.of(context).pushNamed(
        Routes.photoImport,
        arguments: PhotoContinuesImportRouteArgs(sourceUrl: url),
      ),
    );
  }

  Future<void> _pastePost(SmartImportViewModel vm, String url) async {
    final text = ((await Clipboard.getData(
      Clipboard.kTextPlain,
    ))?.text).orEmpty().trim();
    if (!mounted) return;
    _clear(vm);
    _postSource = url;
    if (text.isNotEmpty && importLinkIn(text) != text) {
      _urlController.text = text;
      vm.updateInput(text);
    }
  }

  Future<void> _handleImport(SmartImportViewModel viewModel) async {
    if (viewModel.isImporting || !viewModel.canImport) return;
    FocusScope.of(context).unfocus();
    // BUT-545: dedicated onboarding-import outcome events. Fire attempted
    // before the import call so we count attempts even when the network
    // request never resolves.
    AnalyticsService.tryLog(AnalyticsEvents.onboardingImportAttempted);

    var result = await viewModel.startImport();
    while (result is ImportAiNotRead) {
      if (!mounted) return;
      final readWithAi = await askAboutAiReading(context, result.reason);
      if (!mounted) return;
      result = readWithAi
          ? await viewModel.readWithAi()
          : await viewModel.goOnWithoutAi();
    }
    if (!mounted) return;

    if (result is ImportRecipeLink) {
      // Opening it here would cover the introduction.
      holdRecipeLink(result.code);
      _urlController.clear();
      viewModel.clearInput();
      setState(() => _fromClipboard = false);
      SnackBarUtils.showInfo(context, context.l10n.onboardingImportLinkHeld);
    } else if (result is ImportSavedForLater) {
      _urlController.clear();
      setState(() => _fromClipboard = false);
      SnackBarUtils.showInfo(context, context.l10n.importWaitingSaved);
    } else if (result is ImportNeedsUserHelp) {
      if (viewModel.postWithoutRecipe != null ||
          viewModel.youTubeNeedingScreenshot != null) {
        return;
      }
      if (result.needsScreenshot || result.extractedText.trim().isEmpty) {
        final source = result.sourceUrl ?? viewModel.input;
        await LinkImportFlow.showNeedsScreenshotDialog(
          context,
          result,
          onPhoto: () => _openPhoto(source),
        );
        return;
      }
      final assisted = await LinkImportFlow.finishByHand(context, result);
      if (mounted && assisted != null) await _edit(assisted);
    } else if (result is ImportSucceeded) {
      await _edit(result.recipe);
    }
  }

  Future<void> _edit(Recipe imported) async {
    final recipe = _postSource == null
        ? imported
        : imported.copyWith(sourceUrl: _postSource);
    AnalyticsService.tryLog(
      AnalyticsEvents.onboardingImportSucceeded,
      parameters: {'recipe_title_length': recipe.title.length},
    );
    // Mark on the wizard VM so completeOnboarding doesn't fire skipped.
    // Read via Provider — the OnboardingImportPage is rendered inside the
    // OnboardingView's ChangeNotifierProvider scope.
    try {
      context.read<OnboardingViewModel>().markOnboardingImportSucceeded();
    } catch (_) {
      // Standalone page (not inside the wizard) — nothing to mark.
    }
    // Stays on this page whatever the answer, so the wizard goes on.
    final isNew = await ImportResultHandler.checkForDuplicates(
      context,
      recipe,
      stayHere: true,
    );
    if (!isNew || !mounted) return;
    // The manualEntry route reads 'initialRecipe' (see app_router.dart) —
    // 'recipe' was silently dropped, opening the editor blank.
    Navigator.of(context).pushNamed(
      Routes.manualEntry,
      arguments: {
        'isTemplate': true,
        'initialRecipe': recipe.copyWith(
          description: clipDescription(recipe.description),
        ),
        // Keep the wizard flow: save pops back here, not out to a recipe detail.
        'navigateToDetailOnSave': false,
      },
    );
  }
}

class _ImportCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? description;
  final Widget? child;
  final VoidCallback? onTap;

  const _ImportCard({
    required this.icon,
    required this.title,
    this.description,
    this.child,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final head = Row(
      children: [
        ButleryIcon(icon, size: AppDimensions.iconSizeM, color: cs.onSurface),
        const SizedBox(width: AppDimensions.space12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: AppTextStyles.titleMedium.copyWith(color: cs.onSurface),
              ),
              if (description != null)
                Text(
                  description!,
                  style: InputThemes.helperText.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
        if (onTap != null) const ButleryChevron(),
      ],
    );
    final content = Padding(
      padding: const EdgeInsets.all(AppDimensions.space16),
      child: child == null
          ? head
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                head,
                const SizedBox(height: AppDimensions.space12),
                child!,
              ],
            ),
    );
    final card = ButleryCardSurface(
      child: Material(
        type: MaterialType.transparency,
        child: onTap == null
            ? content
            : PressFill(
                surface: PressSurface.base,
                child: InkWell(
                  onTap: onTap,
                  borderRadius: BorderRadius.circular(AppDimensions.radiusCard),
                  child: content,
                ),
              ),
      ),
    );
    if (onTap == null) return card;
    return Semantics(
      button: true,
      label: title,
      excludeSemantics: true,
      onTap: onTap,
      child: card,
    );
  }
}
