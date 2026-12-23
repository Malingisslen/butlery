import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:butlery/widgets/common/list/card_row.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/viewmodels/allergen_preferences_viewmodel.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/consent/own_allergen_consent.dart';

/// Samtycken: where the consent to the user's own allergy and diet list is
/// taken back, in one place with the other consents (BUT-2569). With nothing
/// stored it leads to where the list is chosen.
class OwnAllergenConsentRow extends StatelessWidget with ButleryFullBleedRow {
  const OwnAllergenConsentRow({super.key});

  @override
  Widget build(BuildContext context) => ChangeNotifierProvider(
    create: (_) => AllergenPreferencesViewModel(),
    child: const _Row(),
  );
}

class _Row extends StatelessWidget {
  const _Row();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final viewModel = context.watch<AllergenPreferencesViewModel>();
    return ButleryListRow(
      key: const ValueKey('consent-own-allergies'),
      label: l10n.ownAllergenRowTitle,
      subtitle: viewModel.settingsUnread
          ? l10n.ownAllergenUnread
          : viewModel.hasStoredChoices
          ? l10n.ownAllergenRowStored
          : l10n.ownAllergenRowNone,
      leading: ButleryIcons.shieldCheck,
      onTap: () => _onTap(context, viewModel),
    );
  }

  Future<void> _onTap(
    BuildContext context,
    AllergenPreferencesViewModel viewModel,
  ) async {
    if (viewModel.settingsUnread) return viewModel.reload();
    if (!viewModel.hasStoredChoices) {
      await Navigator.pushNamed(
        context,
        Routes.settingsAllergens,
        arguments: context.l10n.settingsConsents,
      );
      if (context.mounted) viewModel.discardChanges();
      return;
    }
    if (!await OwnAllergenConsent.confirmRemoval(context)) return;
    final removed = await viewModel.removeAll();
    if (!context.mounted) return;
    if (removed) {
      SnackBarUtils.showSuccess(context, context.l10n.ownAllergenRemoved);
    } else {
      SnackBarUtils.showFailure(
        context,
        what: context.l10n.errorCouldNotUpdateAllergenSettings,
      );
    }
  }
}
