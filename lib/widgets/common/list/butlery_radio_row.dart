// lib/widgets/common/list/butlery_radio_row.dart
//
// One choice in a group of radio choices, as a 48 dp row with the canonical
// focus ring. It reads its group from the nearest RadioGroup, so a view
// wraps the rows in one RadioGroup and never styles a RadioListTile itself.
library;

import 'package:flutter/material.dart';

import 'package:butlery/widgets/common/list/card_row.dart';
import 'package:butlery/widgets/common/butlery_control_focus.dart';
import 'package:butlery/widgets/common/layout/word_fit.dart';
import 'package:butlery/widgets/common/list/hairline_tile.dart';

class ButleryRadioRow<T> extends StatelessWidget with ButleryFullBleedRow {
  const ButleryRadioRow({
    required this.title,
    required this.value,
    this.subtitle,
    this.subtitleWidget,
    this.enabled = true,
    super.key,
  });

  final String title;
  final T value;
  final String? subtitle;

  /// A subtitle that is more than a string, such as a field under the choice.
  /// Wins over [subtitle].
  final Widget? subtitleWidget;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return ButleryControlFocus(
      child: HairlineTile(
        child: RadioListTile<T>(
          title: ShrinkToWholeWords(child: Text(title)),
          subtitle:
              subtitleWidget ?? (subtitle == null ? null : Text(subtitle!)),
          value: value,
          enabled: enabled,
        ),
      ),
    );
  }
}
