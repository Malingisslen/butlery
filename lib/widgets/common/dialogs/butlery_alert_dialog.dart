// The AlertDialog every shared dialog shell draws through.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/common/layout/word_fit.dart';

/// An [AlertDialog] whose title, body and buttons share one side margin, and
/// whose body shows a scrollbar when it does not fit.
///
/// Flutter shrinks [AlertDialog.titlePadding] and `contentPadding` as the text
/// grows but leaves the actions' padding, so the padding sits on the children.
class ButleryAlertDialog extends StatefulWidget {
  const ButleryAlertDialog({
    this.title,
    this.body,
    this.actions,
    this.scrollable = true,
    this.titleScrolls = false,
    super.key,
  });

  final Widget? title;
  final Widget? body;
  final List<Widget>? actions;

  /// False for a body that does its own scrolling.
  final bool scrollable;

  /// The title scrolls away with the body, for a title that may not leave the
  /// body any height.
  final bool titleScrolls;

  @override
  State<ButleryAlertDialog> createState() => _ButleryAlertDialogState();
}

class _ButleryAlertDialogState extends State<ButleryAlertDialog> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Widget _scrolling(BuildContext context, Widget child) {
    final ambient = ScrollConfiguration.of(context);
    return ScrollConfiguration(
      behavior: ambient.copyWith(scrollbars: false),
      // The theme's thumb is hard to see on the dialog's paper.
      child: RawScrollbar(
        controller: _scroll,
        thumbVisibility: true,
        thumbColor: Theme.of(context).colorScheme.onSurfaceVariant,
        thickness: AppDimensions.space4,
        radius: const Radius.circular(AppDimensions.radiusPill),
        child: SingleChildScrollView(
          controller: _scroll,
          // Scroll views inside the body keep their own scrollbars.
          child: ScrollConfiguration(behavior: ambient, child: child),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final body = widget.body;
    final large = isLargeText(context);
    final margin = large ? AppDimensions.space16 : AppDimensions.space24;
    final head = widget.title == null
        ? null
        : Padding(
            padding: EdgeInsets.fromLTRB(
              margin,
              margin,
              margin,
              body == null ? AppDimensions.space16 + AppDimensions.space4 : 0,
            ),
            child: widget.title,
          );
    final headScrolls = widget.titleScrolls && widget.scrollable;
    Widget? content;
    if (body != null) {
      final sides = EdgeInsets.symmetric(horizontal: margin);
      final ends = EdgeInsets.only(
        top: AppDimensions.space16,
        bottom: margin,
      );
      final padded = Padding(padding: sides, child: body);
      if (headScrolls && head != null) {
        content = _scrolling(
          context,
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                // Elsewhere AlertDialog's own label already names the route.
                namesRoute: defaultTargetPlatform == TargetPlatform.macOS,
                container: true,
                child: DefaultTextStyle(
                  style:
                      Theme.of(context).dialogTheme.titleTextStyle ??
                      Theme.of(context).textTheme.headlineSmall!,
                  child: head,
                ),
              ),
              Padding(padding: ends, child: padded),
            ],
          ),
        );
      } else {
        content = Padding(
          padding: ends,
          child: widget.scrollable ? _scrolling(context, padded) : padded,
        );
      }
    }
    return AlertDialog(
      titlePadding: EdgeInsets.zero,
      contentPadding: EdgeInsets.zero,
      title: headScrolls && body != null ? null : head,
      content: content,
      actionsPadding: large
          ? EdgeInsets.fromLTRB(margin, 0, margin, margin)
          : null,
      actions: widget.actions,
    );
  }
}
