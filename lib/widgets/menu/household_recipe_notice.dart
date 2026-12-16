import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';

/// Top of another household member's recipe, opened read-only from the
/// household week: who can change it, and that cooking from it is fine.
class HouseholdRecipeNotice extends StatelessWidget {
  const HouseholdRecipeNotice({this.ownerName, super.key});

  /// Null or blank when the owner's name is not known.
  final String? ownerName;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final name = ownerName?.trim();
    final text = name == null || name.isEmpty
        ? context.l10n.householdRecipeOwnerNoteUnnamed
        : context.l10n.householdRecipeOwnerNote(name);
    return Padding(
      padding: AppDimensions.responsiveContentPadding(context),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: cs.surfaceContainerHighest,
          border: Border(
            left: BorderSide(
              color: cs.primary,
              width: AppDimensions.borderWidthAccentEdge,
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppDimensions.space16),
          child: Text(text, style: AppTextStyles.bodyMedium),
        ),
      ),
    );
  }
}
