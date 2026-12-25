/// The comparison rows of the duplicate merge sheet.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/layout/butlery_divider.dart';

/// Room for the longest label ("Ingredienser") on one line, growing with the
/// text size up to what leaves the two recipes readable.
double _labelWidth(BuildContext context) {
  // Android scales large sizes less than small ones, so the factor is read at
  // the label's own size.
  final size = AppTextStyles.labelMedium.fontSize!;
  final factor = MediaQuery.textScalerOf(context).scale(size) / size;
  return math.min(92 * factor, MediaQuery.sizeOf(context).width * 0.45);
}

/// The fill of a differing value on the white card. In dark mode the card and
/// the light box are the same colour, so the page colour is used there.
Color duplicateMergeTint(ColorScheme cs) =>
    cs.brightness == Brightness.dark ? cs.surface : cs.surfaceContainerHighest;

/// [rows] with the card's hairline between them.
List<Widget> duplicateMergeDivided(List<Widget> rows) => [
  for (var i = 0; i < rows.length; i++) ...[
    if (i > 0) const ButleryDivider(spacing: 1),
    rows[i],
  ],
];

/// A label column and the two recipes side by side.
Widget duplicateMergeColumns(
  BuildContext context, {
  required String label,
  required Widget existing,
  required Widget incoming,
}) {
  return Row(
    children: [
      SizedBox(
        width: _labelWidth(context),
        child: label.isNotEmpty
            ? Text(label, style: AppTextStyles.labelMedium)
            : const SizedBox.shrink(),
      ),
      Expanded(child: existing),
      const SizedBox(width: AppDimensions.space8),
      Expanded(child: incoming),
    ],
  );
}

class DuplicateMergeFieldRow extends StatelessWidget {
  const DuplicateMergeFieldRow({
    required this.label,
    required this.existingValue,
    required this.newValue,
    this.highlightExisting = false,
    this.highlightNew = false,
    super.key,
  });

  final String label;
  final String existingValue;
  final String newValue;
  final bool highlightExisting;
  final bool highlightNew;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Padding(
      padding: AppDimensions.paddingVertical4,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: _labelWidth(context),
            child: Text(
              label,
              style: AppTextStyles.labelMedium.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(child: _cell(context, existingValue, highlightExisting)),
          const SizedBox(width: AppDimensions.space8),
          Expanded(child: _cell(context, newValue, highlightNew)),
        ],
      ),
    );
  }

  Widget _cell(BuildContext context, String value, bool highlight) {
    final cs = Theme.of(context).colorScheme;
    final isDifferent = existingValue != newValue;
    final dark = cs.brightness == Brightness.dark;
    return Container(
      padding: AppDimensions.paddingAll4,
      // The success fill is the card's own colour in dark mode, so the side
      // with more is framed there instead.
      decoration: BoxDecoration(
        color: highlight && !dark
            ? context.modeColors.successContainer
            : (isDifferent ? duplicateMergeTint(cs) : null),
        border: highlight && dark
            ? Border.all(color: context.modeColors.success)
            : null,
      ),
      child: Text(
        value,
        style: AppTextStyles.bodySmall,
        textAlign: TextAlign.center,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}
