// Harnesses around Hem's selection widgets, so tests can drive them without
// the whole library screen. The header row carries only Avbryt; the actions live in the box at the bottom.

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/viewmodels/recipe_list_viewmodel.dart';
import 'package:butlery/views/mina_recept/selection_app_bar.dart';
import 'package:butlery/views/mina_recept/selection_box.dart';
import 'package:butlery/widgets/common/butlery_top_bar.dart';

PreferredSizeWidget buildMinaReceptSelectionAppBar(
  BuildContext context,
  RecipeListViewModel viewModel, {
  String? secondaryLine,
}) {
  return ButleryTopBar.rot(
    title: context.l10n.bulkSelectedCount(viewModel.selectedCount),
    titleStyle: const TextStyle(
      fontFeatures: [FontFeature.tabularFigures()],
    ),
    secondaryLine: secondaryLine,
    secondaryLineIsLive: false,
    leading: buildMinaReceptSelectionCancel(context, viewModel),
  );
}

/// A scaffold whose only content is the selection box, for tests that press
/// its buttons.
Widget buildMinaReceptSelectionBoxScaffold(RecipeListViewModel viewModel) {
  return Scaffold(
    bottomNavigationBar: MinaReceptSelectionBox(viewModel: viewModel),
  );
}
