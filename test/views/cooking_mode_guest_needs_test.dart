// V-257: cooking mode warns for the needs of the party a dish is cooked for.

library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/cooking/ingredient_substitution.dart';
import 'package:butlery/models/menu/guest_needs.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/cooking/step_timer_service.dart';
import 'package:butlery/services/cooking/substitution_suggestion_service.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/persistence_service.dart';
import 'package:butlery/services/voice/tts_service.dart';
import 'package:butlery/services/voice/voice_capture_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/cooking_mode_viewmodel.dart';
import 'package:butlery/views/cooking_mode_view.dart';
import 'package:butlery/widgets/menu/party/guest_needs_notice.dart';

import '../infrastructure/mocks/production_mocks.dart';
import '../test_support/party_fixtures.dart';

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

  Future<void> pump(
    WidgetTester tester,
    Recipe recipe,
    GuestNeeds? needs, {
    Size size = const Size(1200, 900),
    double textScale = 1,
    Brightness brightness = Brightness.light,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: brightness == Brightness.light
            ? AppTheme.lightTheme
            : AppTheme.darkTheme,
        locale: const Locale('sv'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: CookingModeView(
          key: UniqueKey(),
          recipe: recipe,
          guestNeeds: needs,
          effects: _NoEffects(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  const nutsText = 'Passar inte bjudningen. Innehåller nötter';

  testWidgets('a dish with nuts at a nut-free party, on every step', (
    tester,
  ) async {
    await pump(tester, nutDish, const GuestNeeds(nutFree));
    expect(find.text(nutsText), findsOneWidget);
  });

  testWidgets('a recipe without steps says it too', (tester) async {
    await pump(
      tester,
      nutDish.copyWith(instructions: const []),
      const GuestNeeds(nutFree),
    );
    expect(find.byType(CookingNoStepsState), findsOneWidget);
    expect(find.text(nutsText), findsOneWidget);
  });

  testWidgets('not known is said as not checked', (tester) async {
    await pump(tester, unknownDish, const GuestNeeds(nutFree));
    expect(find.text('Ej kontrollerat för bjudningen: nötter'), findsOneWidget);

    await pump(tester, safeDish, const GuestNeeds.unread());
    expect(find.textContaining('Veckan gick inte att läsa.'), findsOneWidget);
  });

  testWidgets('nothing for a dish that is right, or outside a party', (
    tester,
  ) async {
    await pump(tester, safeDish, const GuestNeeds(nutFree));
    expect(find.byKey(GuestNeedsNotice.brokenKey), findsNothing);
    expect(find.byKey(GuestNeedsNotice.uncheckedKey), findsNothing);

    await pump(tester, nutDish, null);
    expect(find.byKey(GuestNeedsNotice.brokenKey), findsNothing);
  });

  test('a recipe changed while cooking is judged as it is now', () {
    final vm = CookingModeViewModel(
      recipe: safeDish,
      guestNeeds: const GuestNeeds(nutFree),
    );
    addTearDown(vm.dispose);
    expect(vm.guestVerdict, isNull);

    vm.replaceRecipe(nutDish);
    expect(vm.guestVerdict!.broken, nutFree);
  });

  for (final brightness in Brightness.values) {
    for (final (name, size) in [
      ('a phone lying down', const Size(740, 360)),
      ('a phone standing', const Size(360, 740)),
    ]) {
      testWidgets('both lines fit on $name at double text size, '
          '${brightness.name}', (tester) async {
        await pump(
          tester,
          nutDish,
          const GuestNeeds({'nötter', 'sesam', 'selleri', 'vegansk'}),
          size: size,
          textScale: 2,
          brightness: brightness,
        );
        expect(tester.takeException(), isNull);
        expect(find.byKey(GuestNeedsNotice.brokenKey), findsOneWidget);
        expect(find.byKey(GuestNeedsNotice.uncheckedKey), findsOneWidget);
      });
    }
  }
}
