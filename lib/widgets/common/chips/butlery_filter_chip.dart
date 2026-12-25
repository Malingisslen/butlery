// lib/widgets/common/chips/butlery_filter_chip.dart
//
// A chip that is on or off (a FilterChip) and a chip that only shows
// something (a Chip). The chip theme draws colours, edge and shape; the chips
// add the press fill and the glyph before the words.
library;

import 'package:flutter/material.dart';

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/common/chips/chip_press_shell.dart';
import 'package:butlery/widgets/common/press_fill.dart';

/// One of a set the user switches on and off, with the chosen ones marked by
/// the chip theme. [unselectedAvatar] is drawn only while the chip is off, so
/// the check that marks it on does not sit beside another glyph.
class ButleryFilterChip extends StatelessWidget {
  const ButleryFilterChip({
    required this.label,
    required this.selected,
    required this.onSelected,
    this.unselectedAvatar,
    super.key,
  });

  final String label;
  final bool selected;

  /// Null disables the chip.
  final ValueChanged<bool>? onSelected;
  final Widget? unselectedAvatar;

  @override
  Widget build(BuildContext context) {
    return ChipPressShell(
      enabled: onSelected != null,
      child: PressFill(
        surface: selected ? PressSurface.ink : PressSurface.raised,
        child: FilterChip(
          label: Text(label),
          selected: selected,
          onSelected: onSelected,
          avatar: selected ? null : unselectedAvatar,
        ),
      ),
    );
  }
}

/// A chip that shows a value and does nothing when pressed: a tag on a card, a
/// "+3" count. Give [label] for words, or [labelWidget] for a placeholder.
class ButleryStaticChip extends StatelessWidget {
  const ButleryStaticChip({
    this.label,
    this.labelWidget,
    this.avatar,
    super.key,
  }) : wraps = false,
       assert(
         (label == null) != (labelWidget == null),
         'Give exactly one of label and labelWidget',
       );

  /// A label that may need several lines, such as one holding a dish name.
  const ButleryStaticChip.wrapping(String this.label, {super.key})
    : labelWidget = null,
      avatar = null,
      wraps = true;

  final String? label;
  final Widget? labelWidget;
  final Widget? avatar;
  final bool wraps;

  // A chip caps its label at one line unless told a number.
  static const int _wrappedLines = 20;

  @override
  Widget build(BuildContext context) {
    if (wraps) {
      return Chip(
        label: Text(label!, softWrap: true, maxLines: _wrappedLines),
        // A pill on one line. Half a tall chip's height as radius would cut
        // into the first and last line.
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(
            Radius.circular(AppDimensions.radiusDialog),
          ),
        ),
      );
    }
    return Chip(label: labelWidget ?? Text(label!), avatar: avatar);
  }
}
