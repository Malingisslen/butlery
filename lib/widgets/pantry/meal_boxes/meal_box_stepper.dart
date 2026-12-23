/// [−] n [+] for a box count (BUT-2486, part 5), drawn as the recipe page's
/// portion selector: white buttons on a light green box, 48 dp targets (U-23).
library;

import 'package:flutter/material.dart';

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/input/boxed_stepper.dart';

class MealBoxStepper extends StatelessWidget {
  const MealBoxStepper({
    required this.value,
    required this.onChanged,
    required this.fewerLabel,
    required this.moreLabel,
    this.min = 0,
    this.max = 99,
    super.key,
  });

  final int value;

  /// Null disables the stepper.
  final ValueChanged<int>? onChanged;
  final String fewerLabel;
  final String moreLabel;
  final int min;
  final int max;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final change = onChanged;
    return BoxedStepper(
      fewerKey: const ValueKey('meal-box-minus'),
      moreKey: const ValueKey('meal-box-plus'),
      fewerLabel: fewerLabel,
      moreLabel: moreLabel,
      onFewer: change == null || value <= min ? null : () => change(value - 1),
      onMore: change == null || value >= max ? null : () => change(value + 1),
      value: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: AppDimensions.space24),
        child: Text(
          '$value',
          key: const ValueKey('meal-box-value'),
          textAlign: TextAlign.center,
          style: AppTextStyles.bodyBold.copyWith(
            color: cs.onSurface,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }
}
