// lib/widgets/common/list/card_row.dart
//
// How a row sits inside the card a ButleryListSection draws.
library;

import 'package:flutter/material.dart';

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/common/surfaces/butlery_card_surface.dart';

/// Implemented by a row that keeps its own side margin inside a card, so its
/// press fill and selected surface reach the card's edges. Any other row is
/// padded from outside by the section.
mixin ButleryFullBleedRow on Widget {}

/// A full-bleed row built from a widget that is not a row class of its own.
class ButleryFullBleed extends StatelessWidget with ButleryFullBleedRow {
  const ButleryFullBleed({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// The side margin a full-bleed row draws inside its card; zero on the page.
class ButleryRowInset extends InheritedWidget {
  const ButleryRowInset({
    required this.inset,
    required super.child,
    super.key,
  });

  final double inset;

  /// Whether the row sits in a card, which draws the lines between rows.
  static bool inCard(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ButleryRowInset>() != null;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ButleryRowInset>()?.inset ?? 0;

  @override
  bool updateShouldNotify(ButleryRowInset oldWidget) =>
      inset != oldWidget.inset;
}

/// The rows of a section, a divider between them but not after the last, in a
/// white card when [onCard].
class ButleryRowGroup extends StatelessWidget {
  const ButleryRowGroup({required this.rows, required this.onCard, super.key});

  final List<Widget> rows;
  final bool onCard;

  static const double _inset = AppDimensions.space16;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final inset = onCard ? _inset : 0.0;
    final column = Column(
      // A card hugs its rows, also where a sheet offers the whole height.
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < rows.length; i++) ...[
          if (onCard) _inCard(rows[i]) else rows[i],
          // border.subtle between rows (colorScheme.outlineVariant).
          if (i < rows.length - 1)
            Divider(
              height: 1,
              thickness: 1,
              indent: inset,
              endIndent: inset,
              color: cs.outlineVariant,
            ),
        ],
      ],
    );
    if (!onCard) return column;
    return ButleryCardSurface(
      clipBehavior: Clip.antiAlias,
      // The rows' ink needs a Material above the card's fill.
      child: Material(type: MaterialType.transparency, child: column),
    );
  }

  static Widget _inCard(Widget row) {
    var inner = row;
    while (inner is KeyedSubtree) {
      inner = inner.child;
    }
    final fullBleed = inner is ButleryFullBleedRow;
    // The row's key stays on the outermost widget, so the Column follows a
    // row that moves.
    final key = row.key;
    return Padding(
      key: key == null ? null : ValueKey(key),
      padding: EdgeInsets.symmetric(horizontal: fullBleed ? 0 : _inset),
      child: ButleryRowInset(inset: fullBleed ? _inset : 0, child: row),
    );
  }
}
