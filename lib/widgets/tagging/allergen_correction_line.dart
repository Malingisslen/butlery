import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/allergen_correction.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';

typedef ConfirmAllergen =
    void Function(String allergenKey, {required bool confirmed});

/// Says who corrected an allergen and, for someone else's "free from", lets
/// the reader say yes to it. Until then it does not count for them (BUT-2607,
/// Malin 2026-12-22 "Först när de bekräftat").
class AllergenCorrectionLine extends StatelessWidget {
  const AllergenCorrectionLine({
    required this.correction,
    this.onReset,
    this.onConfirm,
    super.key,
  });

  final AllergenCorrection correction;
  final ValueChanged<String>? onReset;
  final ConfirmAllergen? onConfirm;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final key = correction.allergenKey;
    final text = Text(
      [
        _sentence(l10n),
        if (correction.confirmed) l10n.allergenCorrectionConfirmed,
      ].join(' '),
      style: AppTextStyles.bodySmall.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
    final undo = correction.confirmed
        ? (onConfirm == null ? null : () => onConfirm!(key, confirmed: false))
        : (onReset == null || !correction.canReset
              ? null
              : () => onReset!(key));
    return Padding(
      padding: const EdgeInsets.only(top: AppDimensions.space4),
      child: correction.canConfirm && onConfirm != null
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                text,
                ButleryTextButton(
                  label: l10n.allergenCorrectionConfirm,
                  onPressed: () => onConfirm!(key, confirmed: true),
                ),
              ],
            )
          : Row(
              children: [
                Expanded(child: text),
                if (undo != null)
                  ButleryTextButton(
                    label: l10n.allergenOverrideReset,
                    onPressed: undo,
                  ),
              ],
            ),
    );
  }

  String _sentence(AppLocalizations l10n) {
    final allergen = correction.allergenKey;
    final contains = correction.status == TriState.contains;
    final sender = switch (correction.sender) {
      CorrectionSender.viewer => null,
      CorrectionSender.owner =>
        correction.ownerName ?? l10n.allergenCorrectionOwner,
      CorrectionSender.giver => l10n.allergenCorrectionGiver,
    };
    if (sender == null) {
      return contains
          ? l10n.allergenOverrideContains(allergen)
          : l10n.allergenOverrideOk(allergen);
    }
    if (contains) return l10n.allergenCorrectionContainsBy(sender, allergen);
    return correction.foundByApp
        ? l10n.allergenCorrectionOkBy(sender, allergen)
        : l10n.allergenCorrectionFreeBy(sender, allergen);
  }
}
