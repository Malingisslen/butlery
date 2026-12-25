/// Minus and plus over how much of a recipe without portions to make.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/recipe/batch_size.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/input/boxed_stepper.dart';

class BatchStepper extends StatelessWidget {
  const BatchStepper({
    required this.batch,
    required this.yieldText,
    required this.onChanged,
    super.key,
  });

  static const fewerKey = ValueKey('batchStepper.fewer');
  static const moreKey = ValueKey('batchStepper.more');

  final BatchSize batch;

  /// What the recipe makes, when it says.
  final String? yieldText;
  final ValueChanged<BatchSize> onChanged;

  String _text(BuildContext context, BatchSize size) =>
      scaledYield(yieldText, size.factor) ??
      (size == BatchSize.half
          ? context.l10n.batchHalf
          : context.l10n.batchCount(size.factor.toInt()));

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final smaller = batch.smaller;
    final larger = batch.larger;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: l10n.batchAmountLabel,
      value: _text(context, batch),
      increasedValue: larger == null ? null : _text(context, larger),
      decreasedValue: smaller == null ? null : _text(context, smaller),
      onIncrease: larger == null ? null : () => onChanged(larger),
      onDecrease: smaller == null ? null : () => onChanged(smaller),
      child: BoxedStepper(
        fewerKey: fewerKey,
        moreKey: moreKey,
        fewerLabel: l10n.batchDecrease,
        moreLabel: l10n.batchIncrease,
        onFewer: smaller == null ? null : () => onChanged(smaller),
        onMore: larger == null ? null : () => onChanged(larger),
        value: ExcludeSemantics(
          child: Text(
            _text(context, batch),
            style: AppTextStyles.bodyBold.copyWith(
              color: Theme.of(context).colorScheme.onSurface,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}
