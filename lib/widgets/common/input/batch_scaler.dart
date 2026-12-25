/// The recipe page's amount control for a recipe without portions: the
/// batch stepper and, with American units, the conversion toggle.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/utils/haptics.dart';
import 'package:butlery/models/recipe/batch_size.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/widgets/common/input/batch_stepper.dart';
import 'package:butlery/widgets/common/input/portion_scaler_logic.dart';
import 'package:butlery/widgets/common/input/portion_scaler_ui.dart';

class BatchScaler extends StatefulWidget {
  const BatchScaler({
    required this.batch,
    required this.yieldText,
    required this.originalIngredients,
    required this.structuredIngredients,
    required this.onChanged,
    super.key,
  });

  final BatchSize batch;
  final String? yieldText;
  final List<String> originalIngredients;
  final List<RecipeIngredient> structuredIngredients;
  final void Function(BatchSize batch, List<String> scaledIngredients)
  onChanged;

  @override
  State<BatchScaler> createState() => _BatchScalerState();
}

class _BatchScalerState extends State<BatchScaler> {
  bool _convertToSwedish = false;

  void _emit(BatchSize batch) => widget.onChanged(
    batch,
    PortionScalerLogic.scaleEntriesByFactor(
      widget.structuredIngredients,
      batch.factor,
      _convertToSwedish,
    ),
  );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      BatchStepper(
        batch: widget.batch,
        yieldText: widget.yieldText,
        onChanged: (batch) {
          AppHaptics.light();
          _emit(batch);
        },
      ),
      PortionScalerUI.buildConversion(
        context: context,
        convertToSwedish: _convertToSwedish,
        hasAmericanUnits: PortionScalerLogic.detectAmericanUnits(
          widget.originalIngredients,
        ),
        onToggle: () {
          setState(() => _convertToSwedish = !_convertToSwedish);
          AppHaptics.medium();
          _emit(widget.batch);
        },
      ),
    ],
  );
}
