// A low landscape window (split screen) keeps the step text and drops the
// first-use swipe hint, through the real cooking mode view.

library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/common/swipe_hint_banner.dart';
import 'package:butlery/views/cooking_mode/cooking_step_memory.dart';
import 'package:butlery/views/cooking_mode_view.dart';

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

  Future<void> pumpCooking(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    SwipeHintBanner.startNewRunForTest();
    final recipe = RecipeFactory.build(
      id: 'r1',
      title: 'Biffar med sås',
      ingredients: ['500 g färs'],
      instructions: ['Forma biffarna', 'Koka upp grädden', 'Servera'],
      portions: 4,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        locale: const Locale('sv'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: CookingModeView(recipe: recipe, effects: _NoEffects()),
      ),
    );
    await tester.pumpAndSettle();
  }

  String hintText(WidgetTester tester) => AppLocalizations.of(
    tester.element(find.byType(CookingModeView)),
  ).cookingStepHintText;

  testWidgets('a 250 px high window drops the hint and keeps the step text', (
    tester,
  ) async {
    await pumpCooking(tester, const Size(800, 250));

    expect(find.byType(SwipeHintBanner), findsNothing);
    expect(find.text(hintText(tester)), findsNothing);
    final step = find.textContaining('Forma biffarna');
    expect(step, findsWidgets);
    final rect = tester.getRect(step.first);
    expect(rect.height, greaterThan(0));
    expect(rect.top, greaterThanOrEqualTo(0));
    expect(rect.bottom, lessThanOrEqualTo(250));
  });

  testWidgets('a 360 px high window still shows the first-use hint', (
    tester,
  ) async {
    await pumpCooking(tester, const Size(800, 360));

    expect(find.byType(SwipeHintBanner), findsOneWidget);
    expect(find.text(hintText(tester)), findsOneWidget);
    expect(find.textContaining('Forma biffarna'), findsWidgets);
  });
}
