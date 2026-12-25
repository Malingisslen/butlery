import 'dart:async';

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/borrowed_image.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/import/background_import.dart';
import 'package:butlery/viewmodels/recipe_web_search_viewmodel.dart';
import 'package:butlery/views/smart_import/import_flows.dart';
import 'package:butlery/widgets/common/butlery_search_box.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/layout/butlery_page.dart';
import 'package:butlery/widgets/common/layout/word_fit.dart';
import 'package:butlery/widgets/common/state_widget.dart';
import 'package:butlery/widgets/common/surfaces/butlery_card_surface.dart';
import 'package:butlery/widgets/recipe/original_web_page.dart';

/// "Sök recept på nätet": a search engine and the pages it leads to, shown in
/// the app. A card offers the recipe once a page has one (variant B, Malin
/// 2026-12-24).
class RecipeWebSearchView extends StatefulWidget {
  const RecipeWebSearchView({this.viewModel, super.key});

  /// Tests give their own; the view disposes it either way.
  final RecipeWebSearchViewModel? viewModel;

  static bool get isAvailable =>
      OriginalWebPage.isSupported &&
      (ServiceLocator.tryGet<FeatureFlagService>()?.isEnabled(
            FeatureFlags.enableRecipeWebSearch,
          ) ??
          false);

  /// Gives the page whose recipe the user chose, or null.
  static Future<FoundRecipePage?> open(BuildContext context) =>
      Navigator.of(
        context,
      ).push<FoundRecipePage>(
        MaterialPageRoute(builder: (_) => const RecipeWebSearchView()),
      );

  /// Lets the user find a page and starts [job] on it. An import that began
  /// meanwhile goes first, and the page's link waits its turn.
  static Future<void> importInto(
    BuildContext context,
    BackgroundImport job, {
    required ValueChanged<String> onChosen,
    required Future<void> Function() onQueued,
    required bool Function() fieldIsEmpty,
  }) async {
    // A link in "Väntar" must not start behind the search.
    job.fieldInUse = true;
    final page = await open(context);
    if (!context.mounted) return;
    job.fieldInUse = !fieldIsEmpty();
    if (page == null) return;
    if (job.isOccupied) {
      await LinkImportFlow.queueLink(context, page.url);
      if (context.mounted) await onQueued();
      return;
    }
    onChosen(page.url);
    await job.start(pageHtml: page.html);
  }

  @override
  State<RecipeWebSearchView> createState() => _RecipeWebSearchViewState();
}

class _RecipeWebSearchViewState extends State<RecipeWebSearchView> {
  late final RecipeWebSearchViewModel _vm =
      widget.viewModel ?? RecipeWebSearchViewModel();
  final _words = TextEditingController();
  final _back = WebPageBack();

  @override
  void dispose() {
    _vm.dispose();
    _words.dispose();
    super.dispose();
  }

  bool _steppingBack = false;

  Future<void> _stepBack() async {
    // A second press during the first would close the import box as well.
    if (_steppingBack) return;
    _steppingBack = true;
    final stepped = await _back().catchError((Object _) => false);
    if (!mounted) return;
    if (stepped) {
      _steppingBack = false;
    } else {
      Navigator.of(context).pop();
    }
  }

  void _search(String words) {
    FocusScope.of(context).unfocus();
    _vm.searchFor(words);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _vm,
    builder: (context, _) {
      final l = context.l10n;
      final site = _vm.site;
      final found = _vm.found;
      return PopScope<FoundRecipePage>(
        canPop: _vm.start == null || _vm.failed,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) unawaited(_stepBack());
        },
        child: ButleryPage.undersida(
          title: site == null ? l.webSearchTitle : _nameOf(site),
          titleField: site == null
              ? ButlerySearchBox(
                  key: const ValueKey('web-search-field'),
                  controller: _words,
                  hintText: l.webSearchTitle,
                  autofocus: _vm.start == null,
                  onSubmitted: _search,
                )
              : null,
          // The card never lies on the page: a site puts its cookie buttons at
          // the bottom, and "no" must be as easy to reach as "yes".
          body: Column(
            children: [
              Expanded(child: _page(context)),
              if (found != null)
                Padding(
                  padding: const EdgeInsets.all(AppDimensions.space12),
                  child: _FoundCard(
                    title: found.recipe.title.isEmpty
                        ? _nameOf(site.orEmpty())
                        : found.recipe.title,
                    ingredients: found.recipe.ingredients,
                    // Past the PopScope, which steps back in the page.
                    onFetch: () => Navigator.of(context).pop(found),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );

  String _nameOf(String host) => sourceSiteName('https://$host') ?? host;

  Widget _page(BuildContext context) {
    final l = context.l10n;
    final start = _vm.start;
    if (start == null) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppDimensions.space32),
          child: Text(
            l.webSearchIntro,
            textAlign: TextAlign.center,
            style: AppTextStyles.bodyMedium.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }
    if (_vm.failed) {
      return StateWidget.error(
        message: l.webSearchFailed,
        actionLabel: l.commonRetry,
        onAction: _vm.retry,
      );
    }
    return OriginalWebPage(
      key: ValueKey(_vm.search),
      page: start,
      back: _back,
      loadingMessage: l.webSearchLoading,
      onHost: _vm.showHost,
      onPage: _vm.pageChanged,
      onRead: (url, html) => unawaited(_vm.pageRead(url, html)),
      onFailed: _vm.pageCouldNotBeShown,
      onRefused: (host) => SnackBarUtils.showInfo(
        context,
        l.webSearchNotHere(_nameOf(host)),
      ),
    );
  }
}

class _FoundCard extends StatelessWidget {
  const _FoundCard({
    required this.title,
    required this.ingredients,
    required this.onFetch,
  });

  final String title;
  final int ingredients;
  final VoidCallback onFetch;

  @override
  Widget build(BuildContext context) {
    // Said aloud when the card comes: it is not asked for.
    final recipe = Semantics(
      container: true,
      liveRegion: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.titleSmall,
          ),
          Text(
            context.l10n.importReviewIngredientCount(ingredients),
            style: AppTextStyles.captionBase.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
    final fetch = ActionButtons.primaryButton(
      context,
      key: const ValueKey('btn-web-search-fetch'),
      label: context.l10n.webSearchFetch,
      icon: ButleryIcons.download,
      onPressed: onFetch,
    );
    return ButleryCardSurface(
      key: const ValueKey('web-search-found'),
      padding: const EdgeInsets.all(AppDimensions.space12),
      child: isLargeText(context)
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppDimensions.space12,
              children: [recipe, fetch],
            )
          : Row(
              spacing: AppDimensions.space12,
              children: [
                Expanded(child: recipe),
                fetch,
              ],
            ),
    );
  }
}
