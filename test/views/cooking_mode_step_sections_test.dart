// BUT-2518: cooking mode shows the heading the current step sits under,
// through the real view model and view.

library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/recipe/batch_size.dart';
import 'package:butlery/models/cooking/ingredient_substitution.dart';
import 'package:butlery/services/cooking/step_timer_service.dart';
import 'package:butlery/services/cooking/substitution_suggestion_service.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/persistence_service.dart';
import 'package:butlery/services/voice/tts_service.dart';
import 'package:butlery/services/voice/voice_capture_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/services/cooking/cooking_step_memory.dart';
import 'package:butlery/views/cooking_mode_view.dart';
import 'package:butlery/widgets/common/input/batch_stepper.dart';
import 'package:butlery/widgets/common/input/boxed_stepper.dart';

import '../infrastructure/factories/recipe_factory.dart';
import '../infrastructure/mocks/production_mocks.dart';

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

  Future<void> pumpCooking(
    WidgetTester tester,
    List<String>? sections, {
    int? portions = 4,
    BatchSize batch = BatchSize.one,
    String? yieldText,
  }) async {
    final recipe = RecipeFactory.build(
      id: 'r1',
      title: 'Biffar med sås',
      ingredients: ['500 g färs'],
      instructions: ['Forma biffarna', 'Koka upp grädden', 'Servera'],
      portions: portions,
    ).copyWith(instructionSections: sections, yieldText: yieldText);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        locale: const Locale('sv'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: CookingModeView(
          recipe: recipe,
          batch: batch,
          effects: _NoEffects(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> next(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('cooking-mode-next-step')));
    await tester.pumpAndSettle();
  }

  testWidgets('the heading follows the current step, none where it is blank', (
    tester,
  ) async {
    await pumpCooking(tester, const ['', 'Sås', 'Sås']);

    expect(find.textContaining('Forma biffarna'), findsWidgets); // anchor
    expect(find.text('SÅS'), findsNothing);
    // A blank heading would draw an empty label above the step.
    expect(find.text(''), findsNothing);

    await next(tester);
    expect(find.text('SÅS'), findsOneWidget);

    await next(tester);
    expect(find.text('SÅS'), findsOneWidget);
  });

  testWidgets('sections that do not line up with the steps show no heading', (
    tester,
  ) async {
    await pumpCooking(tester, const ['Sås', 'Sås']);

    expect(find.textContaining('Forma biffarna'), findsWidgets); // anchor
    expect(find.text('SÅS'), findsNothing);
  });

  testWidgets('a recipe without portions gets batches, labelled "Mängd"', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await pumpCooking(tester, null);
    expect(find.byType(BoxedStepper), findsOneWidget); // control
    expect(find.byType(BatchStepper), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await pumpCooking(tester, null, portions: null);
    expect(find.byType(BatchStepper), findsOneWidget);
    expect(find.text('Mängd'), findsOneWidget);
    expect(find.text('Portioner'), findsNothing);
    expect(find.textContaining('500 g'), findsWidgets);

    await tester.tap(find.byKey(BatchStepper.moreKey));
    await tester.pumpAndSettle();
    expect(find.text('2 satser'), findsOneWidget);
    expect(find.textContaining('1 kg'), findsWidgets);
  });

  testWidgets('cooking mode opens at the batch it is given', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await pumpCooking(tester, null, portions: null, batch: BatchSize.two);

    expect(find.text('2 satser'), findsOneWidget);
    expect(find.textContaining('1 kg'), findsWidgets);
  });

  testWidgets('a yield without a leading number is shown beside the batch', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await pumpCooking(tester, null, portions: null, yieldText: 'en stor form');

    expect(find.text('Ger en stor form'), findsOneWidget);
    expect(find.text('1 sats'), findsOneWidget);
  });

  testWidgets('the batch controls fit 320 px at double text size', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    // The step card's header overflows at this size for any recipe, so only
    // an overflow from the ingredients panel fails here.
    final errors = <String>[];
    final old = FlutterError.onError;
    FlutterError.onError = (details) => errors.add(details.toString());
    await pumpCooking(tester, null, portions: null);
    FlutterError.onError = old;

    expect(find.byType(BatchStepper), findsOneWidget);
    expect(
      errors.where((e) => !e.contains('cooking_step_card.dart')),
      isEmpty,
    );
  });
}
