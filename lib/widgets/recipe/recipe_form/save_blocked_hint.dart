import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_save_blocker.dart';

/// The lines above Spara after a tap on an unfinished recipe: everything that
/// is missing at once, so the button itself is never left greyed out. Of the
/// rows the save refuses only the first is named.
class SaveBlockedHint extends StatelessWidget {
  final List<RecipeSaveBlocker> blockers;

  const SaveBlockedHint({super.key, required this.blockers});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final firstRow = blockers.where((b) => b.isRow).firstOrNull;
    final shown = [
      for (final b in blockers)
        if (!b.isRow || identical(b, firstRow)) b,
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: AppDimensions.space8),
      child: Semantics(
        liveRegion: true,
        child: Column(
          key: const ValueKey('recipe-save-blocked-hint'),
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final blocker in shown)
              Text(
                _sentence(l10n, blocker),
                textAlign: TextAlign.center,
                style: AppTextStyles.bodySmall.copyWith(
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
          ],
        ),
      ),
    );
  }

  static String _sentence(AppLocalizations l10n, RecipeSaveBlocker blocker) {
    final n = (blocker.index ?? 0) + 1;
    return switch (blocker.kind) {
      RecipeSaveBlockerKind.title => l10n.recipeSaveNeedsTitle,
      RecipeSaveBlockerKind.titleTooShort => l10n.saveBlockedTitleTooShort,
      RecipeSaveBlockerKind.titleTooLong => l10n.saveBlockedTitleTooLong,
      RecipeSaveBlockerKind.titleNotAllowed => l10n.saveBlockedTitleNotAllowed,
      RecipeSaveBlockerKind.descriptionTooLong =>
        l10n.saveBlockedDescriptionTooLong,
      RecipeSaveBlockerKind.descriptionNotAllowed =>
        l10n.saveBlockedDescriptionNotAllowed,
      RecipeSaveBlockerKind.ingredients => l10n.recipeSaveNeedsIngredient,
      RecipeSaveBlockerKind.instructions => l10n.recipeSaveNeedsInstruction,
      RecipeSaveBlockerKind.ingredientTooLong =>
        l10n.saveBlockedIngredientTooLong(n),
      RecipeSaveBlockerKind.ingredientNotAllowed =>
        l10n.saveBlockedIngredientNotAllowed(n),
      RecipeSaveBlockerKind.stepTooLong => l10n.saveBlockedStepTooLong(n),
      RecipeSaveBlockerKind.stepNotAllowed => l10n.saveBlockedStepNotAllowed(n),
      RecipeSaveBlockerKind.internal => l10n.saveBlockedInternal,
    };
  }
}
