// lib/widgets/common/list/hairline_tile.dart
//
// A tick, radio or choice row drawn on paper with one hairline under it and
// no tinted surface (Malin 2026-12-19), the look CheckRow has. The global
// ListTile theme paints every tile raised, so a row that wants paper wraps
// its ListTile here instead of the theme changing for every other row.
library;

import 'package:flutter/material.dart';
import 'package:butlery/widgets/common/list/card_row.dart';

class HairlineTile extends StatelessWidget {
  const HairlineTile({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: ButleryRowInset.inCard(context)
            ? null
            : Border(bottom: BorderSide(color: cs.outlineVariant)),
      ),
      child: ListTileTheme.merge(
        tileColor: Colors.transparent,
        shape: const RoundedRectangleBorder(),
        child: child,
      ),
    );
  }
}
