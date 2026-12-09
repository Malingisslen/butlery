import 'package:flutter/material.dart';

import 'package:butlery/theme/app_dimensions.dart';

/// The one place a dialog lays out its buttons: stacked, full width, primary
/// on top and Avbryt below. Callers keep listing [cancel, primary]; the order
/// is flipped here so no dialog has to know about it.
///
/// Returned as the single entry of an AlertDialog's `actions`.
List<Widget> stackedDialogActions(List<Widget> actions) {
  if (actions.isEmpty) return const [];
  final shown = actions.reversed.toList();
  return [
    // The width is forced because the action bar hands its children loose
    // constraints, so `stretch` alone would shrink to the widest button.
    SizedBox(
      width: double.infinity,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < shown.length; i++) ...[
            if (i > 0) const SizedBox(height: AppDimensions.space8),
            shown[i],
          ],
        ],
      ),
    ),
  ];
}
