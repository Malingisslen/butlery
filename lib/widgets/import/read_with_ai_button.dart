import 'dart:async';

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/services/import/models/ai_not_read.dart';
import 'package:butlery/viewmodels/import/background_import.dart';
import 'package:butlery/viewmodels/smart_import_viewmodel.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog.dart';
import 'package:butlery/widgets/common/dialogs/dialog_cancel_button.dart';
import 'package:butlery/widgets/common/indicators/plate_line.dart';
import 'package:butlery/widgets/import/ai_not_read_dialog.dart';

/// "Läs med AI" for a page AI could have read, had the user not said no
/// (BUT-2808). The no stands and nobody is asked again; a press here asks, and
/// nothing is sent without a yes to that question.
class ReadWithAiButton extends StatefulWidget {
  const ReadWithAiButton({
    required this.job,
    required this.link,
    this.onRead,
    this.hasOwnEdits,
    super.key,
  });

  final BackgroundImport job;
  final String link;

  /// Takes the answer, for a screen that is not the import box. The reading
  /// then shows in a dialog, so nothing under it changes meanwhile.
  final void Function(SmartImportResult result)? onRead;

  /// Whether the user has changed the recipe on screen, which a reading
  /// replaces. The question then says so. Asked at the press.
  final bool Function()? hasOwnEdits;

  /// The button for the review of [recipeId]; null when AI could not have read
  /// its page.
  static Widget? forReview(
    String? recipeId, {
    required void Function(SmartImportResult result) onRead,
    required bool Function() hasOwnEdits,
  }) {
    final job = ServiceLocator.tryGet<BackgroundImport>();
    final link = job?.linkAiCouldRead(recipeId);
    return job == null || link == null
        ? null
        : ReadWithAiButton(
            job: job,
            link: link,
            onRead: onRead,
            hasOwnEdits: hasOwnEdits,
          );
  }

  @override
  State<ReadWithAiButton> createState() => _ReadWithAiButtonState();
}

class _ReadWithAiButtonState extends State<ReadWithAiButton> {
  bool _busy = false;

  Future<void> _press() async {
    final job = widget.job;
    final block = job.aiReadBlock;
    if (block != null) return _say(block);
    try {
      final yes = await askAboutAiReading(
        context,
        AiNotRead.consentMissing,
        note: (widget.hasOwnEdits?.call() ?? false)
            ? context.l10n.importReadWithAiReplacesEdits
            : null,
      );
      if (!yes || !mounted) return;
      final onRead = widget.onRead;
      if (onRead == null) {
        setState(() => _busy = true);
        _say(await job.readLinkWithAi(widget.link));
        return;
      }
      final read = await showButleryDialog<AiLinkRead>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _AiReadingDialog(job: job, link: widget.link),
      );
      // Null is Avbryt. With this screen gone the answer stays with the job,
      // which shows it above the tabs.
      if (read == null || !mounted) return;
      if (read != AiLinkRead.finished) return _say(read);
      final result = job.take();
      if (result != null) onRead(result);
      unawaited(job.fetchWaiting());
    } finally {
      if (_busy && mounted) setState(() => _busy = false);
    }
  }

  void _say(AiLinkRead read) {
    if (!mounted) return;
    final l10n = context.l10n;
    switch (read) {
      case AiLinkRead.finished:
        break;
      case AiLinkRead.busy:
        SnackBarUtils.showWarning(context, l10n.importReadWithAiBusy);
      case AiLinkRead.offline:
        SnackBarUtils.showWarning(context, l10n.importOfflineMessage);
      case AiLinkRead.consentNotSaved:
        SnackBarUtils.showFailure(context, what: l10n.textAiConsentSaveFailed);
    }
  }

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: ButleryTextButton(
      key: const ValueKey('import-read-with-ai'),
      label: context.l10n.importReadWithAi,
      tone: ButleryTextButtonTone.link,
      atMargin: true,
      busy: _busy,
      onPressed: () => unawaited(_press()),
    ),
  );
}

/// Reads while it is open, and closes with how that went, or with null after
/// Avbryt.
class _AiReadingDialog extends StatefulWidget {
  const _AiReadingDialog({required this.job, required this.link});

  final BackgroundImport job;
  final String link;

  @override
  State<_AiReadingDialog> createState() => _AiReadingDialogState();
}

class _AiReadingDialogState extends State<_AiReadingDialog> {
  bool _closed = false;
  AiLinkRead? _read;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  Future<void> _start() async {
    final read = await widget.job.readLinkWithAi(
      widget.link,
      stillWanted: () => !_closed,
    );
    if (!mounted || _closed) return;
    _read = read;
    _closeWhenInFront();
  }

  /// Something may lie over the dialog, and a pop would close that instead.
  void _closeWhenInFront() {
    if (!mounted || _closed || _read == null) return;
    if (ModalRoute.of(context)?.isCurrent ?? false) {
      _closed = true;
      Navigator.of(context).pop(_read);
    }
  }

  void _cancel() {
    if (_closed) return;
    _closed = true;
    if (widget.job.isRunning) widget.job.cancel();
    Navigator.of(context).pop();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.of(context)?.isCurrent ?? false) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _closeWhenInFront());
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _cancel();
    },
    child: ButleryDialog(
      title: context.l10n.importReadWithAi,
      content: PlateLineMessage(message: context.l10n.importReadingWithAi),
      actions: [DialogCancelButton(onPressed: _cancel)],
    ),
  );
}
