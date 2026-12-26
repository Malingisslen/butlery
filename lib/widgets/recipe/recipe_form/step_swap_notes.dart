/// The week's swaps beside the steps of "Justera stegen" (BUT-2488). They are
/// only shown: nothing here is saved with the recipe.
library;

import 'package:flutter/material.dart';

import 'package:butlery/services/cooking/shown_swaps.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/menu/adapt/swap_notes.dart';

class StepSwapNotes extends StatelessWidget {
  /// Under the step at [line]: the swaps its text names.
  const StepSwapNotes.under(
    int this.line, {
    required this.swaps,
    required this.controllers,
    super.key,
  });

  /// Above the steps: the swaps no step names.
  const StepSwapNotes.unplaced({
    required this.swaps,
    required this.controllers,
    super.key,
  }) : line = null;

  final int? line;
  final List<ShownSwap> swaps;

  /// One per step, as the form holds them now.
  final List<TextEditingController> controllers;

  @override
  Widget build(BuildContext context) {
    // Typing does not rebuild the form, so the notes follow the fields.
    return ListenableBuilder(
      listenable: Listenable.merge(controllers),
      builder: (context, _) {
        final at = line;
        final found = ShownSwaps.inSteps([
          if (at == null)
            for (final controller in controllers) controller.text
          else
            controllers[at].text,
        ], swaps);
        final shown = at == null ? found.unplaced : found.bySteps.single;
        if (shown.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: EdgeInsetsDirectional.only(
            start: at == null ? 0 : AppDimensions.space32,
            top: AppDimensions.space4,
            bottom: AppDimensions.space8,
          ),
          child: SwapNotes(shown),
        );
      },
    );
  }
}
