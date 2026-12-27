// BUT-2539: the sheet that asks for a usual week's name.
library;

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:butlery/models/menu/usual_weeks.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/common/input/styled_input.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_frame.dart';
import 'package:butlery/widgets/menu/usual_weeks/usual_sheet_confirm.dart';

typedef UsualNameField = ({String label, String start});

class UsualNamesSheet extends StatefulWidget {
  const UsualNamesSheet({
    super.key,
    required this.title,
    required this.action,
    required this.fields,
    this.hint,
    this.notice,
    this.onDone,
  });

  final String title;
  final String action;
  final List<UsualNameField> fields;
  final String? hint;
  final String? notice;
  final Future<String?> Function(BuildContext, List<String>)? onDone;

  @override
  State<UsualNamesSheet> createState() => _UsualNamesSheetState();
}

class _UsualNamesSheetState extends State<UsualNamesSheet>
    with UsualSheetSaving {
  late final List<TextEditingController> _names = [
    for (final f in widget.fields) TextEditingController(text: f.start),
  ];

  @override
  void dispose() {
    for (final c in _names) {
      c.dispose();
    }
    super.dispose();
  }

  /// An emptied field keeps what it started with.
  List<String> get _values => [
    for (var i = 0; i < _names.length; i++)
      _names[i].text.trim().isEmpty
          ? widget.fields[i].start
          : _names[i].text.trim(),
  ];

  @override
  Widget build(BuildContext context) {
    final values = _values;
    final done = widget.onDone;
    return ButlerySheetFrame(
      title: widget.title,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppDimensions.space12,
        children: [
          for (var i = 0; i < _names.length; i++)
            StyledInput(
              label: widget.fields[i].label,
              hint: widget.hint,
              controller: _names[i],
              maxLength: NamedUsualWeek.maxNameLength,
              // The limit holds without the "9/24" under the field.
              counterText: '',
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() {}),
            ),
          UsualSheetConfirm(
            label: widget.action,
            notice: widget.notice,
            error: error,
            busy: busy,
            onPressed: values.any((v) => v.isEmpty)
                ? null
                : () => unawaited(
                    finish(
                      values,
                      done == null ? null : () => done(context, values),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
