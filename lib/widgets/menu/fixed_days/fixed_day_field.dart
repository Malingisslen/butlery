// "Fasta dagar": the field that takes a sentence like "fisk på måndagar" and
// the lines that say what was refused or left out.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/viewmodels/recurring_day_rules/fixed_day_apply.dart';
import 'package:butlery/widgets/common/buttons/hero_button.dart';
import 'package:butlery/widgets/common/input/field_error_line.dart';
import 'package:butlery/widgets/common/input/styled_input.dart';

/// The Swedish line for a refused sentence.
String fixedDayIssueMessage(AppLocalizations l, FixedDayIssue issue) =>
    switch (issue.fault) {
      FixedDayFault.allergenUnclear => l.fixedDaysErrorAllergen(issue.text),
      FixedDayFault.dietUnclear => l.fixedDaysErrorDiet(
        issue.text,
        issue.meantDiet ?? issue.text,
      ),
      FixedDayFault.dayInText => l.fixedDaysErrorDay(issue.text),
      FixedDayFault.countInText => l.fixedDaysErrorCount(issue.text),
      FixedDayFault.mealConflict => l.fixedDaysErrorMeal(issue.text),
      FixedDayFault.nothingUnderstood => l.fixedDaysErrorNothing(issue.text),
      FixedDayFault.noDay => l.fixedDaysErrorNoDay(issue.text),
    };

class FixedDayField extends StatefulWidget {
  const FixedDayField({
    required this.onApply,
    required this.onSaved,
    this.group = false,
    super.key,
  });

  final Future<FixedDayApply> Function(String text) onApply;

  /// Runs after a save, once the field has been emptied.
  final void Function(FixedDayApply result) onSaved;

  final bool group;

  @override
  State<FixedDayField> createState() => _FixedDayFieldState();
}

class _FixedDayFieldState extends State<FixedDayField> {
  static const int _maxLength = 600;

  final TextEditingController _controller = TextEditingController();
  List<FixedDayIssue> _issues = const [];
  List<String> _left = const [];
  bool _busy = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _busy) return;
    setState(() => _busy = true);
    final result = await widget.onApply(text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _issues = result.issues;
      _left = result.notUnderstood;
      if (result.saved) _controller.clear();
    });
    if (result.saved) widget.onSaved(result);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.group ? l.fixedDaysIntroGroup : l.fixedDaysIntro,
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: AppDimensions.space8),
        StyledInput(
          key: const ValueKey('fixed-day-field'),
          label: l.fixedDaysFieldLabel,
          hint: l.fixedDaysFieldHint,
          controller: _controller,
          enabled: !_busy,
          minLines: 2,
          maxLines: 4,
          maxLength: _maxLength,
          counterText: '',
          keyboardType: TextInputType.multiline,
          onChanged: (_) => setState(() {}),
        ),
        for (final issue in _issues)
          Padding(
            padding: const EdgeInsets.only(top: AppDimensions.space8),
            child: FieldErrorLine(fixedDayIssueMessage(l, issue)),
          ),
        if (_left.isNotEmpty)
          Padding(
            key: const ValueKey('fixed-day-left-out'),
            padding: const EdgeInsets.only(top: AppDimensions.space8),
            child: Text(
              l.fixedDaysNotUnderstood(_left.join(', ')),
              style: theme.textTheme.bodySmall,
            ),
          ),
        const SizedBox(height: AppDimensions.space12),
        FormButton(
          key: const ValueKey('fixed-day-save'),
          label: l.commonSave,
          expand: true,
          busy: _busy,
          onPressed: _controller.text.trim().isEmpty
              ? null
              : () => unawaited(_save()),
        ),
      ],
    );
  }
}
