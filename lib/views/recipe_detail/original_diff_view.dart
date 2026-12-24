import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/borrowed_image.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/viewmodels/recipe_compare_viewmodel.dart';
import 'package:butlery/widgets/common/buttons/hero_button.dart';
import 'package:butlery/widgets/common/indicators/plate_line.dart';
import 'package:butlery/widgets/common/layout/butlery_page.dart';
import 'package:butlery/widgets/recipe/compared_recipe.dart';
import 'package:flutter/material.dart';

/// The user's recipe with the original's differences marked where they stand.
/// Nothing is chosen from the start, and the chosen rows are saved together.
/// Closes with true when they were saved.
class OriginalDiffView extends StatelessWidget {
  const OriginalDiffView({required this.viewModel, super.key});

  static const updateKey = ValueKey('originalDiff.update');

  /// Owned by the page that opened this one, and has read the original.
  final RecipeCompareViewModel viewModel;

  Future<void> _save(BuildContext context) async {
    final outcome = await viewModel.saveChosen();
    if (!context.mounted) return;
    final l = context.l10n;
    switch (outcome) {
      case OriginalSaveOutcome.saved:
      // The app's own conflict notice tells whose version was kept.
      case OriginalSaveOutcome.otherVersionKept:
        Navigator.of(context).pop(true);
      case OriginalSaveOutcome.changedMeanwhile:
        SnackBarUtils.showInfo(context, l.recipeDiffChangedMeanwhile);
      case OriginalSaveOutcome.failed:
        SnackBarUtils.showFailure(
          context,
          what: l.recipeDiffSaveFailed,
          preserved: l.recipeCompareUnchanged,
        );
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: viewModel,
    builder: (context, _) {
      final l = context.l10n;
      final diff = viewModel.diff!;
      final chosen = viewModel.chosenCount;
      return PopScope(
        // Leaving in the middle of a save would leave the user without Ångra.
        canPop: !viewModel.isSaving,
        child: ButleryPage.undersida(
          title: l.recipeDiffTitle,
          secondaryLine: sourceSiteName('https://${viewModel.host.orEmpty()}'),
          body: ComparedRecipe(
            intro: diff.isEmpty
                ? l.recipeCompareNoDifferences
                : l.recipeDiffIntro(diff.differences.length),
            about: diff.fieldDifferences,
            ingredients: diff.ingredientRows,
            steps: diff.stepRows,
            isChosen: viewModel.isChosen,
            onChoose: viewModel.choose,
          ),
          bottomNavigationBar: Material(
            color: Theme.of(context).colorScheme.surface,
            elevation: AppDimensions.elevationMedium,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(AppDimensions.space16),
                child: FormButton(
                  key: updateKey,
                  label: chosen == 0
                      ? l.recipeDiffUpdate
                      : l.recipeDiffUpdateRows(chosen),
                  expand: true,
                  busy: viewModel.isSaving,
                  onPressed: chosen == 0
                      ? null
                      : viewModel.isSaving
                      ? PlateLineButton.ignore
                      : () => _save(context),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
