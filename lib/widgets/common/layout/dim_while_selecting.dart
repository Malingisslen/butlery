import 'package:flutter/widgets.dart';

/// Hem's top band while recipes are being selected: it stays as a dimmed
/// surface above the selection row and the recipes, and cannot be used.
class DimWhileSelecting extends StatelessWidget {
  const DimWhileSelecting({
    super.key,
    required this.selecting,
    required this.child,
  });

  static const double dimmedOpacity = 0.38;

  final bool selecting;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!selecting) return child;
    return ExcludeSemantics(
      child: ExcludeFocus(
        child: IgnorePointer(
          child: Opacity(opacity: dimmedOpacity, child: child),
        ),
      ),
    );
  }
}
