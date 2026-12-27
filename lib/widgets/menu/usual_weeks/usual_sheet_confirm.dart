// BUT-2539: the foot of the usual weeks sheets.
library;

import 'package:flutter/material.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';

/// The action at the foot of a sheet, with what went wrong above it.
class UsualSheetConfirm extends StatelessWidget {
  const UsualSheetConfirm({
    super.key,
    required this.label,
    required this.onPressed,
    this.notice,
    this.error,
    this.busy = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final String? notice;
  final String? error;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppDimensions.space8,
      children: [
        if (notice case final text?)
          Text(
            text,
            style: AppTextStyles.captionBase.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
        if (error case final text?)
          Semantics(
            liveRegion: true,
            child: Text(
              text,
              style: AppTextStyles.bodySmall.copyWith(color: cs.error),
            ),
          ),
        ActionButtons.primaryButton(
          context,
          label: label,
          isLoading: busy,
          onPressed: busy ? null : onPressed,
        ),
      ],
    );
  }
}

/// Runs a sheet's save and closes it, or keeps it open with the reason.
mixin UsualSheetSaving<T extends StatefulWidget> on State<T> {
  bool busy = false;
  String? error;

  Future<void> finish<R>(R result, Future<String?> Function()? save) async {
    if (save != null) {
      setState(() => busy = true);
      final failed = await save();
      if (!mounted) return;
      if (failed != null) {
        setState(() {
          busy = false;
          error = failed;
        });
        return;
      }
    }
    Navigator.of(context).pop(result);
  }
}
