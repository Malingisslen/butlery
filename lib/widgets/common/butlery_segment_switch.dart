/// The one choice between a few options inside a dialog or sheet, drawn as
/// underlined text tabs (U-22). Every choice of this kind is this widget, so
/// the shape is decided in one place.
library;

import 'package:flutter/material.dart';

import 'package:butlery/widgets/common/navigation/underline_tabs.dart';

class ButlerySegmentSwitch<T> extends StatelessWidget {
  const ButlerySegmentSwitch({
    super.key,
    required this.choices,
    required this.selected,
    required this.onChanged,
    this.disabledValues = const {},
  });

  /// The choices, in order, as value and visible label.
  final List<(T, String)> choices;
  final T selected;

  /// Null while the whole switch is unavailable, such as during a send.
  final ValueChanged<T>? onChanged;

  /// Choices that cannot be picked right now.
  final Set<T> disabledValues;

  @override
  Widget build(BuildContext context) {
    final change = onChanged;
    return SizedBox(
      width: double.infinity,
      child: UnderlineTabs<T>(
        asChoice: true,
        values: [for (final (value, _) in choices) value],
        labelOf: (value) => choices.firstWhere((c) => c.$1 == value).$2,
        selected: selected,
        enabledOf: (value) => change != null && !disabledValues.contains(value),
        onChanged: (value) {
          if (value != selected) change?.call(value);
        },
      ),
    );
  }
}
