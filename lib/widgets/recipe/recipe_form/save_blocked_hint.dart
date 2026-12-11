import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_save_blocker.dart';

/// The lines above Spara after a tap on an unfinished recipe: everything that
/// is missing at once, so the button itself is never left greyed out.
class SaveBlockedHint extends StatelessWidget {
  final List<RecipeSaveBlocker> blockers;

  const SaveBlockedHint({super.key, required this.blockers});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppDimensions.space8),
      child: Semantics(
        liveRegion: true,
        child: Column(
          key: const ValueKey('recipe-save-blocked-hint'),
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final blocker in blockers)
              Text(
                switch (blocker) {
                  RecipeSaveBlocker.title => l10n.recipeSaveNeedsTitle,
                  RecipeSaveBlocker.ingredients =>
                    l10n.recipeSaveNeedsIngredient,
                  RecipeSaveBlocker.instructions =>
                    l10n.recipeSaveNeedsInstruction,
                },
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
}
