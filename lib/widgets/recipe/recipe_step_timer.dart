// lib/widgets/recipe/recipe_step_timer.dart

import 'package:flutter/material.dart';
import 'package:butlery/core/utils/haptics.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/captured_snackbars.dart';
import 'package:butlery/services/cooking/step_timer_service.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/utils/duration_parser.dart';
import 'package:butlery/widgets/common/buttons/animated_pressable.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/common/surfaces/butlery_outlined_box.dart';
import 'package:butlery/widgets/cooking/inline_timer_text.dart';
import 'package:butlery/widgets/cooking/step_timer_widget.dart';

const _idPrefix = 'recipe-step:';

/// One timer per step of a recipe, so two steps can run at once and the
/// ones in cooking mode (`step-N`) are never touched.
String recipeStepTimerId(String recipeId, int stepIndex) =>
    '$_idPrefix$recipeId:$stepIndex';

bool _isRecipeTimer(String id, String recipeId) =>
    id.startsWith('$_idPrefix$recipeId:');

int _stepOf(String id) => int.tryParse(id.split(':').last) ?? 0;

/// Minutes and seconds, rounded up so the chip never shows 0:00 while the
/// timer still runs.
String formatTimerClock(Duration d) {
  final total = d.inMilliseconds <= 0 ? 0 : (d.inMilliseconds + 999) ~/ 1000;
  final seconds = (total % 60).toString().padLeft(2, '0');
  return '${total ~/ 60}:$seconds';
}

/// The chip's look for a timer entry, or null for a step with no timer.
TimerChipView? timerChipViewFor(BuildContext context, StepTimerEntry? entry) {
  if (entry == null) return null;
  final clock = formatTimerClock(entry.remaining);
  if (entry.isExpired) {
    return TimerChipView(
      label: context.l10n.timerChipDone,
      mode: TimerChipMode.finished,
    );
  }
  final total = entry.total.inMilliseconds;
  final used = total <= 0 ? 0.0 : 1 - entry.remaining.inMilliseconds / total;
  return TimerChipView(
    label: entry.isPaused ? context.l10n.timerChipPaused(clock) : clock,
    mode: entry.isPaused ? TimerChipMode.paused : TimerChipMode.running,
    progress: used,
  );
}

/// Rebuilds [builder] with the timer entry of [timerId] as it ticks.
class RecipeStepTimerBuilder extends StatelessWidget {
  const RecipeStepTimerBuilder({
    required this.service,
    required this.timerId,
    required this.builder,
    super.key,
  });

  final StepTimerService service;
  final String timerId;
  final Widget Function(BuildContext context, TimerChipView? chip) builder;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<StepTimerEntry>>(
      stream: service.timers,
      initialData: service.currentTimers,
      builder: (context, snapshot) {
        final entry = (snapshot.data ?? const <StepTimerEntry>[])
            .where((e) => e.id == timerId)
            .firstOrNull;
        return builder(context, timerChipViewFor(context, entry));
      },
    );
  }
}

/// Opens the timer sheet for an existing timer. Closing it leaves the timer
/// running, as the sheet always has.
void openRecipeTimerSheet(
  BuildContext context, {
  required StepTimerService service,
  required String timerId,
  required Duration duration,
  required String phrase,
  Future<void> Function()? beforeStart,
}) {
  final snackBars = CapturedSnackBars.capture(context);
  final timerExpired = context.l10n.timerExpired;
  showButlerySheet<void>(
    context: context,
    builder: (sheetContext) => StepTimerWidget(
      service: service,
      timerId: timerId,
      initialDuration: duration,
      sourcePhrase: phrase,
      beforeStart: beforeStart,
      onExpired: () {
        AppHaptics.medium();
        snackBars.showConfirmation(timerExpired);
      },
    ),
  );
}

/// A tap on a step's timer chip. The first tap starts the timer and says so;
/// a running or paused one opens the sheet; a finished one is cleared.
Future<void> handleRecipeStepTimerTap(
  BuildContext context, {
  required StepTimerService service,
  required String recipeId,
  required int stepIndex,
  required String instruction,
  required DurationMatch match,
  Future<void> Function()? beforeStart,
}) async {
  final id = recipeStepTimerId(recipeId, stepIndex);
  final entry = service.currentTimers.where((e) => e.id == id).firstOrNull;
  if (entry != null && entry.isExpired) {
    service.resetTimer(id);
    return;
  }
  if (entry != null) {
    openRecipeTimerSheet(
      context,
      service: service,
      timerId: id,
      duration: match.duration,
      phrase: instruction,
    );
    return;
  }
  final snackBars = CapturedSnackBars.capture(context);
  final started = context.l10n.timerStartedToast;
  if (beforeStart != null) await beforeStart();
  service.startTimer(id: id, duration: match.duration, label: instruction);
  snackBars.showConfirmation(started);
}

/// Where the on-screen test finds a step's row: the clock shows only for a
/// timer whose step has scrolled out of view. One registry belongs to each
/// [RecipeTimerClockHost], so the same recipe open twice never shares a key.
class RecipeTimerRowKeys {
  final Map<String, GlobalKey> _keys = {};

  /// The registry of the nearest host, or null where no host wraps the page.
  static RecipeTimerRowKeys? of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_RowKeysScope>()?.keys;

  GlobalKey keyFor(String timerId) => _keys.putIfAbsent(timerId, GlobalKey.new);

  bool isOnScreen(String timerId, Size screen) {
    final box = _keys[timerId]?.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return false;
    final top = box.localToGlobal(Offset.zero).dy;
    return top + box.size.height > kToolbarHeight &&
        top < screen.height - AppDimensions.minTouchTarget * 3;
  }
}

class _RowKeysScope extends InheritedWidget {
  const _RowKeysScope({required this.keys, required super.child});

  final RecipeTimerRowKeys keys;

  @override
  bool updateShouldNotify(_RowKeysScope old) => keys != old.keys;
}

/// Puts a small clock in the corner with the running time of the recipe's
/// soonest timer, while no step row of it is on screen.
class RecipeTimerClockHost extends StatefulWidget {
  const RecipeTimerClockHost({
    required this.recipeId,
    required this.service,
    required this.child,
    super.key,
  });

  final String recipeId;
  final StepTimerService service;
  final Widget child;

  @override
  State<RecipeTimerClockHost> createState() => _RecipeTimerClockHostState();
}

class _RecipeTimerClockHostState extends State<RecipeTimerClockHost> {
  final _rowKeys = RecipeTimerRowKeys();
  bool _recheckQueued = false;
  List<StepTimerEntry> _entries = const [];
  Set<String> _onScreen = const {};

  // Layout is read after the frame, never while building: a row built in this
  // very frame has no size yet.
  void _recheck() {
    if (_recheckQueued) return;
    _recheckQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _recheckQueued = false;
      if (!mounted) return;
      final screen = MediaQuery.sizeOf(context);
      final now = {
        for (final e in _entries)
          if (_rowKeys.isOnScreen(e.id, screen)) e.id,
      };
      if (now.length != _onScreen.length || !now.containsAll(_onScreen)) {
        setState(() => _onScreen = now);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        NotificationListener<ScrollNotification>(
          onNotification: (_) {
            _recheck();
            return false;
          },
          child: _RowKeysScope(keys: _rowKeys, child: widget.child),
        ),
        PositionedDirectional(
          end: AppDimensions.space16,
          bottom: AppDimensions.space16,
          child: StreamBuilder<List<StepTimerEntry>>(
            stream: widget.service.timers,
            initialData: widget.service.currentTimers,
            builder: (context, snapshot) {
              _entries = [
                for (final e in snapshot.data ?? const <StepTimerEntry>[])
                  if (_isRecipeTimer(e.id, widget.recipeId)) e,
              ];
              _recheck();
              final shown = _entries
                  .where((e) => !_onScreen.contains(e.id))
                  .toList();
              if (shown.isEmpty) return const SizedBox.shrink();
              final entry = shown.first;
              return _TimerClock(
                entry: entry,
                extra: shown.length - 1,
                onTap: () {
                  if (entry.isExpired) {
                    widget.service.resetTimer(entry.id);
                    return;
                  }
                  openRecipeTimerSheet(
                    context,
                    service: widget.service,
                    timerId: entry.id,
                    duration: entry.total,
                    phrase: entry.label,
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

class _TimerClock extends StatelessWidget {
  const _TimerClock({
    required this.entry,
    required this.extra,
    required this.onTap,
  });

  final StepTimerEntry entry;
  final int extra;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final done = entry.isExpired;
    final fill = done
        ? AppModeColors.actionPrimary(cs.brightness)
        : cs.onSurface;
    final onFill = done
        ? AppModeColors.onActionPrimary(cs.brightness)
        : cs.surface;
    final clock = done
        ? context.l10n.timerChipDone
        : formatTimerClock(entry.remaining);
    final step = context.l10n.timerPillStep(_stepOf(entry.id) + 1);
    return Semantics(
      label: context.l10n.a11yOpenRecipeTimer,
      button: true,
      child: AnimatedPressable(
        enableHapticFeedback: false,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: ButleryOutlinedBox(
            color: fill,
            borderRadius: BorderRadius.circular(AppDimensions.radiusPill),
            constraints: const BoxConstraints(
              minHeight: AppDimensions.minTouchTarget,
            ),
            padding: const EdgeInsets.symmetric(
              horizontal: AppDimensions.space16,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ButleryIcon(
                  ButleryIcons.clock,
                  size: AppDimensions.iconSizeS,
                  color: onFill,
                ),
                const SizedBox(width: AppDimensions.space8),
                Text(
                  clock,
                  style: AppTextStyles.bodyLargeBold.copyWith(
                    color: onFill,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: AppDimensions.space8),
                Text(
                  extra > 0 ? '$step +$extra' : step,
                  style: AppTextStyles.bodySmall.copyWith(color: onFill),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
