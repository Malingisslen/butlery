// lib/widgets/common/sheets/sheet_notice.dart
//
// What just happened, said on top of an open sheet. The page's own snackbar
// is drawn under the sheet, so a sheet that saves something wraps its content
// in a SheetNoticeHost and shows the same ink notice there.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/captured_snackbars.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/core/utils/undo_window.dart';
import 'package:butlery/theme/app_dimensions.dart';

/// Shows notices over [child], along its bottom edge.
class SheetNoticeHost extends StatefulWidget {
  const SheetNoticeHost({required this.child, super.key});

  final Widget child;

  static SheetNoticeHostState? maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<SheetNoticeHostState>();

  @override
  State<SheetNoticeHost> createState() => SheetNoticeHostState();
}

class SheetNoticeHostState extends State<SheetNoticeHost> {
  ({String message, String action, VoidCallback onAction})? _notice;
  UndoWindowTimer? _window;

  /// Shows [message] in place of the notice before it. It closes by itself,
  /// except while assistive technology drives navigation, as a snackbar does.
  void show(
    String message, {
    required String action,
    required VoidCallback onAction,
  }) {
    if (!mounted) return;
    _window?.close();
    final window = _window = UndoWindowTimer(
      window: kUndoWindow,
      onTimeout: _hide,
    );
    setState(
      () => _notice = (message: message, action: action, onAction: onAction),
    );
    if (!(MediaQuery.maybeAccessibleNavigationOf(context) ?? false)) {
      window.start();
    }
  }

  void _hide() {
    _window?.close();
    if (mounted) setState(() => _notice = null);
  }

  @override
  void dispose() {
    _window?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final notice = _notice;
    final window = _window;
    final theme = Theme.of(context).snackBarTheme;
    return Stack(
      children: [
        widget.child,
        if (notice != null && window != null)
          Positioned(
            left: AppDimensions.space12,
            right: AppDimensions.space12,
            bottom: AppDimensions.space12,
            child: Semantics(
              container: true,
              liveRegion: true,
              child: Material(
                color: theme.backgroundColor,
                shape: theme.shape,
                child: Padding(
                  padding: InkSnackBar.padding,
                  child: UndoWindowRegion(
                    key: ObjectKey(window),
                    window: window,
                    child: InkSnackBar(
                      message: notice.message,
                      action: InkSnackBarAction(
                        label: notice.action,
                        onPressed: () {
                          _hide();
                          notice.onAction();
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Where the outcome of something started in a sheet is said: on the sheet
/// while it is open, else on the page under it. Captured before the wait.
class NoticePlace {
  NoticePlace.capture(BuildContext context)
    : _host = SheetNoticeHost.maybeOf(context),
      _undo = UndoSnackBar.capture(context),
      _bars = CapturedSnackBars.capture(context),
      _closeLabel = context.l10n.commonClose;

  final SheetNoticeHostState? _host;
  final UndoSnackBar _undo;
  final CapturedSnackBars _bars;
  final String _closeLabel;

  bool get _onSheet => _host?.mounted ?? false;

  void undoable(String message, {required VoidCallback onUndo}) {
    if (_onSheet) {
      _host!.show(message, action: _undo.label, onAction: onUndo);
    } else {
      _undo.show(message, onUndo: onUndo);
    }
  }

  void failure(String what) {
    if (_onSheet) {
      _host!.show(what, action: _closeLabel, onAction: () {});
    } else {
      _bars.showFailure(what: what);
    }
  }
}
