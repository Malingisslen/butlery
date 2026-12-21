import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/services/cooking/step_timer_service.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_motion.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/cooking/step_timer_widget.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';

/// BUT-406: Widget-level tests. We drive a real [StepTimerService] and
/// pump the widget through its state matrix (running / paused / expired /
/// re-entry) — the service is already thoroughly tested in its own suite
/// so here we only verify the widget renders the right chrome for each
/// state.
void main() {
  Widget harness(
    StepTimerService service, {
    Duration initialDuration = const Duration(minutes: 5),
    String timerId = StepTimerService.defaultTimerId,
    String? sourcePhrase,
    VoidCallback? onExpired,
    bool autoStart = true,
  }) {
    return MaterialApp(
      locale: const Locale('sv'),
      supportedLocales: const [Locale('sv'), Locale('en')],
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Scaffold(
        body: StepTimerWidget(
          service: service,
          timerId: timerId,
          initialDuration: initialDuration,
          sourcePhrase: sourcePhrase,
          onExpired: onExpired,
          autoStart: autoStart,
        ),
      ),
    );
  }

  testWidgets(
    'idle: auto-starts the timer on first build and shows running controls',
    (tester) async {
      final service = StepTimerService();

      await tester.pumpWidget(
        harness(service, initialDuration: const Duration(minutes: 3)),
      );
      // Let the post-frame auto-start fire.
      await tester.pump();

      // mm:ss format with tabular figures.
      expect(find.text('03:00'), findsOneWidget);
      // Running state → Pausa button visible.
      expect(find.text('Pausa'), findsOneWidget);
      expect(service.isRunning, isTrue);

      // Clear the periodic timer before the framework's pending-timer check.
      service.reset();
      await service.dispose();
    },
  );

  testWidgets('the minute buttons move a running timer by a minute', (
    tester,
  ) async {
    final service = StepTimerService();

    await tester.pumpWidget(
      harness(service, initialDuration: const Duration(minutes: 3)),
    );
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('timer-plus-minute')));
    await tester.pump();
    expect(find.text('04:00'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('timer-minus-minute')));
    await tester.tap(find.byKey(const ValueKey('timer-minus-minute')));
    await tester.pump();
    expect(find.text('02:00'), findsOneWidget);

    service.reset();
    await service.dispose();
  });

  testWidgets(
    'the digits are the stat role with tabular figures (R7-3 = C)',
    (tester) async {
      final service = StepTimerService();

      await tester.pumpWidget(
        harness(service, initialDuration: const Duration(minutes: 3)),
      );
      await tester.pump();

      final style = tester.widget<Text>(find.text('03:00')).style!;
      expect(style.fontSize, AppTextStyles.statNumber.fontSize);
      expect(style.fontSize, 38);
      expect(style.fontWeight, AppTextStyles.statNumber.fontWeight);
      expect(style.fontFeatures, contains(const FontFeature.tabularFigures()));

      service.reset();
      await service.dispose();
    },
  );

  testWidgets('running → paused shows "Återuppta" label', (tester) async {
    final service = StepTimerService();

    await tester.pumpWidget(
      harness(service, initialDuration: const Duration(minutes: 2)),
    );
    await tester.pump();

    // Tap pause.
    await tester.tap(find.byTooltip('Pausa'));
    await tester.pump();

    expect(service.isPaused, isTrue);
    expect(find.text('Återuppta'), findsOneWidget);
    expect(find.text('Pausa'), findsNothing);

    await service.dispose();
  });

  testWidgets('expired: fires onExpired callback when timer hits zero', (
    tester,
  ) async {
    var expiredCount = 0;
    final service = StepTimerService();

    await tester.pumpWidget(
      harness(
        service,
        initialDuration: const Duration(seconds: 1),
        onExpired: () => expiredCount++,
      ),
    );
    await tester.pump(); // post-frame auto-start

    // Drive the timer past expiry. StepTimerService uses Timer.periodic(1s),
    // so we need to let wall-clock pass AND the periodic tick fire.
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(); // propagate state change

    expect(expiredCount, 1);
    expect(find.text('00:00'), findsOneWidget);

    // The pulse animation runs forever (reverse-repeat). Reset the service
    // (stops the ticker) then replace the widget tree with an empty scaffold
    // so the AnimationController disposes cleanly.
    service.reset();
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    await service.dispose();
  });

  testWidgets('expired: "Starta timer" runs it again and it expires again', (
    tester,
  ) async {
    var expiredCount = 0;
    final service = StepTimerService();

    await tester.pumpWidget(
      harness(
        service,
        initialDuration: const Duration(seconds: 1),
        onExpired: () => expiredCount++,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(expiredCount, 1);

    await tester.tap(find.byTooltip('Starta timer'));
    await tester.pump();
    expect(service.isRunning, isTrue);
    expect(find.text('Pausa'), findsOneWidget);

    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(expiredCount, 2);

    service.reset();
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    await service.dispose();
  });

  testWidgets('expired: the pulse loops at AppMotion.pulseHalf each way', (
    tester,
  ) async {
    final service = StepTimerService();

    await tester.pumpWidget(
      harness(service, initialDuration: const Duration(seconds: 1)),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();

    final pulse = tester
        .widgetList<AnimatedBuilder>(find.byType(AnimatedBuilder))
        .map((b) => b.animation)
        .whereType<AnimationController>()
        .singleWhere((c) => c.duration == AppMotion.pulseHalf);
    expect(pulse.duration, AppMotion.pulseHalf);
    expect(pulse.isAnimating, isTrue);

    service.reset();
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    await service.dispose();
  });

  testWidgets('expired with reduced motion: tint is static, no pulse loop', (
    tester,
  ) async {
    final service = StepTimerService();

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: harness(service, initialDuration: const Duration(seconds: 1)),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();

    final pulse = tester
        .widgetList<AnimatedBuilder>(find.byType(AnimatedBuilder))
        .map((b) => b.animation)
        .whereType<AnimationController>()
        .singleWhere((c) => c.duration == AppMotion.pulseHalf);
    expect(pulse.isAnimating, isFalse);
    expect(pulse.value, 1.0);

    service.reset();
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    await service.dispose();
  });

  Color displayColor(WidgetTester tester) => tester
      .widget<ColoredBox>(
        find
            .ancestor(
              of: find.text('00:00'),
              matching: find.byType(ColoredBox),
            )
            .first,
      )
      .color;

  testWidgets('expired: the background pulses from surface towards starGold', (
    tester,
  ) async {
    final service = StepTimerService();

    await tester.pumpWidget(
      harness(service, initialDuration: const Duration(seconds: 1)),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();

    final context = tester.element(find.text('00:00'));
    final surface = Theme.of(context).colorScheme.surface;
    final gold = context.modeColors.starGold;
    expect(displayColor(tester), surface);

    await tester.pump(AppMotion.pulseHalf);
    expect(displayColor(tester), gold);

    await tester.pump(AppMotion.pulseHalf);
    expect(displayColor(tester), surface);

    service.reset();
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    await service.dispose();
  });

  testWidgets('expired with reduced motion: the colour rests on starGold', (
    tester,
  ) async {
    final service = StepTimerService();

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: harness(service, initialDuration: const Duration(seconds: 1)),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();

    final gold = tester.element(find.text('00:00')).modeColors.starGold;
    expect(displayColor(tester), gold);
    await tester.pump(AppMotion.pulseHalf * 3);
    expect(displayColor(tester), gold);

    service.reset();
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    await service.dispose();
  });

  testWidgets('re-entry: reopening sheet does not reset a running timer', (
    tester,
  ) async {
    final service = StepTimerService();

    // First pump: service starts.
    await tester.pumpWidget(
      harness(service, initialDuration: const Duration(minutes: 10)),
    );
    await tester.pump();
    expect(service.isRunning, isTrue);

    // Let some time pass on the periodic ticker.
    await tester.pump(const Duration(seconds: 3));
    final remainingAfterTick = service.currentRemaining;
    expect(remainingAfterTick, lessThan(const Duration(minutes: 10)));

    // Simulate reopening the sheet: rebuild widget with same service.
    await tester.pumpWidget(
      harness(service, initialDuration: const Duration(minutes: 10)),
    );
    await tester.pump();

    // Service must still be running with the original countdown, not reset.
    expect(service.isRunning, isTrue);
    expect(
      service.currentRemaining.inSeconds,
      lessThanOrEqualTo(remainingAfterTick.inSeconds),
    );

    service.reset();
    await service.dispose();
  });

  testWidgets(
    'per-timerId (BUT-1242): two widgets on one service drive independent '
    'timers, pausing one leaves the other running',
    (tester) async {
      final service = StepTimerService();

      // Two widgets share the DI-singleton service but each owns a distinct
      // step-N slot — this is the multi-timer wiring from cooking_mode_view.
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('sv'),
          supportedLocales: const [Locale('sv'), Locale('en')],
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: Column(
              children: [
                Expanded(
                  child: StepTimerWidget(
                    service: service,
                    timerId: 'step-0',
                    initialDuration: const Duration(minutes: 10),
                  ),
                ),
                Expanded(
                  child: StepTimerWidget(
                    service: service,
                    timerId: 'step-1',
                    initialDuration: const Duration(minutes: 3),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump(); // post-frame auto-start for both

      expect(service.isRunningFor('step-0'), isTrue);
      expect(service.isRunningFor('step-1'), isTrue);
      // Both countdowns render — distinct because the durations differ.
      expect(find.text('10:00'), findsOneWidget);
      expect(find.text('03:00'), findsOneWidget);

      // Pause the second widget's timer only. The first must keep running.
      await tester.tap(find.byTooltip('Pausa').last);
      await tester.pump();

      expect(service.isPausedFor('step-1'), isTrue);
      expect(
        service.isRunningFor('step-0'),
        isTrue,
        reason: 'pausing step-1 must not touch step-0',
      );

      service.reset();
      service.resetTimer('step-0');
      service.resetTimer('step-1');
      await tester.pumpWidget(const MaterialApp(home: Scaffold()));
      await service.dispose();
    },
  );

  for (final timerId in ['step-0', StepTimerService.defaultTimerId]) {
    testWidgets(
      'reset ($timerId): back to the start time, and it starts again',
      (
        tester,
      ) async {
        final service = StepTimerService();
        var expiredCalls = 0;

        await tester.pumpWidget(
          harness(
            service,
            timerId: timerId,
            initialDuration: const Duration(minutes: 3),
            onExpired: () => expiredCalls++,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));

        await tester.tap(find.byTooltip('Återställ'));
        await tester.pump();
        await tester.pump();

        expect(find.text('03:00'), findsOneWidget);
        expect(expiredCalls, 0);
        expect(service.isRunningFor(timerId), isFalse);

        await tester.tap(find.byTooltip('Starta timer'));
        await tester.pump();

        expect(service.isRunningFor(timerId), isTrue);
        expect(find.text('Pausa'), findsOneWidget);

        service.reset();
        await service.dispose();
      },
    );
  }

  testWidgets('plus and minus one minute move the running timer', (
    tester,
  ) async {
    final service = StepTimerService();
    await tester.pumpWidget(
      harness(service, initialDuration: const Duration(minutes: 5)),
    );
    await tester.pump();

    await tester.tap(find.text('Lägg till en minut'));
    await tester.pump();
    expect(
      service.currentRemainingFor(StepTimerService.defaultTimerId).inSeconds,
      closeTo(360, 1),
    );

    await tester.tap(find.text('Dra av en minut'));
    await tester.tap(find.text('Dra av en minut'));
    await tester.pump();
    expect(
      service.currentRemainingFor(StepTimerService.defaultTimerId).inSeconds,
      closeTo(240, 1),
    );

    service.reset();
    await service.dispose();
  });

  testWidgets(
    'opened for changing the time, it starts nothing until Starta is pressed '
    'and starts on the time picked with plus',
    (tester) async {
      final service = StepTimerService();
      await tester.pumpWidget(
        harness(
          service,
          initialDuration: const Duration(minutes: 3),
          timerId: 'step-1',
          autoStart: false,
        ),
      );
      await tester.pump();
      expect(service.isRunningFor('step-1'), isFalse);
      expect(find.text('03:00'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('timer-plus-minute')));
      await tester.pump();
      expect(find.text('04:00'), findsOneWidget);
      expect(service.isRunningFor('step-1'), isFalse);

      await tester.tap(find.byIcon(ButleryIcons.playOutline));
      await tester.pump();
      expect(service.isRunningFor('step-1'), isTrue);
      expect(service.currentRemainingFor('step-1').inMinutes, 4);

      service.resetTimer('step-1');
      await service.dispose();
    },
  );
}
