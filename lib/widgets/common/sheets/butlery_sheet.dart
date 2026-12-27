// lib/widgets/common/sheets/butlery_sheet.dart
//
// The one way a bottom sheet opens (BUT-2373).
// The frame lives in the theme
// (NavigationThemes.bottomSheetTheme), so this helper takes no shape or
// colour; test/architecture/bottom_sheet_helper_test.dart keeps raw
// showModalBottomSheet calls out of lib/.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/utils/reduced_motion.dart';

/// Opens [builder] in a bottom sheet with the handle on.
///
/// The sheet may grow with its content up to the screen height inside the
/// safe area, so [builder] returns content that sizes itself: a
/// `Column(mainAxisSize: MainAxisSize.min)`, a shrink-wrapped list, or a
/// `DraggableScrollableSheet`. [maxHeightFraction] caps a sheet whose content
/// would otherwise fill the screen.
Future<T?> showButlerySheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isDismissible = true,
  bool enableDrag = true,
  bool useRootNavigator = false,
  double? maxHeightFraction,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    useRootNavigator: useRootNavigator,
    sheetAnimationStyle: motionStyle(context),
    // A height cap keeps the theme's width cap.
    constraints: maxHeightFraction == null
        ? null
        : (Theme.of(context).bottomSheetTheme.constraints ??
                  const BoxConstraints())
              .copyWith(
                maxHeight:
                    MediaQuery.sizeOf(context).height * maxHeightFraction,
              ),
    builder: (context) => _SemanticsRefresh(child: Builder(builder: builder)),
  );
}

/// BUT-2711: a sheet that grew while another route covered it keeps its old
/// position in the semantics tree (Flutter 3.44.9). When it is on top again,
/// everything above it is asked to say where it is once more.
class _SemanticsRefresh extends StatefulWidget {
  const _SemanticsRefresh({required this.child});

  final Widget child;

  @override
  State<_SemanticsRefresh> createState() => _SemanticsRefreshState();
}

class _SemanticsRefreshState extends State<_SemanticsRefresh> {
  Animation<double>? _cover;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final cover = ModalRoute.of(context)?.secondaryAnimation;
    if (cover == _cover) return;
    _cover?.removeStatusListener(_onCover);
    _cover = cover?..addStatusListener(_onCover);
  }

  void _onCover(AnimationStatus status) {
    // Dismissed: the route on top is gone.
    if (status != AnimationStatus.dismissed) return;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => _refresh())
      ..scheduleFrame();
  }

  @override
  void dispose() {
    _cover?.removeStatusListener(_onCover);
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    for (
      var node = context.findRenderObject();
      node != null;
      node = node.parent
    ) {
      node.markNeedsSemanticsUpdate();
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
