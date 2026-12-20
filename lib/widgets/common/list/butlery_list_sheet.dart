// lib/widgets/common/list/butlery_list_sheet.dart
//
// Choices open in a bottom sheet (Mer, omtänkt, 2026-10-10: "val i ett ark
// nerifrån"): a title and rows, the same rows as on the page below it.
library;

import 'package:flutter/material.dart';

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/press_fill.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';

/// Opens a sheet titled [title] over [rows]. The rows get the sheet's own
/// context, so a row closes the sheet with `Navigator.pop(sheetContext)`.
Future<T?> showButleryListSheet<T>(
  BuildContext context, {
  required String title,
  required List<Widget> Function(BuildContext sheetContext) rows,
}) {
  return showButlerySheet<T>(
    context: context,
    builder: (sheetContext) => SingleChildScrollView(
      padding: EdgeInsetsDirectional.fromSTEB(
        AppDimensions.layoutMarginOf(sheetContext),
        0,
        AppDimensions.layoutMarginOf(sheetContext),
        AppDimensions.space24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(title, style: AppTextStyles.subpageTitle),
          ),
          ButleryListSection(rows: rows(sheetContext)),
        ],
      ),
    ),
  );
}

/// Opens a sheet where one of [options] is picked; the current one carries
/// a check, and an option in [subtitles] a line under its label. Returns the
/// picked value, or null when the sheet is dismissed.
Future<T?> showButleryChoiceSheet<T>(
  BuildContext context, {
  required String title,
  required List<(T, String)> options,
  required T selected,
  Map<T, String> subtitles = const {},
}) {
  return showButleryListSheet<T>(
    context,
    title: title,
    rows: (sheetContext) => [
      for (final (value, label) in options)
        _ChoiceRow(
          label: label,
          subtitle: subtitles[value],
          selected: value == selected,
          onTap: () => Navigator.of(sheetContext).pop(value),
        ),
    ],
  );
}

class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow({
    required this.label,
    required this.selected,
    required this.onTap,
    this.subtitle,
  });

  final String label;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      button: true,
      inMutuallyExclusiveGroup: true,
      selected: selected,
      child: PressFill(
        surface: PressSurface.base,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppDimensions.minTouchTarget,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      vertical: subtitle == null ? 0 : AppDimensions.space8,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          label,
                          style:
                              (selected
                                      ? AppTextStyles.labelLarge
                                      : AppTextStyles.bodyMedium)
                                  .copyWith(color: cs.onSurface),
                        ),
                        if (subtitle case final line?)
                          Text(
                            line,
                            style: AppTextStyles.captionBase.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                if (selected)
                  ExcludeSemantics(
                    child: ButleryIcon(ButleryIcons.check, color: cs.tertiary),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
