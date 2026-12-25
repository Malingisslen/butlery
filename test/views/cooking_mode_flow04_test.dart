/// P6-U04 · Flow 04, cooking mode
///
/// - Back and close leave at once, on any step, with no question.
/// - The step you left on is where the same recipe opens again, until Klart.
/// - The last step carries "Klart", which leaves with the [CookedAmount]
///   so the recipe detail counts the recipe as cooked.
/// - Landscape is forced only under 768 px on the shortest side.
/// - A recipe without steps is not a cooking session: no forced rotation, no
///   kept-awake screen, no "lagar just nu" signal — and it offers "Skriv
///   stegen" and "Till inköpslistan".
library;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/cooking/ingredient_substitution.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/recipe/cooked_amount.dart';
import 'package:butlery/services/cooking/step_timer_service.dart';
import 'package:butlery/services/cooking/substitution_suggestion_service.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/persistence_service.dart';
import 'package:butlery/services/voice/tts_service.dart';
import 'package:butlery/services/voice/voice_capture_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/cooking_mode_viewmodel.dart';
import 'package:butlery/services/cooking/cooking_step_memory.dart';
import 'package:butlery/views/cooking_mode_view.dart';
import 'package:butlery/widgets/cooking/inline_timer_text.dart';
import 'package:butlery/widgets/cooking/voice_assist_button.dart';

import '../infrastructure/factories/recipe_factory.dart';
import '../infrastructure/mocks/production_mocks.dart';

class _MockPersistenceService extends Mock implements PersistenceService {}

class _FakeEffects implements CookingSessionEffects {
  final List<String> calls = [];

  @override
  void lockLandscape() => calls.add('lock');

  @override
  void lockPortrait() => calls.add('portrait');

  @override
  void releaseOrientation() => calls.add('release');

  @override
  void keepScreenAwake({required bool on}) => calls.add(on ? 'awake' : 'sleep');

  @override
  void edgeToEdge() => calls.add('edge');
}

class _SpyVm extends CookingModeViewModel {
  _SpyVm({required super.recipe});

  int enters = 0;
  int exits = 0;

  @override
  Future<void> onEnter() {
    enters++;
    return super.onEnter();
  }

  @override
  Future<void> onExit() {
    exits++;
    return super.onExit();
  }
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

Recipe _recipe({List<String>? steps, List<String>? ingredients}) =>
    RecipeFactory.build(
      id: 'r1',
      title: 'Köttbullar',
      ingredients: ingredients ?? ['500 g blandfärs'],
      instructions:
          steps ?? ['Fräs löken.', 'Blanda färsen.', 'Stek bollarna.'],
      portions: 4,
    );

void main() {
  final sv = AppLocalizationsSv();
  late StepTimerService timers;

  setUp(() {
    CookingStepMemory.reset();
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

  group('CookingSessionLifecycle', () {
    test('a phone (shortest side 400) is forced to landscape', () {
      final effects = _FakeEffects();
      final vm = _SpyVm(recipe: _recipe());
      addTearDown(vm.dispose);
      final lifecycle = CookingSessionLifecycle(vm: vm, effects: effects);

      lifecycle.start(const Size(400, 860));
      expect(effects.calls, ['lock', 'awake', 'edge']);
      expect(vm.enters, 1);

      lifecycle.end();
      expect(effects.calls, [
        'lock',
        'awake',
        'edge',
        'release',
        'sleep',
        'edge',
      ]);
      expect(vm.exits, 1);
    });

    test('a tablet (shortest side 800) follows the device', () {
      final effects = _FakeEffects();
      final vm = _SpyVm(recipe: _recipe());
      addTearDown(vm.dispose);
      final lifecycle = CookingSessionLifecycle(vm: vm, effects: effects);

      lifecycle.start(const Size(800, 1280));
      lifecycle.end();

      expect(effects.calls, isNot(contains('lock')));
      expect(effects.calls, isNot(contains('release')));
      expect(effects.calls, containsAllInOrder(['awake', 'sleep']));
    });

    test('a phone can flip between the forced landscape and upright', () {
      final effects = _FakeEffects();
      final vm = _SpyVm(recipe: _recipe());
      addTearDown(vm.dispose);
      final lifecycle = CookingSessionLifecycle(vm: vm, effects: effects);

      lifecycle.start(const Size(400, 860));
      expect(lifecycle.canRotate, isTrue);

      lifecycle.toggleOrientation();
      lifecycle.toggleOrientation();

      expect(effects.calls.skip(3), ['portrait', 'lock']);
    });

    test('a tablet has nothing to flip', () {
      final effects = _FakeEffects();
      final vm = _SpyVm(recipe: _recipe());
      addTearDown(vm.dispose);
      final lifecycle = CookingSessionLifecycle(vm: vm, effects: effects);

      lifecycle.start(const Size(800, 1280));
      lifecycle.toggleOrientation();

      expect(lifecycle.canRotate, isFalse);
      expect(effects.calls, isNot(contains('portrait')));
    });

    test('the rule is the shortest side, under 768', () {
      expect(cookingForcesLandscape(const Size(767, 1400)), isTrue);
      expect(cookingForcesLandscape(const Size(1400, 767)), isTrue);
      expect(cookingForcesLandscape(const Size(768, 1024)), isFalse);
    });

    test(
      'a recipe without steps: no rotation, no wakelock, no "lagar just nu"',
      () {
        final effects = _FakeEffects();
        final vm = _SpyVm(recipe: _recipe(steps: const []));
        addTearDown(vm.dispose);
        final lifecycle = CookingSessionLifecycle(vm: vm, effects: effects);

        lifecycle.start(const Size(400, 860));
        lifecycle.end();

        expect(effects.calls, isEmpty);
        expect(vm.enters, 0);
        expect(vm.exits, 0);
      },
    );
  });

  Widget host(Widget Function(BuildContext) open, {List<Object?>? results}) =>
      MaterialApp(
        theme: AppTheme.lightTheme,
        locale: const Locale('sv'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async {
                  final result = await Navigator.of(context).push<Object?>(
                    MaterialPageRoute(builder: open),
                  );
                  results?.add(result);
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );

  group('CookingModeView · a recipe without steps', () {
    testWidgets('shows the drawn empty state and touches no device effect', (
      tester,
    ) async {
      final effects = _FakeEffects();
      final results = <Object?>[];
      await tester.pumpWidget(
        host(
          (_) => CookingModeView(
            recipe: _recipe(steps: const []),
            effects: effects,
          ),
          results: results,
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text(sv.cookingNoStepsTitle), findsOneWidget);
      expect(find.text(sv.cookingNoStepsBody), findsOneWidget);
      expect(find.text(sv.cookingNoStepsShopping), findsOneWidget);
      expect(effects.calls, isEmpty);

      await tester.tap(find.text(sv.cookingNoStepsWrite));
      await tester.pumpAndSettle();
      expect(results, [CookingModeExit.editRecipe]);
      expect(effects.calls, isEmpty);
    });

    testWidgets('"Till inköpslistan" returns to the recipe with that choice', (
      tester,
    ) async {
      final results = <Object?>[];
      await tester.pumpWidget(
        host(
          (_) => CookingModeView(
            recipe: _recipe(steps: const []),
            effects: _FakeEffects(),
          ),
          results: results,
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.tap(find.text(sv.cookingNoStepsShopping));
      await tester.pumpAndSettle();
      expect(results, [CookingModeExit.toShoppingList]);
    });

    testWidgets('no ingredients either: only "Skriv stegen"', (tester) async {
      await tester.pumpWidget(
        host(
          (_) => CookingModeView(
            recipe: _recipe(steps: const [], ingredients: const []),
            effects: _FakeEffects(),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text(sv.cookingNoStepsBodyNoIngredients), findsOneWidget);
      expect(find.text(sv.cookingNoStepsShopping), findsNothing);
      expect(find.text(sv.cookingNoStepsWrite), findsOneWidget);
    });

    // Q6-05 = C (produktbeslut 2026-09-27): on someone else's recipe the
    // first action is "Spara min kopia", and it leaves with saveCopy, which
    // recipe detail turns into the user's own copy
    testWidgets('someone else\'s recipe: "Spara min kopia" instead of '
        '"Skriv stegen", and it asks for a copy', (tester) async {
      final results = <Object?>[];
      await tester.pumpWidget(
        host(
          (_) => CookingModeView(
            recipe: _recipe(steps: const []),
            copyInsteadOfEdit: true,
            effects: _FakeEffects(),
          ),
          results: results,
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text(sv.cookingNoStepsSaveCopy), findsOneWidget);
      expect(find.text(sv.cookingNoStepsWrite), findsNothing);
      expect(find.text(sv.cookingNoStepsBodyOthers), findsOneWidget);
      expect(find.text(sv.cookingNoStepsShopping), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('cooking-no-steps-save-copy')),
      );
      await tester.pumpAndSettle();
      expect(results, [CookingModeExit.saveCopy]);
    });

    testWidgets('someone else\'s recipe without ingredients says the steps '
        'go in the copy', (tester) async {
      await tester.pumpWidget(
        host(
          (_) => CookingModeView(
            recipe: _recipe(steps: const [], ingredients: const []),
            copyInsteadOfEdit: true,
            effects: _FakeEffects(),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(
        find.text(sv.cookingNoStepsBodyOthersNoIngredients),
        findsOneWidget,
      );
      expect(find.text(sv.cookingNoStepsSaveCopy), findsOneWidget);
      expect(find.text(sv.cookingNoStepsShopping), findsNothing);
    });
  });

  group('CookingModeView · leaving and finishing', () {
    Future<void> openCooking(
      WidgetTester tester, {
      List<Object?>? results,
      _FakeEffects? effects,
      List<String>? ingredients,
    }) async {
      // A landscape phone (shortest side 720): the split layout needs the
      // width the forced landscape gives it.
      final logical = tester.view.physicalSize / tester.view.devicePixelRatio;
      if (logical.shortestSide < 720) {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1280, 720);
        addTearDown(tester.view.reset);
      }
      await tester.pumpWidget(
        host(
          (_) => CookingModeView(
            recipe: _recipe(ingredients: ingredients),
            effects: effects ?? _FakeEffects(),
          ),
          results: results,
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    Future<void> next(WidgetTester tester) async {
      await tester.tap(find.byKey(const ValueKey('cooking-mode-next-step')));
      await tester.pumpAndSettle();
    }

    testWidgets('the rotate button on a phone flips to upright', (
      tester,
    ) async {
      final effects = _FakeEffects();
      await openCooking(tester, effects: effects);

      await tester.tap(find.bySemanticsLabel(sv.a11yCookingModeRotate));
      await tester.pumpAndSettle();

      expect(effects.calls, contains('portrait'));
    });

    testWidgets('a screen reader hears the amount as shown, "1 ½ dl"', (
      tester,
    ) async {
      await openCooking(tester, ingredients: ['1 1/2 dl panko']);

      expect(find.text('1 ½ dl'), findsOneWidget);
      expect(find.bySemanticsLabel('1 ½ dl panko'), findsOneWidget);
      expect(find.bySemanticsLabel('1 1/2 dl panko'), findsNothing);
    });

    testWidgets('back on step 2 leaves at once', (tester) async {
      final results = <Object?>[];
      await openCooking(tester, results: results);
      await next(tester);

      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      await navigator.maybePop();
      await tester.pumpAndSettle();

      expect(find.text('Avsluta matlagningen?'), findsNothing);
      expect(results, [null]);
    });

    testWidgets('back on step 3 leaves at once, with no question', (
      tester,
    ) async {
      final results = <Object?>[];
      await openCooking(tester, results: results);
      await next(tester);
      await next(tester);

      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      await navigator.maybePop();
      await tester.pumpAndSettle();

      expect(find.text('Avsluta matlagningen?'), findsNothing);
      expect(results, [null]);
    });

    testWidgets('X on step 3 leaves at once, with no question', (tester) async {
      final results = <Object?>[];
      await openCooking(tester, results: results);
      await next(tester);
      await next(tester);

      await tester.tap(find.bySemanticsLabel(sv.a11yCookingModeClose));
      await tester.pumpAndSettle();

      expect(find.text('Avsluta matlagningen?'), findsNothing);
      expect(results, [null]);
    });

    testWidgets('leaving on step 2 and reopening returns to step 2', (
      tester,
    ) async {
      await openCooking(tester, results: <Object?>[]);
      await next(tester);
      await tester.tap(find.bySemanticsLabel(sv.a11yCookingModeClose));
      await tester.pumpAndSettle();

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(
        find.text(sv.cookingModeStepOf(2, 3).toUpperCase()),
        findsOneWidget,
      );
    });

    testWidgets('a step left on before the app was closed is restored', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        CookingStepMemory.prefsKey: '{"r1":1}',
      });
      CookingStepMemory.reset();

      await openCooking(tester, results: <Object?>[]);
      await tester.pumpAndSettle();

      expect(
        find.text(sv.cookingModeStepOf(2, 3).toUpperCase()),
        findsOneWidget,
      );
    });

    testWidgets('a remembered step past the last one is ignored', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        CookingStepMemory.prefsKey: '{"r1":9}',
      });
      CookingStepMemory.reset();

      await openCooking(tester, results: <Object?>[]);
      await tester.pumpAndSettle();

      expect(
        find.text(sv.cookingModeStepOf(1, 3).toUpperCase()),
        findsOneWidget,
      );
    });

    testWidgets('Klart clears the memory, so the next cook starts at step 1', (
      tester,
    ) async {
      await openCooking(tester, results: <Object?>[]);
      await next(tester);
      await next(tester);
      await tester.tap(find.text(sv.cookingDone));
      await tester.pumpAndSettle();
      expect(CookingStepMemory.recall('r1'), 0);

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(
        find.text(sv.cookingModeStepOf(1, 3).toUpperCase()),
        findsOneWidget,
      );
    });

    testWidgets('another recipe is not affected by the remembered step', (
      tester,
    ) async {
      CookingStepMemory.remember('other', 2);
      await openCooking(tester, results: <Object?>[]);

      expect(
        find.text(sv.cookingModeStepOf(1, 3).toUpperCase()),
        findsOneWidget,
      );
    });

    testWidgets('the last step carries Klart, which returns finished', (
      tester,
    ) async {
      final results = <Object?>[];
      await openCooking(tester, results: results);
      await next(tester);
      await next(tester);

      expect(
        find.byKey(const ValueKey('cooking-mode-next-step')),
        findsNothing,
      );
      await tester.tap(find.text(sv.cookingDone));
      await tester.pumpAndSettle();

      expect(find.text('Avsluta matlagningen?'), findsNothing);
      expect(results, [const CookedAmount(portions: 4)]);
    });

    for (final size in const [Size(810, 1080), Size(800, 1280)]) {
      testWidgets(
        'a portrait tablet ${size.width.toInt()}x${size.height.toInt()} is '
        'not rotated and lays out without overflow',
        (tester) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = size;
          addTearDown(tester.view.reset);
          final effects = _FakeEffects();
          await openCooking(tester, effects: effects);

          expect(effects.calls, isNot(contains('lock')));
          expect(tester.takeException(), isNull);
          expect(
            find.text(sv.cookingModeStepOf(1, 3).toUpperCase()),
            findsOneWidget,
          );
        },
      );
    }

    testWidgets('a 420 px wide window stacks the panels: "Nästa steg" '
        'stays whole and clear of the mic (BUT-2261)', (tester) async {
      // A split screen or narrow browser: too narrow for the side-by-side
      // panels, and nothing rotates it.
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(420, 900);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        host(
          (_) => CookingModeView(recipe: _recipe(), effects: _FakeEffects()),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      // Stacked: the ingredients sit above the steps, not beside them.
      expect(
        tester.getRect(find.textContaining('blandfärs')).bottom,
        lessThanOrEqualTo(tester.getRect(find.text('Fräs löken.')).top),
      );
      final label = find.descendant(
        of: find.byKey(const ValueKey('cooking-mode-next-step')),
        matching: find.text(sv.cookingModeNextStep),
      );
      final paragraph = tester.renderObject<RenderParagraph>(label);
      expect(paragraph.didExceedMaxLines, isFalse);

      final button = tester.getRect(
        find.byKey(const ValueKey('cooking-mode-next-step')),
      );
      final mic = tester.getRect(find.byType(VoiceAssistButton));
      expect(button.overlaps(mic), isFalse);
    });

    testWidgets('a rotation keeps the step and the running timer', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1024, 1366);
      addTearDown(tester.view.reset);
      final effects = _FakeEffects();
      await openCooking(tester, effects: effects);
      expect(effects.calls, isNot(contains('lock')));
      await next(tester);
      timers.startTimer(
        id: 'step-1',
        duration: const Duration(minutes: 5),
        label: 'Blanda färsen.',
      );

      tester.view.physicalSize = const Size(1366, 1024);
      await tester.pumpAndSettle();

      expect(
        find.text(sv.cookingModeStepOf(2, 3).toUpperCase()),
        findsOneWidget,
      );
      expect(timers.isRunningFor('step-1'), isTrue);
      timers.resetTimer('step-1');
    });

    // Malin 2026-12-20: tap on the time starts, pauses and resumes the timer
    // with no sheet; holding the step opens the small sheet for the time.
    group('the time phrase in a step', () {
      const steps = ['Koka i 5 minuter.', 'Blanda färsen.'];

      Future<void> openTimed(
        WidgetTester tester, {
        Future<void> Function()? beforeOpen,
      }) async {
        // Earlier tests leave a remembered step for r1 in the mock prefs.
        SharedPreferences.setMockInitialValues({});
        CookingStepMemory.reset();
        final logical = tester.view.physicalSize / tester.view.devicePixelRatio;
        if (logical.shortestSide < 720) {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = const Size(1280, 720);
          addTearDown(tester.view.reset);
        }
        await tester.pumpWidget(
          host(
            (_) => CookingModeView(
              recipe: _recipe(steps: steps),
              effects: _FakeEffects(),
            ),
          ),
        );
        await beforeOpen?.call();
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
      }

      final phrase = find.text('5 minuter');
      final clock = find.descendant(
        of: find.byType(InlineTimerText),
        matching: find.byWidgetPredicate(
          (w) => w is Text && RegExp(r'\d+:\d\d').hasMatch(w.data ?? ''),
        ),
      );

      testWidgets('a tap starts the step timer at once, with no sheet', (
        tester,
      ) async {
        // Proves a single tap on the time runs 'step-0' for the parsed five
        // minutes and opens nothing, so a sheet-first flow would fail it.
        await openTimed(tester);
        expect(timers.isRunningFor('step-0'), isFalse);

        await tester.tap(phrase);
        await tester.pump();

        expect(timers.isRunningFor('step-0'), isTrue);
        expect(
          timers.currentTimers.singleWhere((e) => e.id == 'step-0').total,
          const Duration(minutes: 5),
        );
        expect(find.text(sv.pauseTimer), findsNothing);
        expect(find.text(sv.startTimer), findsNothing);
        expect(find.byType(BottomSheet), findsNothing);
        timers.resetTimer('step-0');
      });

      testWidgets('a second tap pauses it and a third resumes it', (
        tester,
      ) async {
        // Proves the same chip toggles run state: running -> paused -> running.
        await openTimed(tester);
        await tester.tap(phrase);
        await tester.pump();
        expect(timers.isRunningFor('step-0'), isTrue);

        await tester.pump(const Duration(seconds: 10));
        await tester.tap(clock);
        await tester.pump();
        expect(timers.isPausedFor('step-0'), isTrue);
        expect(timers.isRunningFor('step-0'), isFalse);

        await tester.tap(clock);
        await tester.pump();
        expect(timers.isRunningFor('step-0'), isTrue);
        expect(timers.isPausedFor('step-0'), isFalse);
        expect(find.byType(BottomSheet), findsNothing);
        timers.resetTimer('step-0');
      });

      testWidgets('a long press opens the sheet without starting; a changed '
          'time is the one that runs', (tester) async {
        // Proves holding the step opens an idle sheet, and that minus/plus
        // there change the duration the later Start actually runs.
        await openTimed(tester);

        await tester.longPressAt(
          tester.getTopLeft(find.byType(InlineTimerText)) + const Offset(4, 4),
        );
        await tester.pumpAndSettle();

        expect(find.text(sv.startTimer), findsOneWidget);
        expect(timers.currentTimers, isEmpty);

        await tester.tap(find.byKey(const ValueKey('timer-plus-minute')));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('timer-plus-minute')));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('timer-minus-minute')));
        await tester.pump();
        expect(timers.currentTimers, isEmpty);

        await tester.tap(find.byTooltip(sv.startTimer));
        await tester.pump();

        expect(timers.isRunningFor('step-0'), isTrue);
        expect(
          timers.currentTimers.singleWhere((e) => e.id == 'step-0').total,
          const Duration(minutes: 6),
        );
        timers.resetTimer('step-0');
      });

      testWidgets(
        'an expiring tap-started timer is announced once, sheet closed',
        (tester) async {
          // Proves the cook is told "Timern är klar." exactly once when a
          // timer started from the chip runs out, though no sheet is open.
          await openTimed(tester);
          await tester.tap(phrase);
          await tester.pump();
          expect(find.byType(BottomSheet), findsNothing);

          await tester.pump(const Duration(minutes: 5, seconds: 2));
          await tester.pump();

          expect(find.text(sv.timerChipDone), findsOneWidget);
          expect(find.text(sv.timerExpired), findsOneWidget);
          await tester.pump(const Duration(seconds: 3));
          expect(find.text(sv.timerExpired), findsOneWidget);

          // Another timer makes the stream emit again while step-0 is still
          // expired; a duplicate snackbar would queue behind the first.
          timers.startTimer(id: 'step-1', duration: const Duration(hours: 1));
          await tester.pump();
          await tester.pump(const Duration(seconds: 8));
          await tester.pump(const Duration(seconds: 1));
          await tester.pump(const Duration(seconds: 1));
          expect(find.text(sv.timerExpired), findsNothing);
          timers.resetTimer('step-1');
          timers.resetTimer('step-0');
        },
      );

      testWidgets(
        'a timer that expired while cooking mode was closed is not announced '
        'on reopen',
        (tester) async {
          // Proves the cook is not told "Timern är klar." again for a timer
          // that ran out before the view opened, when another emission comes.
          await openTimed(
            tester,
            beforeOpen: () async {
              timers.startTimer(
                id: 'step-0',
                duration: const Duration(seconds: 5),
              );
              await tester.pump(const Duration(seconds: 6));
              await tester.pump();
              expect(timers.currentTimers.single.isExpired, isTrue);
            },
          );

          timers.startTimer(id: 'step-1', duration: const Duration(hours: 1));
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));

          expect(find.text(sv.timerExpired), findsNothing);
          timers.resetTimer('step-1');
          timers.resetTimer('step-0');
        },
      );
    });
  });
}
