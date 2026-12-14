import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/family/household_recipe_share_viewmodel.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';

/// "Dela mina recept med hushållet" on Mitt hushåll (BUT-2561 del 3b).
/// Draws nothing until the view model says the person plans in a household
/// week as an adult.
class HouseholdRecipeShareSection extends StatelessWidget {
  const HouseholdRecipeShareSection({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => HouseholdRecipeShareViewModel()..load(),
      child: const HouseholdRecipeShareContent(),
    );
  }
}

/// The section body, public so a widget test can feed it a view model.
class HouseholdRecipeShareContent extends StatelessWidget {
  const HouseholdRecipeShareContent({super.key});

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<HouseholdRecipeShareViewModel>();
    if (!vm.isVisible) return const SizedBox.shrink();
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final count = vm.sharedWithMeCount;
    final subtitle = !vm.isSharing
        ? l10n.familyRecipeShareOff
        : vm.indexPending
        ? l10n.familyRecipeSharePending
        : l10n.familyRecipeShareOn;

    return ButleryListSection(
      title: l10n.familyRecipeShareSection,
      rows: [
        ButleryListRow.toggle(
          label: l10n.familyRecipeShareTitle,
          subtitle: subtitle,
          checked: vm.isSharing,
          enabled: !vm.isSaving,
          onChanged: (on) => vm.setSharing(on),
        ),
        if (vm.saveFailed)
          Padding(
            padding: const EdgeInsets.only(bottom: AppDimensions.space8),
            child: Text(
              l10n.familyRecipeShareFailed,
              style: AppTextStyles.captionBase.copyWith(color: cs.error),
            ),
          ),
        if (count != null)
          ButleryListRow.note(
            label: count == 0
                ? l10n.familyRecipeShareCountNone
                : l10n.familyRecipeShareCount(count),
          ),
      ],
    );
  }
}
