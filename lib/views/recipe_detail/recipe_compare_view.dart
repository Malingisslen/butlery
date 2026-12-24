import 'dart:async';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/borrowed_image.dart';
import 'package:butlery/core/utils/contextual_time_formatter.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/recipe/source_artefact.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/recipe_compare_viewmodel.dart';
import 'package:butlery/views/recipe_detail/original_diff_view.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/layout/butlery_page.dart';
import 'package:butlery/widgets/common/navigation/underline_tabs.dart';
import 'package:butlery/widgets/common/state_widget.dart';
import 'package:butlery/widgets/recipe/compared_recipe.dart';
import 'package:butlery/widgets/recipe/original_web_page.dart';
import 'package:butlery/widgets/recipe/recipe_source_card.dart';
import 'package:flutter/material.dart';

/// The recipe beside its original, one tab each. The original is fetched the
/// first time its tab is opened.
class RecipeCompareView extends StatefulWidget {
  const RecipeCompareView({
    required this.recipe,
    required this.canEdit,
    this.pageBuilder = OriginalWebPage.build,
    this.canShowPages,
    super.key,
  });

  final Recipe recipe;

  /// The recipe is the user's own: only then can rows be taken over from the
  /// original, and only the owner has the page's saved text.
  final bool canEdit;

  final OriginalPageBuilder pageBuilder;

  /// Whether this device can show a web page in the app; asked of the platform
  /// when null.
  final bool? canShowPages;

  /// Gives the way back when rows were taken over, else null.
  static Future<OriginalUndo?> open(
    BuildContext context, {
    required Recipe recipe,
    required bool canEdit,
  }) => Navigator.of(context).push<OriginalUndo>(
    MaterialPageRoute(
      builder: (_) => RecipeCompareView(recipe: recipe, canEdit: canEdit),
    ),
  );

  @override
  State<RecipeCompareView> createState() => _RecipeCompareViewState();
}

enum _Tab { mine, original }

class _RecipeCompareViewState extends State<RecipeCompareView> {
  late final RecipeCompareViewModel _vm;
  _Tab _tab = _Tab.mine;
  bool _originalOpened = false;

  @override
  void initState() {
    super.initState();
    _vm = RecipeCompareViewModel(
      recipe: widget.recipe,
      canEdit: widget.canEdit,
      recipeService: ServiceLocator.get<UnifiedRecipeService>(),
      importManager: ServiceLocator.get<ImportManager>,
      canShowPages: widget.canShowPages ?? OriginalWebPage.isSupported,
    );
  }

  @override
  void dispose() {
    _vm.dispose();
    super.dispose();
  }

  void _select(_Tab tab) {
    setState(() {
      _tab = tab;
      _originalOpened |= tab == _Tab.original;
    });
    if (tab == _Tab.original) unawaited(_vm.loadSavedText());
  }

  void _openInBrowser(String url) =>
      RecipeSourceCard.launchSourceUrl(context, url, inAppBrowser: true);

  Future<void> _showDifferences() async {
    final outcome = await _vm.reread();
    if (!mounted) return;
    final l = context.l10n;
    switch (outcome) {
      case RereadOutcome.cancelled:
        return;
      case RereadOutcome.failed:
        SnackBarUtils.showFailure(
          context,
          what: _vm.rereadStoppedBy ?? l.recipeCompareRereadFailed,
          preserved: l.recipeCompareUnchanged,
        );
      case RereadOutcome.noDifferences:
        SnackBarUtils.showInfo(context, l.recipeCompareNoDifferences);
      case RereadOutcome.differences:
        final navigator = Navigator.of(context);
        final saved = await navigator.push<bool>(
          MaterialPageRoute(builder: (_) => OriginalDiffView(viewModel: _vm)),
        );
        if (saved == true && mounted) navigator.pop(_vm.undo);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _vm,
    builder: (context, _) {
      final l = context.l10n;
      final url = _vm.externalUrl;
      return ButleryPage.undersida(
        title: _vm.recipe.title,
        secondaryLine: sourceSiteName('https://${_vm.host.orEmpty()}'),
        actions: [
          if (url != null)
            AppIconButton(
              icon: ButleryIcons.externalLink,
              semanticLabel: l.recipeCompareOpenInBrowser,
              onPressed: () => _openInBrowser(url),
            ),
        ],
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            UnderlineTabs<_Tab>(
              values: _Tab.values,
              labelOf: (tab) => switch (tab) {
                _Tab.mine =>
                  widget.canEdit
                      ? l.recipeCompareTabMine
                      : l.recipeCompareTabRecipe,
                _Tab.original => l.recipeCompareTabOriginal,
              },
              selected: _tab,
              onChanged: _select,
            ),
            Expanded(
              // Both are kept, so that a page is not fetched anew at every
              // change of tab.
              child: IndexedStack(
                index: _tab.index,
                sizing: StackFit.expand,
                children: [
                  ComparedRecipe.plain(_vm.recipe),
                  if (_originalOpened)
                    _original(context)
                  else
                    const SizedBox.shrink(),
                ],
              ),
            ),
          ],
        ),
        bottomNavigationBar: _tab == _Tab.original && _vm.canReread
            ? _DifferencesBar(
                busy: _vm.isRereading,
                onPressed: _showDifferences,
              )
            : null,
      );
    },
  );

  Widget _original(BuildContext context) {
    final l = context.l10n;
    final page = _vm.page;
    if (page != null) {
      return widget.pageBuilder(
        context,
        page: page,
        onHost: _vm.showHost,
        onFailed: _vm.pageCouldNotBeShown,
      );
    }
    if (_vm.isReadingSavedText) {
      return StateWidget.loading(message: l.recipeCompareLoadingText);
    }
    final text = _vm.savedText;
    final url = _vm.externalUrl;
    if (text != null) {
      return _SavedOriginal(
        text: text,
        heading: _savedAs(context),
        savedAt: _vm.savedTextIsPage ? null : _vm.artefact?.fetchedAt,
        note: _vm.pageFailed
            ? l.recipeComparePageGone
            : url != null
            ? l.recipeCompareNotShownHere
            : null,
      );
    }
    return StateWidget.info(
      message: _vm.pageFailed || url == null
          ? l.recipeComparePageGoneNoText
          : l.recipeCompareNotShownHere,
      actionLabel: url == null ? null : l.recipeCompareOpenInBrowser,
      onAction: url == null ? null : () => _openInBrowser(url),
    );
  }

  String _savedAs(BuildContext context) {
    final l = context.l10n;
    if (_vm.savedTextIsPage) return l.sourceTextSavedLabel;
    return switch (_vm.artefact?.type) {
      SourceArtefactType.youtubeTranscript => l.recipeSourceTypeYoutube,
      SourceArtefactType.tiktokCaption => l.recipeSourceTypeTiktok,
      SourceArtefactType.instagramCaption => l.recipeSourceTypeInstagram,
      SourceArtefactType.textPaste => l.recipeSourceTypeTextPaste,
      SourceArtefactType.photoOcr => l.recipeSourceTypePhotoOcr,
      SourceArtefactType.voiceDictation => l.recipeSourceTypeVoiceDictation,
      SourceArtefactType.url || null => l.sourceTextSavedLabel,
    };
  }
}

class _DifferencesBar extends StatelessWidget {
  const _DifferencesBar({required this.busy, required this.onPressed});

  final bool busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Material(
      color: Theme.of(context).colorScheme.surface,
      elevation: AppDimensions.elevationMedium,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(AppDimensions.space16),
          child: ActionButtons.outlinedButton(
            context,
            label: l.recipeCompareShowDifferences,
            isExpanded: true,
            isLoading: busy,
            loadingText: l.recipeCompareRereading,
            onPressed: onPressed,
          ),
        ),
      ),
    );
  }
}

/// The text kept from the import, in place of a page that is not shown.
class _SavedOriginal extends StatelessWidget {
  const _SavedOriginal({
    required this.text,
    required this.heading,
    this.savedAt,
    this.note,
  });

  final String text;
  final String heading;
  final DateTime? savedAt;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.all(AppDimensions.space16),
      children: [
        if (note case final note?) ...[
          Text(
            note,
            style: AppTextStyles.bodyMedium.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppDimensions.space16),
        ],
        Semantics(
          header: true,
          child: Text(
            heading,
            style: AppTextStyles.titleBold.copyWith(color: cs.onSurface),
          ),
        ),
        if (savedAt case final at?)
          Text(
            context.l10n.recipeSourceCapturedAt(
              ContextualTimeFormatter.standard(
                at,
                localeName: Localizations.localeOf(context).toString(),
              ),
            ),
            style: AppTextStyles.bodySmall.copyWith(color: cs.onSurfaceVariant),
          ),
        const SizedBox(height: AppDimensions.space8),
        SelectableText(
          text,
          style: AppTextStyles.bodyMedium.copyWith(color: cs.onSurface),
        ),
      ],
    );
  }
}
