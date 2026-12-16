import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/input/field_error_line.dart';
import 'package:butlery/widgets/common/input/styled_input.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_header.dart';

/// Opens the name sheet; the name it returns is the one [submit] accepted,
/// null when the sheet is closed first.
Future<String?> showPersonalTagNameSheet(
  BuildContext context, {
  required String title,
  required String fieldLabel,
  required String confirmLabel,
  required String emptyMessage,
  required Future<String?> Function(String name) submit,
  String? hint,
  String initialName = '',
}) => showButlerySheet<String>(
  context: context,
  builder: (_) => PersonalTagNameSheet(
    title: title,
    fieldLabel: fieldLabel,
    hint: hint,
    initialName: initialName,
    confirmLabel: confirmLabel,
    emptyMessage: emptyMessage,
    submit: submit,
  ),
);

/// The one-field name form behind creating a tag, creating a group and
/// renaming a group. A form, so a sheet (regel 72).
///
/// [submit] returns the failure to show, or null when it worked. A failure
/// stays in the sheet with the typed name kept, because a snackbar would sit
/// behind the sheet.
class PersonalTagNameSheet extends StatefulWidget {
  final String title;
  final String fieldLabel;
  final String? hint;
  final String initialName;
  final String confirmLabel;
  final String emptyMessage;
  final Future<String?> Function(String name) submit;

  const PersonalTagNameSheet({
    super.key,
    required this.title,
    required this.fieldLabel,
    required this.confirmLabel,
    required this.emptyMessage,
    required this.submit,
    this.hint,
    this.initialName = '',
  });

  @override
  State<PersonalTagNameSheet> createState() => _PersonalTagNameSheetState();
}

class _PersonalTagNameSheetState extends State<PersonalTagNameSheet> {
  late final TextEditingController _controller;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    if (_busy) return;
    final name = _controller.text.trim();
    if (name.isEmpty) {
      setState(() => _error = widget.emptyMessage);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final failure = await widget.submit(name);
    if (!mounted) return;
    if (failure == null) {
      Navigator.pop(context, name);
      return;
    }
    setState(() {
      _busy = false;
      _error = failure;
    });
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_busy,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ButlerySheetHeader(
                title: widget.title,
                closeLabel: context.l10n.commonClose,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppDimensions.layoutMargin,
                  AppDimensions.space8,
                  AppDimensions.layoutMargin,
                  AppDimensions.space24,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    StyledInput(
                      label: widget.fieldLabel,
                      hint: widget.hint,
                      controller: _controller,
                      enabled: !_busy,
                      autofocus: true,
                      textCapitalization: TextCapitalization.sentences,
                      onChanged: (_) {
                        if (_error != null) setState(() => _error = null);
                      },
                      onSubmitted: (_) => _confirm(),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: AppDimensions.space8),
                      Semantics(
                        container: true,
                        role: SemanticsRole.alert,
                        child: FieldErrorLine(_error!),
                      ),
                    ],
                    const SizedBox(height: AppDimensions.space16),
                    ActionButtons.primaryButton(
                      context,
                      label: widget.confirmLabel,
                      isLoading: _busy,
                      isExpanded: true,
                      onPressed: _confirm,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
