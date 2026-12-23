/// "Portioner" in the recipe form as minus and plus (FO-24).
///
/// The value may be empty, shown as a dash. A stored or imported value outside
/// 1 to 100 is shown as it is and refused on save; only a press changes it.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/validators/form_validators.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/input/field_error_line.dart';
import 'package:butlery/widgets/common/input/boxed_stepper.dart';

class RecipeFormPortionsField extends StatelessWidget {
  const RecipeFormPortionsField({
    required this.portions,
    required this.onChanged,
    this.showWarning = false,
    super.key,
  });

  static const int fromEmpty = 4;
  static const int min = 1;
  static const int max = 100;
  static const String emptyMark = '–';
  static const fewerKey = ValueKey('recipeForm.portions.fewer');
  static const moreKey = ValueKey('recipeForm.portions.more');

  final int? portions;
  final ValueChanged<int?> onChanged;

  /// An imported value the reader was unsure of.
  final bool showWarning;

  // Minus below one empties the field, as clearing the text did.
  int? get _fewer {
    final now = portions;
    if (now == null || now <= min) return null;
    return now > max ? max : now - 1;
  }

  int get _more {
    final now = portions;
    if (now == null) return fromEmpty;
    return now < min ? min : now + 1;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final now = portions;
    final canFewer = now != null;
    final canMore = now == null || now < max;

    return FormField<int>(
      autovalidateMode: AutovalidateMode.onUserInteraction,
      validator: (_) => FormValidators.portions()(portions?.toString()),
      builder: (field) {
        void change(int? next) {
          onChanged(next);
          field.didChange(next);
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            ExcludeSemantics(
              child: Text(
                l10n.recipePortions,
                style: AppTextStyles.bodySmall.copyWith(color: cs.onSurface),
              ),
            ),
            const SizedBox(height: AppDimensions.space8),
            Semantics(
              container: true,
              explicitChildNodes: true,
              label: l10n.recipePortions,
              value: now?.toString() ?? l10n.familyRatingNotSet,
              increasedValue: canMore ? '$_more' : null,
              decreasedValue: canFewer
                  ? _fewer?.toString() ?? l10n.familyRatingNotSet
                  : null,
              onIncrease: canMore ? () => change(_more) : null,
              onDecrease: canFewer ? () => change(_fewer) : null,
              child: BoxedStepper(
                edgeColor: field.hasError
                    ? cs.error
                    : showWarning
                    ? context.modeColors.warning
                    : null,
                fewerKey: fewerKey,
                moreKey: moreKey,
                fewerLabel: l10n.portionDecrease,
                moreLabel: l10n.portionIncrease,
                onFewer: canFewer ? () => change(_fewer) : null,
                onMore: canMore ? () => change(_more) : null,
                value: ExcludeSemantics(
                  child: Text(
                    now?.toString() ?? emptyMark,
                    style: AppTextStyles.bodyBold.copyWith(
                      color: cs.onSurface,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ),
            if (field.hasError) FieldErrorLine(field.errorText!),
          ],
        );
      },
    );
  }
}
