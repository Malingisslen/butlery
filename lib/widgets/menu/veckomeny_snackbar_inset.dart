import 'package:flutter/material.dart';

import 'package:butlery/theme/app_dimensions.dart';

/// Floats the week menu's snackbars [AppDimensions.space8] above the footer
/// row (V-19). The Scaffold already lifts a floating snackbar above its
/// bottom navigation bar, so only the gap is set here.
class VeckomenySnackBarInset extends StatelessWidget {
  const VeckomenySnackBarInset({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        snackBarTheme: theme.snackBarTheme.copyWith(
          insetPadding: const EdgeInsets.fromLTRB(
            AppDimensions.space16,
            0,
            AppDimensions.space16,
            AppDimensions.space8,
          ),
        ),
      ),
      child: child,
    );
  }
}
