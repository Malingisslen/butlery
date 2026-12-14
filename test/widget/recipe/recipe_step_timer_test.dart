// Receptsidan skiva 4, PR 2: the step timer counts down in its chip (A) and a
// small clock in the corner carries it when the step has scrolled away (C).

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/services/cooking/step_timer_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/utils/duration_parser.dart';
import 'package:butlery/widgets/cooking/inline_timer_text.dart';
import 'package:butlery/widgets/recipe/recipe_step_row.dart';
import 'package:butlery/widgets/recipe/recipe_step_timer.dart';

Widget _app(Widget body) => MaterialApp(
  theme: AppTheme.lightTheme,
  locale: const Locale('sv', 'SE'),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: const [
    AppLocalizations.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  home: Scaffold(body: body),
);

const _instruction = 'Låt koka i 5 minuter.';
const _match = DurationMatch(
  start: 11,
  end: 20,
  duration: Duration(minutes: 5),
);

void main() {
  test('the clock rounds up and never shows 0:00 while time is left', () {
    expect(formatTimerClock(const Duration(seconds: 272)), '4:32');
    expect(formatTimerClock(const Duration(milliseconds: 271100)), '4:32');
    expect(formatTimerClock(const Duration(minutes: 5)), '5:00');
    expect(formatTimerClock(Duration.zero), '0:00');
  });

  group('the chip in a step row', () {
    Widget row(TimerChipView? chip) => _app(
      RecipeStepRow(
        text: _instruction,
        isDone: false,
        isActive: true,
        onToggle: () {},
        onTimerTap: (_) {},
        timerChip: chip,
      ),
    );

    testWidgets('shows the phrase before a timer is started', (tester) async {
      await tester.pumpWidget(row(null));
      expect(find.text('5 minuter'), findsOneWidget);
    });

    testWidgets('a running timer replaces the phrase with the time left', (
      tester,
    ) async {
      await tester.pumpWidget(
        row(
          const TimerChipView(
            label: '4:32',
            mode: TimerChipMode.running,
            progress: 0.1,
          ),
        ),
      );
      expect(find.text('4:32'), findsOneWidget);
      expect(find.text('5 minuter'), findsNothing);
    });

    testWidgets('a paused and a finished timer say so', (tester) async {
      await tester.pumpWidget(
        row(
          const TimerChipView(
            label: 'Pausad 4:32',
            mode: TimerChipMode.paused,
            progress: 0.1,
          ),
        ),
      );
      expect(find.text('Pausad 4:32'), findsOneWidget);

      await tester.pumpWidget(
        row(const TimerChipView(label: 'Klart', mode: TimerChipMode.finished)),
      );
      expect(find.text('Klart'), findsOneWidget);
    });
  });

  group('a tap on the chip', () {
    late StepTimerService service;
    const id = 'recipe-step:r1:2';

    setUp(() => service = StepTimerService());
    tearDown(() => service.dispose());

    Widget tapper() => _app(
      Builder(
        builder: (context) => TextButton(
          onPressed: () => handleRecipeStepTimerTap(
            context,
            service: service,
            recipeId: 'r1',
            stepIndex: 2,
            instruction: _instruction,
            match: _match,
          ),
          child: const Text('tap'),
        ),
      ),
    );

    testWidgets('the first one starts the timer and says so', (tester) async {
      await tester.pumpWidget(tapper());
      await tester.tap(find.text('tap'));
      await tester.pump();

      final entry = service.currentTimers.single;
      expect(entry.id, id);
      expect(entry.isRunning, isTrue);
      expect(entry.total, const Duration(minutes: 5));
      expect(entry.label, _instruction);
      expect(find.textContaining('Timern går'), findsOneWidget);
      expect(find.byKey(const ValueKey('timer-plus-minute')), findsNothing);

      service.resetTimer(id);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('one on a running timer opens the sheet and keeps it', (
      tester,
    ) async {
      service.startTimer(
        id: id,
        duration: const Duration(minutes: 5),
        label: _instruction,
      );
      await tester.pumpWidget(tapper());
      await tester.tap(find.text('tap'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('timer-plus-minute')), findsOneWidget);
      expect(service.currentTimers.single.isRunning, isTrue);

      service.resetTimer(id);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('one on a finished timer clears it', (tester) async {
      service.startTimer(
        id: id,
        duration: const Duration(seconds: 1),
        label: _instruction,
      );
      await tester.pumpWidget(tapper());
      await tester.pump(const Duration(seconds: 3));
      expect(service.currentTimers.single.isExpired, isTrue);

      await tester.tap(find.text('tap'));
      await tester.pump();
      expect(service.currentTimers, isEmpty);
    });
  });

  group('the corner clock', () {
    late StepTimerService service;
    const id = 'recipe-step:r1:2';

    setUp(() {
      service = StepTimerService()
        ..startTimer(
          id: id,
          duration: const Duration(minutes: 5),
          label: _instruction,
        );
    });
    tearDown(() async {
      service.resetTimer(id);
      await service.dispose();
    });

    Widget host(Widget child, {String recipeId = 'r1'}) => _app(
      RecipeTimerClockHost(recipeId: recipeId, service: service, child: child),
    );

    testWidgets('shows the time left and the step when no row is on screen', (
      tester,
    ) async {
      await tester.pumpWidget(host(const SizedBox.expand()));
      expect(find.text('5:00'), findsOneWidget);
      expect(find.text('Steg 3'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the same recipe mounted twice shares no row key', (
      tester,
    ) async {
      Widget row() => Builder(
        builder: (context) => Container(
          key: RecipeTimerRowKeys.of(context)!.keyFor(id),
          height: 50,
        ),
      );
      await tester.pumpWidget(
        _app(
          Column(
            children: [
              Expanded(
                child: RecipeTimerClockHost(
                  recipeId: 'r1',
                  service: service,
                  child: row(),
                ),
              ),
              Expanded(
                child: RecipeTimerClockHost(
                  recipeId: 'r1',
                  service: service,
                  child: row(),
                ),
              ),
            ],
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('stays away while the step row is on screen', (tester) async {
      await tester.pumpWidget(
        host(
          Padding(
            padding: const EdgeInsets.only(top: 200),
            child: Builder(
              builder: (context) => Container(
                key: RecipeTimerRowKeys.of(context)!.keyFor(id),
                height: 50,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('Steg 3'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a timer of another recipe is not shown', (tester) async {
      await tester.pumpWidget(host(const SizedBox.expand(), recipeId: 'r2'));
      expect(find.text('Steg 3'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a tap opens the timer sheet', (tester) async {
      await tester.pumpWidget(host(const SizedBox.expand()));
      await tester.tap(find.text('Steg 3'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('timer-plus-minute')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
