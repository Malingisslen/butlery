// BUT-2183 5o: the timer chip inside a cooking-mode step is a saffron pill in
// both modes.

library;

import 'package:butlery/widgets/cooking/voice_assist_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/cooking/ingredient_substitution.dart';
import 'package:butlery/services/cooking/step_timer_service.dart';
import 'package:butlery/services/cooking/substitution_suggestion_service.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/persistence_service.dart';
import 'package:butlery/services/voice/tts_service.dart';
import 'package:butlery/services/voice/voice_capture_service.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/views/cooking_mode_view.dart';
import 'package:butlery/views/cooking_mode/cooking_step_card.dart';
import 'package:butlery/widgets/cooking/inline_timer_text.dart';

import '../infrastructure/factories/recipe_factory.dart';
import '../infrastructure/helpers/ink_fill.dart';
import '../infrastructure/mocks/production_mocks.dart';
import '../test_support/semantics_announcement.dart';
import 'package:butlery/widgets/common/input/boxed_stepper.dart';
import 'package:butlery/viewmodels/cooking_mode_viewmodel.dart';

class _MockPersistenceService extends Mock implements PersistenceService {}

class _NoEffects implements CookingSessionEffects {
  @override
  void lockLandscape() {}

  @override
  void lockPortrait() {}

  @override
  void releaseOrientation() {}

  @override
  void keepScreenAwake({required bool on}) {}

  @override
  void edgeToEdge() {}
}

class _FakeTts extends Fake implements TtsService {
  @override
  bool get isAvailable => false;

  @override
  bool get isSpeaking => false;

  @override
  Future<void> init() async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {}
}

class _FakeCapture extends Fake implements VoiceCaptureService {
  @override
  bool get isRecording => false;

  @override
  Future<void> cancelRecording() async {}
}

class _FakeSubstitutions extends Fake implements SubstitutionSuggestionService {
  @override
  Future<List<IngredientSubstitution>> suggestFor(
    String ingredientName,
  ) async => const [];
}

void main() {
  late StepTimerService timers;

  setUp(() {
    final getIt = GetIt.instance;
    if (getIt.isRegistered<PersistenceService>()) {
      getIt.unregister<PersistenceService>();
    }
    if (getIt.isRegistered<OfflineService>()) {
      getIt.unregister<OfflineService>();
    }
    if (getIt.isRegistered<TtsService>()) getIt.unregister<TtsService>();
    if (getIt.isRegistered<VoiceCaptureService>()) {
      getIt.unregister<VoiceCaptureService>();
    }
    if (getIt.isRegistered<StepTimerService>()) {
      getIt.unregister<StepTimerService>();
    }
    if (getIt.isRegistered<SubstitutionSuggestionService>()) {
      getIt.unregister<SubstitutionSuggestionService>();
    }
    production.ServiceLocator.initialize(DIContainer());
    final persistence = _MockPersistenceService();
    when(() => persistence.getInt(any())).thenAnswer((_) async => null);
    when(() => persistence.setInt(any(), any())).thenAnswer((_) async {});
    when(() => persistence.getBool(any())).thenAnswer((_) async => true);
    when(() => persistence.setBool(any(), any())).thenAnswer((_) async {});
    getIt.registerSingleton<PersistenceService>(persistence);
    final offline = MockOfflineService();
    when(() => offline.isOnline).thenReturn(true);
    when(() => offline.addListener(any())).thenReturn(null);
    when(() => offline.removeListener(any())).thenReturn(null);
    getIt.registerSingleton<OfflineService>(offline);
    getIt.registerSingleton<TtsService>(_FakeTts());
    getIt.registerSingleton<VoiceCaptureService>(_FakeCapture());
    timers = StepTimerService();
    getIt.registerSingleton<StepTimerService>(timers);
    getIt.registerSingleton<SubstitutionSuggestionService>(
      _FakeSubstitutions(),
    );
  });

  tearDown(() {
    timers.dispose();
  });

  for (final (mode, theme) in [
    ('light', AppTheme.lightTheme),
    ('dark', AppTheme.darkTheme),
  ]) {
    testWidgets('the step timer chip is a saffron pill ($mode)', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          locale: const Locale('sv'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: CookingModeView(
            recipe: RecipeFactory.build(
              id: 'r1',
              title: 'Köttbullar',
              ingredients: ['500 g blandfärs'],
              instructions: ['Stek bollarna i 10 min.'],
              portions: 4,
            ),
            effects: _NoEffects(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final chip = tester.widget<InlineTimerText>(find.byType(InlineTimerText));
      expect(chip.chipFill, AppModeColors.actionPrimary(theme.brightness));
    });
  }

  testWidgets('the end of a long step scrolls clear of the microphone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        locale: const Locale('sv'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: CookingModeView(
          recipe: RecipeFactory.build(
            id: 'r1',
            title: 'Köttbullar',
            ingredients: ['500 g blandfärs'],
            instructions: [
              'Blanda smeten noga och rulla jämna bollar. ' * 6,
              'Stek.',
            ],
            portions: 4,
          ),
          effects: _NoEffects(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final card = find.byType(CookingStepCard);
    final scroll = tester.state<ScrollableState>(
      find.ancestor(of: card, matching: find.byType(Scrollable)).first,
    );
    expect(scroll.position.maxScrollExtent, greaterThan(0));
    scroll.position.jumpTo(scroll.position.maxScrollExtent);
    await tester.pump();

    expect(
      tester.getRect(card).bottom,
      lessThanOrEqualTo(tester.getRect(find.byType(VoiceAssistButton)).top),
    );
  });

  testWidgets('a step and an ingredient row announce nothing twice', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        locale: const Locale('sv'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: CookingModeView(
          recipe: RecipeFactory.build(
            id: 'r1',
            title: 'Köttbullar',
            ingredients: ['500 g blandfärs'],
            instructions: ['Stek bollarna i 10 min.'],
            portions: 4,
          ),
          effects: _NoEffects(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final step = find.bySemanticsLabel(
      RegExp('Långtryck för att ändra tiden på timern'),
    );
    expect(step, findsWidgets);
    expect(announcedLines(tester, step.first), [
      'Långtryck för att ändra tiden på timern',
    ]);
    expectNothingAnnouncedTwice(tester, step.first);

    final ingredient = find.bySemanticsLabel('500 g blandfärs');
    expect(ingredient, findsOneWidget);
    expect(announcedLines(tester, ingredient), ['500 g blandfärs']);
    handle.dispose();
  });

  testWidgets('the step shows the countdown of its own timer only', (
    tester,
  ) async {
    timers.startTimer(id: 'step-0', duration: const Duration(minutes: 7));
    timers.startTimer(id: 'step-1', duration: const Duration(minutes: 9));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        locale: const Locale('sv'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: CookingModeView(
          recipe: RecipeFactory.build(
            id: 'r1',
            title: 'Köttbullar',
            ingredients: ['500 g blandfärs'],
            instructions: ['Stek bollarna i 10 min.', 'Servera.'],
            portions: 4,
          ),
          effects: _NoEffects(),
        ),
      ),
    );
    await tester.pump();

    // The step has a duration phrase, so its chip carries the clock and the
    // separate countdown line is not drawn.
    final card = find.byType(CookingStepCard);
    expect(
      find.descendant(of: card, matching: find.text('7:00')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: card, matching: find.text('9:00')),
      findsNothing,
    );
    expect(
      find.descendant(of: card, matching: find.text('07:00')),
      findsNothing,
    );

    timers.resetTimer('step-0');
    timers.resetTimer('step-1');
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
  });

  testWidgets('a step without a time phrase shows its running timer as a '
      'countdown line, never another step\'s', (tester) async {
    timers.startTimer(id: 'step-0', duration: const Duration(minutes: 7));
    timers.startTimer(id: 'step-1', duration: const Duration(minutes: 9));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        locale: const Locale('sv'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: CookingModeView(
          recipe: RecipeFactory.build(
            id: 'r1',
            title: 'Köttbullar',
            ingredients: ['500 g blandfärs'],
            instructions: ['Rör om.', 'Servera.'],
            portions: 4,
          ),
          effects: _NoEffects(),
        ),
      ),
    );
    await tester.pump();

    final card = find.byType(CookingStepCard);
    expect(
      find.descendant(of: card, matching: find.text('07:00')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: card, matching: find.text('09:00')),
      findsNothing,
    );

    timers.resetTimer('step-0');
    timers.resetTimer('step-1');
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
  });

  // BUT-1601: the view must hand the view model's step amounts to the step
  // text; each layer passes on its own, so only this pins the join.
  testWidgets('a step shows the ingredient amount and follows the stepper', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        locale: const Locale('sv'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: CookingModeView(
          recipe: RecipeFactory.build(
            id: 'r1',
            title: 'Tomatsås',
            ingredients: ['4 tomater'],
            instructions: ['Tärna tomaterna.'],
            portions: 4,
          ),
          effects: _NoEffects(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    String stepText() => tester
        .widget<RichText>(
          find
              .descendant(
                of: find.byType(InlineTimerText),
                matching: find.byType(RichText),
              )
              .first,
        )
        .text
        .toPlainText();

    expect(stepText(), 'Tärna tomaterna (4).');
    await tester.tap(find.bySemanticsLabel('Öka portioner'));
    await tester.pumpAndSettle();
    expect(stepText(), 'Tärna tomaterna (5).');
  });

  for (final (mode, theme) in [
    ('light', AppTheme.lightTheme),
    ('dark', AppTheme.darkTheme),
  ]) {
    testWidgets('the portions are the recipe page\'s stepper, kept inside its '
        'limits', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          locale: const Locale('sv'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: CookingModeView(
            recipe: RecipeFactory.build(
              id: 'r1',
              title: 'Köttbullar',
              ingredients: ['500 g blandfärs'],
              instructions: ['Stek bollarna.'],
              portions: CookingModeViewModel.minPortions,
            ),
            effects: _NoEffects(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final stepper = tester.widget<BoxedStepper>(find.byType(BoxedStepper));
      expect(stepper.onFewer, isNull);
      await tester.tap(find.bySemanticsLabel('Öka portioner'));
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byType(BoxedStepper),
          matching: find.text('${CookingModeViewModel.minPortions + 1}'),
        ),
        findsOneWidget,
      );
    });

    // The portion buttons stand in the light box, as on the recipe page (U-23).
    testWidgets('a pressed portion button takes the fill of a raised surface '
        '($mode)', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          locale: const Locale('sv'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: CookingModeView(
            recipe: RecipeFactory.build(
              id: 'r1',
              title: 'Köttbullar',
              ingredients: ['500 g blandfärs'],
              instructions: ['Stek bollarna i 10 min.'],
              portions: 4,
            ),
            effects: _NoEffects(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final target = find.descendant(
        of: find.bySemanticsLabel('Öka portioner'),
        matching: find.byType(InkWell),
      );
      final gesture = await holdPress(tester, target);
      final fill = ModeColors.of(theme.brightness).pressedOnRaised;
      expect(paintsInkFill(tester, target, fill), isTrue);
      await gesture.cancel();
    });
  }
}
