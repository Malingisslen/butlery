// lib/widgets/common/sheets/butlery_sheet_frame.dart
//
// The one body a sheet draws under its head: 16 dp at the sides, 24 at the
// bottom, so no sheet writes its own margins.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_header.dart';

/// A sheet's head and a scrolling body that stays above the keyboard.
class ButlerySheetFrame extends StatelessWidget {
  const ButlerySheetFrame({
    required this.title,
    required this.child,
    super.key,
  });

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ButlerySheetHeader(
              title: title,
              closeLabel: context.l10n.commonClose,
            ),
            ButlerySheetBody(child: child),
          ],
        ),
      ),
    );
  }
}

/// The padding of a sheet's content, for a sheet that draws its own head or
/// its own scrolling.
class ButlerySheetBody extends StatelessWidget {
  const ButlerySheetBody({
    required this.child,
    this.top = AppDimensions.space8,
    super.key,
  });

  final Widget child;
  final double top;

  /// For a list body: the same sides and bottom.
  static EdgeInsets listPadding({double top = AppDimensions.space8}) {
    return EdgeInsets.fromLTRB(
      AppDimensions.layoutMargin,
      top,
      AppDimensions.layoutMargin,
      AppDimensions.space24,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: listPadding(top: top),
      child: child,
    );
  }
}
