// lib/widgets/settings/quiet_hours_sheet.dart
//
// Tysta timmar is one row on the notification page with the times as its
// value; this sheet is where they are switched on and edited (Mer del 2,
// Malin's pick C on mockup 35). Every change is handed to the page at once,
// which saves it, as the three separate rows did.
library;

import 'package:flutter/material.dart';

import 'package:butlery/widgets/common/input/butlery_pickers.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';

const _defaultStart = TimeOfDay(hour: 22, minute: 0);
const _defaultEnd = TimeOfDay(hour: 8, minute: 0);

String formatQuietTime(TimeOfDay time) {
  final hour = time.hour.toString().padLeft(2, '0');
  final minute = time.minute.toString().padLeft(2, '0');
  return '$hour:$minute';
}

/// Both times null means the quiet hours are off.
typedef QuietHoursChanged = void Function(TimeOfDay? start, TimeOfDay? end);

Future<void> showQuietHoursSheet(
  BuildContext context, {
  required TimeOfDay? start,
  required TimeOfDay? end,
  required bool enabled,
  required QuietHoursChanged onChanged,
}) {
  return showButlerySheet<void>(
    context: context,
    builder: (_) => _QuietHoursSheet(
      start: start,
      end: end,
      enabled: enabled,
      onChanged: onChanged,
    ),
  );
}

class _QuietHoursSheet extends StatefulWidget {
  const _QuietHoursSheet({
    required this.start,
    required this.end,
    required this.enabled,
    required this.onChanged,
  });

  final TimeOfDay? start;
  final TimeOfDay? end;
  final bool enabled;
  final QuietHoursChanged onChanged;

  @override
  State<_QuietHoursSheet> createState() => _QuietHoursSheetState();
}

class _QuietHoursSheetState extends State<_QuietHoursSheet> {
  late TimeOfDay? _start = widget.start;
  late TimeOfDay? _end = widget.end;

  bool get _on => _start != null && _end != null;

  void _set(TimeOfDay? start, TimeOfDay? end) {
    setState(() {
      _start = start;
      _end = end;
    });
    widget.onChanged(start, end);
  }

  Future<void> _pick({required bool isStart}) async {
    final picked = await showButleryTimePicker(
      context,
      initialTime: (isStart ? _start : _end) ?? _defaultStart,
      keyboardIcon: const ButleryIcon(ButleryIcons.pencil),
      dialIcon: const ButleryIcon(ButleryIcons.clock),
    );
    if (picked == null || !mounted) return;
    _set(isStart ? picked : _start, isStart ? _end : picked);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final start = _start;
    final end = _end;
    return SingleChildScrollView(
      padding: EdgeInsetsDirectional.fromSTEB(
        AppDimensions.layoutMarginOf(context),
        0,
        AppDimensions.layoutMarginOf(context),
        AppDimensions.space24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              l10n.notificationQuietHoursTitle,
              style: AppTextStyles.subpageTitle,
            ),
          ),
          ButleryListSection(
            rows: [
              ButleryListRow.toggle(
                label: l10n.notificationQuietHoursEnable,
                subtitle: l10n.notificationQuietHoursSubtitle,
                checked: _on,
                enabled: widget.enabled,
                onChanged: (value) =>
                    value ? _set(_defaultStart, _defaultEnd) : _set(null, null),
              ),
              if (start != null && end != null) ...[
                ButleryListRow(
                  label: l10n.commonFrom,
                  value: formatQuietTime(start),
                  onTap: () => _pick(isStart: true),
                ),
                ButleryListRow(
                  label: l10n.commonTo,
                  value: formatQuietTime(end),
                  onTap: () => _pick(isStart: false),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
