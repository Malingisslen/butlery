import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/services/tagging/config/dietary_config.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/models/tagging/choice_display.dart';
import 'package:butlery/widgets/tagging/choice_text.dart';

/// One allergen or diet the recipe is free of only with the picked
/// alternatives: its name, "Blir glutenfritt om du väljer margarin", and why (BUT-2483).
class ChoiceKeyRow extends StatelessWidget {
  final ChoiceKeyKind kind;
  final String keyName;
  final ChoiceDisplay choice;

  const ChoiceKeyRow({
    super.key,
    required this.kind,
    required this.keyName,
    required this.choice,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final name = switch (kind) {
      ChoiceKeyKind.allergen => keyName,
      ChoiceKeyKind.diet => DietaryConfig.getByKey(keyName)?.tagSv ?? keyName,
    };
    final lines = choiceList(l10n, [
      for (final line in choice.lines) l10n.choiceQuotedLine(line),
    ]);
    final picks = choiceList(l10n, choice.picks);
    final why = switch (kind) {
      ChoiceKeyKind.allergen => l10n.choiceWhyAllergen(lines, picks, name),
      ChoiceKeyKind.diet => l10n.choiceWhyDiet(lines, picks, name),
    };
    final detail = choice.checkPackage ? l10n.choiceWhyCheckPackage(why) : why;
    final label = _capitalised(name);
    final verdict = choiceBecomes(l10n, [keyName], choice.picks);

    return Semantics(
      container: true,
      label: l10n.a11yChoiceKeyRow(label, verdict, detail),
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.only(top: AppDimensions.space8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: AppTextStyles.bodyMedium.copyWith(
                      color: cs.onSurface,
                    ),
                  ),
                ),
                const SizedBox(width: AppDimensions.space8),
                Flexible(
                  child: Text(
                    verdict,
                    textAlign: TextAlign.end,
                    style: AppTextStyles.labelMedium.copyWith(
                      color: cs.onSurface,
                    ),
                  ),
                ),
              ],
            ),
            Text(
              detail,
              style: AppTextStyles.bodySmall.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _capitalised(String s) =>
      s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}
