// lib/widgets/common/chips/butlery_action_chip.dart
//
// A chip that does something when pressed (an ActionChip) or that is one of a
// set the user picks from (a ChoiceChip). The chip theme draws colours, edge
// and shape; the chip adds the press fill.
library;

import 'package:flutter/material.dart';

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/common/butlery_expanded_hit_area.dart';
import 'package:butlery/widgets/common/chips/chip_press_shell.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/press_fill.dart';

class ButleryActionChip extends StatelessWidget {
  const ButleryActionChip({
    required this.label,
    required this.onPressed,
    this.icon,
    this.tooltip,
    this.struckThrough = false,
    this.tight = false,
    super.key,
  });

  final String label;

  /// Null disables the chip.
  final VoidCallback? onPressed;

  /// A glyph before the words, such as the undo arrow on a restorable tag.
  final IconData? icon;
  final String? tooltip;

  /// The words read as taken away until the chip is pressed.
  final bool struckThrough;

  /// True when the page is spaced by what is drawn: the chip keeps its drawn
  /// height instead of a 48 dp box, answers touches [tightReach] past its top
  /// and bottom, and reports 48 dp to a screen reader. Where the chips are
  /// stacked, the gap between them must be at least twice [tightReach] and
  /// the group sits in a [ButleryExpandedHitArea] of its own for its outer
  /// edges.
  final bool tight;

  /// How far a tight chip answers touches past its top and bottom.
  static const double tightReach = 6;

  @override
  Widget build(BuildContext context) {
    final chip = ChipPressShell(
      enabled: onPressed != null,
      child: PressFill(
        surface: PressSurface.raised,
        child: ActionChip(
          label: Text(
            label,
            style: struckThrough
                ? const TextStyle(decoration: TextDecoration.lineThrough)
                : null,
          ),
          avatar: icon == null
              ? null
              : ButleryIcon(icon!, size: AppDimensions.iconSizeS),
          tooltip: tooltip,
          onPressed: onPressed,
        ),
      ),
    );
    if (!tight) return chip;
    // Through the theme, not a chip argument: chip_theme_only_test keeps
    // every chip's own overrides out of lib/.
    return ButleryExpandedHitArea(
      reach: const EdgeInsets.symmetric(vertical: tightReach),
      child: ButleryMinSizeSemantics(
        mergeDescendants: true,
        child: Theme(
          data: Theme.of(
            context,
          ).copyWith(materialTapTargetSize: MaterialTapTargetSize.shrinkWrap),
          child: chip,
        ),
      ),
    );
  }
}

/// One of a set of values, with the chosen one marked by the chip theme.
class ButleryChoiceChip extends StatelessWidget {
  const ButleryChoiceChip({
    required this.label,
    required this.selected,
    required this.onSelected,
    super.key,
  });

  final String label;
  final bool selected;

  /// Null disables the chip.
  final ValueChanged<bool>? onSelected;

  @override
  Widget build(BuildContext context) {
    return ChipPressShell(
      enabled: onSelected != null,
      child: PressFill(
        surface: selected ? PressSurface.ink : PressSurface.raised,
        child: ChoiceChip(
          label: Text(label),
          selected: selected,
          onSelected: onSelected,
        ),
      ),
    );
  }
}
