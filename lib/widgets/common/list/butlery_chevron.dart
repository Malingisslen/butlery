// lib/widgets/common/list/butlery_chevron.dart
library;

import 'package:flutter/material.dart';

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';

/// The chevron at the end of a row that leads somewhere, drawn not read: the
/// row is the control.
class ButleryChevron extends StatelessWidget {
  const ButleryChevron({this.color, super.key});

  /// Secondary ink when null; a row on a coloured surface names its own.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: ButleryIcon(
        ButleryIcons.chevronRight,
        size: AppDimensions.iconSizeXs,
        color: color ?? Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
  }
}
