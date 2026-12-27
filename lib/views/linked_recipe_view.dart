import 'dart:async';

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/recipe/linked_recipe.dart';
import 'package:butlery/viewmodels/linked_recipe_viewmodel.dart';
import 'package:butlery/views/recipe_detail/linked_recipe_parts.dart';
import 'package:butlery/views/recipe_detail_view.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/layout/butlery_page.dart';
import 'package:butlery/widgets/common/state_widget.dart';

/// Where an open recipe link lands (BUT-681): the recipe page, or what stopped
/// the link from opening.
class LinkedRecipeView extends StatefulWidget {
  const LinkedRecipeView({required this.code, super.key});

  final String code;

  @override
  State<LinkedRecipeView> createState() => _LinkedRecipeViewState();
}

class _LinkedRecipeViewState extends State<LinkedRecipeView> {
  late final LinkedRecipeViewModel _viewModel = LinkedRecipeViewModel(
    code: widget.code,
  );

  @override
  void initState() {
    super.initState();
    unawaited(_viewModel.open());
  }

  @override
  void dispose() {
    _viewModel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _viewModel,
    builder: (context, _) {
      final linked = _viewModel.linked;
      if (linked == null) return _waiting(context);
      if (linked.isOwn) return RecipeDetailView(recipe: linked.recipe);
      return RecipeDetailView(
        recipe: linked.recipe,
        readOnly: true,
        link: OpenRecipeLink(code: widget.code, photoUrl: linked.photoUrl),
      );
    },
  );

  Widget _waiting(BuildContext context) {
    final l10n = context.l10n;
    Widget stopped(
      IconData icon,
      String title,
      String body, {
      bool canRetry = true,
    }) => StateWidget.empty(
      icon: icon,
      title: title,
      subtitle: body,
      actionLabel: canRetry ? l10n.commonRetry : null,
      onAction: canRetry ? () => unawaited(_viewModel.open()) : null,
    );

    return ButleryPage.undersida(
      title: l10n.linkedRecipePageTitle,
      body: switch (_viewModel.failure) {
        null => StateWidget.loading(message: l10n.linkedRecipeLoading),
        LinkedRecipeFailure.gone => stopped(
          ButleryIcons.link,
          l10n.linkedRecipeGoneTitle,
          l10n.linkedRecipeGoneBody,
          canRetry: false,
        ),
        LinkedRecipeFailure.offline => stopped(
          ButleryIcons.wifiOff,
          l10n.linkedRecipeOfflineTitle,
          l10n.linkedRecipeOfflineBody,
        ),
        LinkedRecipeFailure.rateLimited => stopped(
          ButleryIcons.clock,
          l10n.linkedRecipeRateTitle,
          l10n.linkedRecipeRateBody,
        ),
        LinkedRecipeFailure.signedOut || LinkedRecipeFailure.other => stopped(
          ButleryIcons.triangleAlert,
          l10n.linkedRecipeErrorTitle,
          l10n.linkedRecipeErrorBody,
        ),
      },
    );
  }
}
