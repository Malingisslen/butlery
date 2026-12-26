/// "När någon inte äter samma" under "Menyn" on Mitt hushåll (BUT-2488 del 5).
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/household.dart';
import 'package:butlery/viewmodels/family/meal_fit_viewmodel.dart';
import 'package:butlery/widgets/common/dialogs/confirmation_dialogs.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/list/butlery_radio_row.dart';

class MealFitSection extends StatelessWidget {
  const MealFitSection({required this.householdId, super.key});

  final String householdId;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      key: ValueKey(householdId),
      create: (_) => MealFitViewModel(householdId: householdId)..load(),
      child: const MealFitContent(),
    );
  }
}

/// The section body, public so a widget test can feed it a view model.
class MealFitContent extends StatelessWidget {
  const MealFitContent({super.key});

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<MealFitViewModel>();
    final fit = vm.fit;
    if (fit == null) return const SizedBox.shrink();
    final l10n = context.l10n;
    final enabled = vm.mayChange && !vm.isSaving;
    return RadioGroup<MealFit>(
      groupValue: fit,
      onChanged: (next) {
        if (next != null) _choose(context, vm, next);
      },
      child: ButleryListSection(
        title: l10n.mealFitHeading,
        rows: [
          ButleryRadioRow<MealFit>(
            title: l10n.mealFitAllTitle,
            subtitle: l10n.mealFitAllSubtitle,
            value: MealFit.allFit,
            enabled: enabled,
          ),
          ButleryRadioRow<MealFit>(
            title: l10n.mealFitPersonTitle,
            subtitle: l10n.mealFitPersonSubtitle,
            value: MealFit.personSwap,
            enabled: enabled,
          ),
          if (!vm.mayChange) ButleryListRow.note(label: l10n.mealFitAdultOnly),
        ],
      ),
    );
  }

  Future<void> _choose(
    BuildContext context,
    MealFitViewModel vm,
    MealFit next,
  ) async {
    if (next == vm.fit) return;
    final l10n = context.l10n;
    if (next == MealFit.personSwap) {
      final confirmed = await ConfirmationDialogs.showConfirmationDialog(
        context,
        title: l10n.mealFitConfirmTitle,
        message: l10n.mealFitConfirmBody,
        confirmText: l10n.mealFitConfirmButton,
      );
      if (!confirmed) return;
    }
    final saved = await vm.choose(next);
    if (!saved && context.mounted) {
      SnackBarUtils.showFailure(context, what: l10n.mealFitSaveFailed);
    }
  }
}
