// lib/widgets/common/input/butlery_pickers.dart
//
// The one way to pick a date (U-20) or a time of day (U-21).
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/common/surfaces/butlery_card_surface.dart';

/// A bottom sheet titled [title] with the calendar in a white card and a
/// button that names the day. Null when the sheet is closed without one.
Future<DateTime?> showButleryDatePicker(
  BuildContext context, {
  required String title,
  required DateTime initialDate,
  required DateTime firstDate,
  required DateTime lastDate,
}) {
  return showButlerySheet<DateTime>(
    context: context,
    builder: (_) => _DatePickerSheet(
      title: title,
      initialDate: DateUtils.dateOnly(initialDate),
      firstDate: DateUtils.dateOnly(firstDate),
      lastDate: DateUtils.dateOnly(lastDate),
    ),
  );
}

/// The clock face, on a 24 hour dial in every language so that all the hours
/// are there. Its look is the theme's (`OverlayThemes.timePickerTheme`).
Future<TimeOfDay?> showButleryTimePicker(
  BuildContext context, {
  required TimeOfDay initialTime,
  required Icon keyboardIcon,
  required Icon dialIcon,
}) {
  return showTimePicker(
    context: context,
    initialTime: initialTime,
    confirmText: context.l10n.timePickerConfirm,
    switchToInputEntryModeIcon: keyboardIcon,
    switchToTimerEntryModeIcon: dialIcon,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
      child: child!,
    ),
  );
}

class _DatePickerSheet extends StatefulWidget {
  const _DatePickerSheet({
    required this.title,
    required this.initialDate,
    required this.firstDate,
    required this.lastDate,
  });

  final String title;
  final DateTime initialDate;
  final DateTime firstDate;
  final DateTime lastDate;

  @override
  State<_DatePickerSheet> createState() => _DatePickerSheetState();
}

class _DatePickerSheetState extends State<_DatePickerSheet> {
  late DateTime _picked = widget.initialDate;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final day = DateFormat(
      'd MMMM',
      Localizations.localeOf(context).toLanguageTag(),
    ).format(_picked);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppDimensions.space16,
        0,
        AppDimensions.space16,
        AppDimensions.space16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppDimensions.space12,
        children: [
          Semantics(
            header: true,
            child: Text(
              widget.title,
              style: AppTextStyles.titleLarge.copyWith(color: cs.onSurface),
            ),
          ),
          ButleryCardSurface(
            clipBehavior: Clip.antiAlias,
            child: Material(
              type: MaterialType.transparency,
              child: CalendarDatePicker(
                initialDate: widget.initialDate,
                firstDate: widget.firstDate,
                lastDate: widget.lastDate,
                onDateChanged: (date) => setState(() => _picked = date),
              ),
            ),
          ),
          ActionButtons.primaryButton(
            context,
            key: const ValueKey('date-picker-confirm'),
            label: context.l10n.datePickerConfirm(day),
            isExpanded: true,
            onPressed: () => Navigator.of(context).pop(_picked),
          ),
        ],
      ),
    );
  }
}
