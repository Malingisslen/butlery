// BUT-2488 del 5: cooking mode with a swap on one person's portion.

library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/cooking/ingredient_substitution.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/services/cooking/step_timer_service.dart';
import 'package:butlery/services/cooking/substitution_suggestion_service.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/persistence_service.dart';
import 'package:butlery/services/voice/tts_service.dart';
import 'package:butlery/services/voice/voice_capture_service.dart';
import 'package:butlery/theme/app_theme.dart';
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

  testWidgets('two rows per split ingredient follow the stepper, under a row '
      'that stays', (tester) async {
    tester.view.physicalSize = const Size(1200, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        locale: const Locale('sv'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: CookingModeView(
          recipe: RecipeFactory.build(
            id: 'r1',
            title: 'Kyckling med ris',
            ingredients: ['600 g kycklingfilé', '4 dl ris'],
            instructions: ['Stek kycklingfilé.'],
            portions: 4,
          ),
          weekVariants: [
            EntryVariant(
              ingredientIndex: 0,
              lineHash: LineChoices.hashOf('600 g kycklingfilé'),
              chosen: '600 g halloumi',
              kind: EntryVariantKind.portionSwap,
              reasonKey: 'vegetarisk',
            ).sharedBy((
              group: 0,
              self: false,
              names: const ['Elsa'],
              unnamed: 0,
              nth: 1,
              portions: 1,
              total: 4,
            )),
          ],
          effects: _NoEffects(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final reminder = find.text(
      'Laga Elsas portion separat. Använd rena redskap.',
    );
    expect(reminder, findsOneWidget);
    Finder row(String label) => find.bySemanticsLabel(label);
    expect(row('450 g kycklingfilé, till tre'), findsOneWidget);
    expect(row('150 g halloumi, till Elsa'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Öka portioner'));
    await tester.pumpAndSettle();

    expect(row('600 g kycklingfilé, till fyra'), findsOneWidget);
    expect(row('150 g halloumi, till Elsa'), findsOneWidget);
    expect(reminder, findsOneWidget);
  });
}
