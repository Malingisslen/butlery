// A low landscape window (split screen, or large text) keeps the step text and
// drops the first-use swipe hint, through the real cooking mode view.

library;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/cooking/ingredient_substitution.dart';
import 'package:butlery/models/menu/guest_needs.dart';
import 'package:butlery/services/cooking/step_timer_service.dart';
import 'package:butlery/services/cooking/substitution_suggestion_service.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/persistence_service.dart';
import 'package:butlery/services/voice/tts_service.dart';
import 'package:butlery/services/voice/voice_capture_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/common/swipe_hint_banner.dart';
import 'package:butlery/services/cooking/cooking_step_memory.dart';
import 'package:butlery/views/cooking_mode/cooking_step_card.dart';
import 'package:butlery/views/cooking_mode_view.dart';
import 'package:butlery/widgets/cooking/voice_assist_button.dart';

import '../infrastructure/factories/recipe_factory.dart';
import '../infrastructure/helpers/android_14_text_scaler.dart';
import '../infrastructure/mocks/production_mocks.dart';
import 'golden_linux/linux_golden_helper.dart';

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

const longTitle = 'Krämig svamppasta med timjan och citron';

void main() {
  late StepTimerService timers;

  // The app's own fonts, so the line measurements are the phone's.
  setUpAll(loadGoldenFonts);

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
    Size size, {
    double textScale = 1,
    TextScaler? scaler,
    GuestNeeds? guestNeeds,
    String firstStep =
        'Forma biffarna och stek dem gyllene i smör på medelvärme.',
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    SwipeHintBanner.startNewRunForTest();
    final recipe = RecipeFactory.build(
      id: 'r1',
      title: longTitle,
      ingredients: ['500 g färs'],
      instructions: [
        firstStep,
        'Koka upp grädden',
        'Servera',
      ],
      portions: 4,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        locale: const Locale('sv'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: scaler ?? TextScaler.linear(textScale)),
          child: child!,
        ),
        home: CookingModeView(
          recipe: recipe,
          effects: _NoEffects(),
          guestNeeds: guestNeeds,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Text titleText(WidgetTester tester) =>
      tester.widget<Text>(find.text(longTitle));

  String hintText(WidgetTester tester) => AppLocalizations.of(
    tester.element(find.byType(CookingModeView)),
  ).cookingStepHintText;

  Future<int?> timesShown() async => (await SharedPreferences.getInstance())
      .getInt('${SwipeHintBanner.cookingStepSeenKey}_shown');

  // Whole lines of the step text inside the step area's viewport.
  int wholeStepLines(WidgetTester tester, String start) {
    final text = find.textContaining(start, findRichText: true).first;
    final paragraph = tester.renderObject<RenderParagraph>(text);
    final area = tester.getRect(
      find.ancestor(of: text, matching: find.byType(SingleChildScrollView)),
    );
    final origin = paragraph.localToGlobal(Offset.zero);
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(
        baseOffset: 0,
        extentOffset: paragraph.text.toPlainText().length,
      ),
    );
    final lines = <double, double>{};
    for (final box in boxes) {
      lines[box.top] = box.bottom;
    }
    return lines.entries
        .where(
          (line) =>
              origin.dy + line.key >= area.top &&
              origin.dy + line.value <= area.bottom,
        )
        .length;
  }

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
    expect(await timesShown(), 1);
  });

  testWidgets('landscape at 200 % text drops the hint without counting it', (
    tester,
  ) async {
    await pumpCooking(tester, const Size(800, 360), textScale: 2);

    expect(find.byType(SwipeHintBanner), findsNothing);
    expect(await timesShown(), isNull);
  });

  testWidgets('landscape at 200 % on Android 14 drops the hint too', (
    tester,
  ) async {
    await pumpCooking(
      tester,
      const Size(800, 360),
      scaler: const Android14TextScaler(),
    );

    expect(find.byType(SwipeHintBanner), findsNothing);
    expect(titleText(tester).maxLines, 1);
    expect(find.textContaining('Forma biffarna'), findsWidgets);
  });

  testWidgets('an upright phone at 200 % text still shows the hint', (
    tester,
  ) async {
    await pumpCooking(tester, const Size(360, 800), textScale: 2);

    expect(find.text(hintText(tester)), findsOneWidget);
    expect(await timesShown(), 1);
  });

  testWidgets('a low window at 200 % gives a whole step line under a running '
      'timer, and keeps the full name for a screen reader', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpCooking(tester, const Size(640, 360), textScale: 2);
    timers.startTimer(id: 'step-0', duration: const Duration(minutes: 15));
    await tester.pump(const Duration(milliseconds: 100));

    expect(wholeStepLines(tester, 'Forma biffarna'), greaterThanOrEqualTo(1));
    expect(titleText(tester).maxLines, 1);
    expect(find.bySemanticsLabel(longTitle), findsOneWidget);
    timers.resetTimer('step-0');
    handle.dispose();
  });

  testWidgets('an upright phone at 200 % keeps the two-line title', (
    tester,
  ) async {
    await pumpCooking(tester, const Size(360, 800), textScale: 2);

    expect(titleText(tester).maxLines, 2);
  });

  testWidgets('in landscape the microphone leaves the time in the step clear '
      'under a running timer', (tester) async {
    await pumpCooking(
      tester,
      const Size(909, 412),
      textScale: 1.15,
      firstStep:
          'Forma biffarna och stek dem gyllene i smör på medelvärme, vänd '
          'dem och stek i 15 minuter.',
    );
    timers.startTimer(id: 'step-0', duration: const Duration(minutes: 15));
    await tester.pumpAndSettle();

    final microphone = tester.getRect(find.byType(VoiceAssistButton));
    final card = tester.getRect(find.byType(CookingStepCard));
    final time = find.descendant(
      of: find.byType(CookingStepCard),
      matching: find.text('15:00'),
    );
    expect(find.byType(SwipeHintBanner), findsOneWidget);
    expect(card.right, lessThanOrEqualTo(microphone.left));
    expect(tester.getRect(time).overlaps(microphone), isFalse);
    timers.resetTimer('step-0');
    await tester.pump();
  });

  testWidgets('a low window at 200 % with a guest warning keeps a whole step '
      'line while no timer runs', (tester) async {
    await pumpCooking(
      tester,
      const Size(640, 360),
      textScale: 2,
      guestNeeds: const GuestNeeds({'nötter', 'laktos'}),
    );

    expect(wholeStepLines(tester, 'Forma biffarna'), greaterThanOrEqualTo(1));
  });
}
