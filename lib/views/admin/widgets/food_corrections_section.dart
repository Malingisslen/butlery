import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/captured_snackbars.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/admin/food_correction.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/utils/allergen_label.dart';
import 'package:butlery/viewmodels/admin/food_corrections_viewmodel.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/state_widget.dart';

/// The corrections people's apps have sent in, under the proposals (BUT-2483).
/// "Klar" removes one from the queue; nothing here changes the registry.
class FoodCorrectionsSection extends StatelessWidget {
  const FoodCorrectionsSection({required this.viewModel, super.key});

  final FoodCorrectionsViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, _) {
        final l10n = context.l10n;
        final vm = viewModel;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppDimensions.space16,
                AppDimensions.space16,
                AppDimensions.space16,
                AppDimensions.space4,
              ),
              child: Semantics(
                header: true,
                child: Text(
                  l10n.adminCorrectionsTitle,
                  style: AppTextStyles.titleMedium,
                ),
              ),
            ),
            if (!vm.hasLoaded || vm.isLoading)
              StateWidget.loading(message: l10n.adminIngredientsLoading)
            else if (vm.error != null)
              StateWidget.error(
                message: vm.error!,
                actionLabel: l10n.adminRefresh,
                onAction: vm.load,
              )
            else if (vm.items.isEmpty)
              Padding(
                padding: const EdgeInsets.all(AppDimensions.space16),
                child: Text(l10n.adminCorrectionsEmpty),
              )
            else
              for (final c in vm.items)
                _CorrectionRow(
                  key: ValueKey('correction-${c.id}'),
                  correction: c,
                  foodName: vm.foodNameOf(c),
                  busy: vm.isResolving(c.id),
                  onDone: () => _resolve(context, c.id),
                ),
          ],
        );
      },
    );
  }

  Future<void> _resolve(BuildContext context, String id) async {
    final failure = context.l10n.adminCorrectionsResolveFailed;
    final snackBars = CapturedSnackBars.capture(context);
    if (!await viewModel.resolve(id)) snackBars.showFailure(what: failure);
  }
}

class _CorrectionRow extends StatelessWidget {
  const _CorrectionRow({
    required this.correction,
    required this.foodName,
    required this.busy,
    required this.onDone,
    super.key,
  });

  final FoodCorrection correction;
  final String? foodName;
  final bool busy;
  final VoidCallback onDone;

  String _said(AppLocalizations l10n) {
    final c = correction;
    return switch (c.kind) {
      FoodCorrectionKind.ingredient => l10n.adminCorrectionsIs(c.target),
      FoodCorrectionKind.food =>
        foodName == null
            ? l10n.adminCorrectionsFoodNumber(c.target)
            : l10n.adminCorrectionsFoodName(foodName!),
      FoodCorrectionKind.allergen => l10n.adminCorrectionsChange(
        allergenLabel(l10n, c.target),
        _allergenState(l10n, c.from),
        _allergenState(l10n, c.to),
      ),
      FoodCorrectionKind.diet => l10n.adminCorrectionsChange(
        AllergenPreferenceOptions.getDietaryLabel(c.target),
        _dietState(l10n, c.from),
        _dietState(l10n, c.to),
      ),
    };
  }

  static String _allergenState(
    AppLocalizations l10n,
    FoodCorrectionState? state,
  ) => switch (state) {
    FoodCorrectionState.contains => l10n.tagAllergenChoiceContains,
    FoodCorrectionState.free => l10n.tagAllergenChoiceFree,
    FoodCorrectionState.unknown || null => l10n.allergenUncheckedLabel,
  };

  // For a diet, "contains" means something in the food rules the diet out.
  static String _dietState(
    AppLocalizations l10n,
    FoodCorrectionState? state,
  ) => switch (state) {
    FoodCorrectionState.contains => l10n.tagDietChoiceNot,
    FoodCorrectionState.free => l10n.tagDietChoiceFits,
    FoodCorrectionState.unknown || null => l10n.allergenUncheckedLabel,
  };

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(AppDimensions.space16),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: cs.outlineVariant)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(correction.name, style: AppTextStyles.titleSmall),
              ),
              ButleryTextButton(
                key: const ValueKey('correction-done'),
                label: l10n.commonDone,
                busy: busy,
                onPressed: busy ? null : onDone,
              ),
            ],
          ),
          Text(_said(l10n)),
          Text(
            l10n.adminCorrectionsSeen(correction.count, correction.lastSeenDay),
            style: AppTextStyles.bodySmall.copyWith(color: cs.onSurfaceVariant),
          ),
          if (correction.removesAllergen)
            Padding(
              padding: const EdgeInsets.only(top: AppDimensions.space4),
              child: Text(
                l10n.adminCorrectionsRemovesAllergen,
                style: AppTextStyles.bodySmall.copyWith(color: cs.error),
              ),
            ),
        ],
      ),
    );
  }
}
