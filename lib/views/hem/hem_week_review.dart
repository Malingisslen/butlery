// lib/views/hem/hem_week_review.dart
//
// The place under Ikväll: at most one card or one band. Owns its controller
// so Hem's view and view model do not grow (hem_section.dart and
// hem_viewmodel.dart sit just under the 500-line limit).
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/services/menu/week_review/week_review_service.dart';
import 'package:butlery/viewmodels/hem/hem_viewmodel.dart';
import 'package:butlery/viewmodels/hem/hem_week_review_controller.dart';
import 'package:butlery/views/hem/week_review_band.dart';
import 'package:butlery/views/hem/week_review_card.dart';
import 'package:butlery/views/hem/week_review_sheet.dart';
import 'package:butlery/widgets/menu/next_week/next_week_messages.dart';

class HemWeekReview extends StatefulWidget {
  const HemWeekReview({this.hem, this.controller, super.key})
    : assert(hem != null || controller != null);

  /// Hem's view model: where today's Sunday dinner is read from.
  final HemViewModel? hem;

  /// For tests; otherwise built from the registered services and Hem's plan.
  final HemWeekReviewController? controller;

  @override
  State<HemWeekReview> createState() => _HemWeekReviewState();
}

class _HemWeekReviewState extends State<HemWeekReview>
    with WidgetsBindingObserver {
  HemWeekReviewController? _controller;
  HemViewModel? _hem;
  DateTime? _readAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller != null) return;
    final injected = widget.controller;
    if (injected != null) {
      _controller = injected;
    } else {
      final hem = widget.hem!;
      _hem = hem..addListener(_onHemChanged);
      _readAt = hem.fetchedAt;
      _controller = HemWeekReviewController.fromServices(hem);
    }
    _controller!.refresh();
  }

  void _onHemChanged() {
    // Hem read the week again (pull to refresh, resume): ask again too.
    final fetchedAt = _hem?.fetchedAt;
    if (fetchedAt != _readAt) {
      _readAt = fetchedAt;
      _controller?.refresh();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _controller?.refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _hem?.removeListener(_onHemChanged);
    if (widget.controller == null) _controller?.dispose();
    super.dispose();
  }

  Future<void> _change(WeekReviewCard card) async {
    final controller = _controller!;
    final answer = await showWeekReviewSheet(
      context,
      card,
      canTakeNextWeek: (d) => controller.canTakeNextWeek(card, d),
    );
    if (answer == null) return;
    final marks = await controller.answer(
      card,
      answer.cooked,
      nextWeekEntryIds: answer.nextWeek,
    );
    if (mounted) showNextWeekMarks(context, marks);
  }

  Future<void> _undo(
    HemWeekReviewController controller,
    WeekReviewBand band,
  ) async {
    final done = await controller.undo();
    if (done && mounted) {
      final l10n = context.l10n;
      SnackBarUtils.showSuccess(
        context,
        band.groceriesTaken
            ? l10n.hemWeekReviewUndone
            : l10n.hemWeekReviewUndoneNothingTaken,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final state = controller.state;
        return switch (state) {
          WeekReviewNone() => const SizedBox.shrink(),
          WeekReviewCard() => WeekReviewCardView(
            card: state,
            busy: controller.busy,
            failed: controller.failed,
            onConfirm: () => controller.answer(state, {
              for (final d in state.dinners) d.entry.id,
            }),
            onChange: () => _change(state),
            onHide: () => controller.hide(state),
          ),
          WeekReviewBand() => WeekReviewBandView(
            canUndo: state.canUndo,
            groceriesTaken: state.groceriesTaken,
            retryLater: controller.retryLater,
            failed: controller.failed,
            busy: controller.busy,
            onUndo: () => _undo(controller, state),
            onClose: () => controller.closeBand(state),
          ),
        };
      },
    );
  }
}
