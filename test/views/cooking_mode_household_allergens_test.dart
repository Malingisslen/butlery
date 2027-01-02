/// BUT-2785: calm household allergen band at the top of cooking mode,
/// step reminders for EntryVariant.choice, and active household + guest
/// allergens forwarded on long-press substitutions.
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
import 'package:butlery/models/diner_profile.dart';
import 'package:butlery/models/household.dart';
import 'package:butlery/models/household_allergen_share.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/guest_needs.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/repositories/interfaces/diner_profile_repository.dart';
import 'package:butlery/repositories/interfaces/household_allergen_share_repository.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/services/cooking/active_allergens.dart';
import 'package:butlery/services/cooking/step_timer_service.dart';
import 'package:butlery/services/cooking/substitution_suggestion_service.dart';
import 'package:butlery/services/family/household_links.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/persistence_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/services/voice/tts_service.dart';
import 'package:butlery/services/voice/voice_capture_service.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/menu/household_choice_sources.dart';
import 'package:butlery/views/cooking_mode/cooking_guest_needs.dart';
import 'package:butlery/views/cooking_mode/cooking_step_card.dart';
import 'package:butlery/views/cooking_mode_view.dart';
import 'package:butlery/widgets/common/swipe_hint_banner.dart';
import 'package:butlery/widgets/cooking/inline_timer_text.dart';
import 'package:butlery/widgets/cooking/voice_assist_button.dart';
import 'package:butlery/widgets/menu/party/guest_needs_notice.dart';

import '../infrastructure/factories/recipe_factory.dart';
import '../infrastructure/mocks/production_mocks.dart';
import '../test_support/party_fixtures.dart';

class _MockPersistenceService extends Mock implements PersistenceService {}

class _MockHouseholdRepo extends Mock implements HouseholdRepository {}

class _MockDinerRepo extends Mock implements DinerProfileRepository {}

class _MockShareRepo extends Mock implements HouseholdAllergenShareRepository {}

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

class _RecordingSubstitutions extends Fake
    implements SubstitutionSuggestionService {
  UserAllergenPreferences? lastExtraAvoided;
  Set<String>? lastGuestNeeds;
  String? lastIngredient;

  @override
  Future<List<IngredientSubstitution>> suggestFor(
    String ingredientName,
  ) async {
    lastIngredient = ingredientName;
    lastExtraAvoided = null;
    lastGuestNeeds = const {};
    return const [IngredientSubstitution(name: 'havregrädde', ratio: 1)];
  }

  @override
  Future<List<IngredientSubstitution>> suggestForAvoided(
    String ingredientName, {
    UserAllergenPreferences? extraAvoided,
    Set<String> guestNeeds = const {},
  }) async {
    lastIngredient = ingredientName;
    lastExtraAvoided = extraAvoided;
    lastGuestNeeds = guestNeeds;
    return const [IngredientSubstitution(name: 'kokosgrädde', ratio: 1)];
  }
}

const _choiceRow = '50 g smör eller margarin';

Recipe _choiceDish() {
  final recipe = RecipeFactory.build(
    id: 'r-butter-choice',
    title: 'Kladdkaka',
    ingredients: const [_choiceRow, '2 dl mjöl'],
    instructions: const ['Smält smöret i en panna.', 'Rör ner mjölet.'],
    portions: 4,
  );
  recipe.core.tagResult = TagResult(
    tags: const {},
    allergenStatus: const {'mjölk': TriState.contains, 'nötter': TriState.free},
    dietaryStatus: const {},
    coverage: 1,
    generatedAt: DateTime(2026, 12, 1),
    generatorVersion: kTagGeneratorVersion,
    lineChoices: LineChoices(
      lines: [
        ChoosableLine(
          index: 0,
          hash: LineChoices.hashOf(_choiceRow),
          alternatives: const [
            LineAlternative(
              name: 'smör',
              known: true,
              allergens: {'mjölk'},
              diets: {},
            ),
            LineAlternative(
              name: 'margarin',
              known: true,
              allergens: {},
              diets: {},
            ),
          ],
        ),
      ],
      freeAllergens: const {'mjölk'},
      freeDiets: const {},
    ),
  );
  return recipe;
}

EntryVariant _margarinChoice() => EntryVariant(
  ingredientIndex: 0,
  lineHash: LineChoices.hashOf(_choiceRow),
  chosen: 'margarin',
  kind: EntryVariantKind.choice,
  reasonKey: 'mjölk',
  auto: true,
);

void main() {
  late StepTimerService timers;
  late _RecordingSubstitutions substitutions;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    SwipeHintBanner.startNewRunForTest();
    final getIt = GetIt.instance;
    for (final unregister in [
      () => getIt.isRegistered<PersistenceService>()
          ? getIt.unregister<PersistenceService>()
          : null,
      () => getIt.isRegistered<OfflineService>()
          ? getIt.unregister<OfflineService>()
          : null,
      () => getIt.isRegistered<TtsService>()
          ? getIt.unregister<TtsService>()
          : null,
      () => getIt.isRegistered<VoiceCaptureService>()
          ? getIt.unregister<VoiceCaptureService>()
          : null,
      () => getIt.isRegistered<StepTimerService>()
          ? getIt.unregister<StepTimerService>()
          : null,
      () => getIt.isRegistered<SubstitutionSuggestionService>()
          ? getIt.unregister<SubstitutionSuggestionService>()
          : null,
      () => getIt.isRegistered<HouseholdChoiceSources>()
          ? getIt.unregister<HouseholdChoiceSources>()
          : null,
    ]) {
      unregister();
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
    substitutions = _RecordingSubstitutions();
    getIt.registerSingleton<SubstitutionSuggestionService>(substitutions);
  });

  tearDown(() {
    timers.dispose();
  });

  Future<void> pump(
    WidgetTester tester,
    Recipe recipe, {
    List<EntryVariant> weekVariants = const [],
    GuestNeeds? guestNeeds,
    UserAllergenPreferences? householdAllergens,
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
          weekVariants: weekVariants,
          guestNeeds: guestNeeds,
          householdAllergens: householdAllergens,
          effects: _NoEffects(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('HouseholdCookingVerdict', () {
    test(
      'reports contains and unchecked, and stays silent when solved by choice',
      () {
        final dish = _choiceDish();

        // Opened directly without a week choice: contains mjölk.
        final direct = HouseholdCookingVerdict.of(
          dish,
          allergens: const {'mjölk', 'nötter'},
        );
        expect(direct, isNotNull);
        expect(direct!.contains, const {'mjölk'});
        expect(direct.unchecked, isEmpty);

        // Opened from a week slot that chose margarin: mjölk is solved.
        final withChoice = HouseholdCookingVerdict.of(
          dish,
          allergens: const {'mjölk', 'nötter'},
          variants: [_margarinChoice()],
        );
        expect(withChoice, isNull);

        // Unchecked allergen on a dish with no tag result.
        final untagged = HouseholdCookingVerdict.of(
          unknownDish,
          allergens: const {'nötter'},
        );
        expect(untagged, isNotNull);
        expect(untagged!.contains, isEmpty);
        expect(untagged.unchecked, const {'nötter'});
      },
    );
  });

  group('CookingModeView household allergen notice', () {
    testWidgets('shows calm notice without person names on direct open', (
      tester,
    ) async {
      await pump(
        tester,
        _choiceDish(),
        householdAllergens: UserAllergenPreferences.none.copyWith(
          trackedAllergens: const {'mjölk'},
        ),
      );

      expect(
        find.byKey(CookingHouseholdAllergenNotice.containsKey),
        findsOneWidget,
      );
      expect(
        find.text('Hushållets allergier: innehåller mjölk'),
        findsOneWidget,
      );
      // Step hint is held back when the notice is visible.
      expect(find.byType(SwipeHintBanner), findsNothing);
    });

    testWidgets(
      'stays silent when week choice solves the allergen and shows step note',
      (tester) async {
        await pump(
          tester,
          _choiceDish(),
          weekVariants: [_margarinChoice()],
          householdAllergens: UserAllergenPreferences.none.copyWith(
            trackedAllergens: const {'mjölk'},
          ),
        );

        expect(
          find.byKey(CookingHouseholdAllergenNotice.containsKey),
          findsNothing,
        );
        expect(
          find.byKey(CookingHouseholdAllergenNotice.uncheckedKey),
          findsNothing,
        );
        // Step 1 mentions smör → shows margarin reminder under the step.
        expect(
          find.textContaining('Margarin i stället för smör'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'shows unchecked household allergens and also on no-steps view',
      (
        tester,
      ) async {
        await pump(
          tester,
          unknownDish.copyWith(instructions: const []),
          householdAllergens: UserAllergenPreferences.none.copyWith(
            trackedAllergens: const {'nötter'},
          ),
        );

        expect(find.byType(CookingNoStepsState), findsOneWidget);
        expect(
          find.text('Ej kontrollerat för hushållet: nötter'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'reads household child profile and shared allergies from '
      'HouseholdChoiceSources once without extra reads and without naming '
      'anyone',
      (tester) async {
        final householdRepo = _MockHouseholdRepo();
        final dinerRepo = _MockDinerRepo();
        final shareRepo = _MockShareRepo();
        final household = Household(
          id: 'h1',
          name: 'Familjen',
          createdBy: 'u1',
          members: [
            HouseholdMember(
              userId: 'u1',
              permission: SharedListPermission.admin,
              addedAt: DateTime(2026, 1, 1),
            ),
            HouseholdMember(
              userId: 'u2',
              permission: SharedListPermission.edit,
              addedAt: DateTime(2026, 1, 1),
            ),
          ],
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
        );
        final elsa = DinerProfile(
          id: 'child-1',
          householdId: 'h1',
          name: 'Elsa',
          ageBand: DinerAgeBand.child,
          allergenPreferences: UserAllergenPreferences.none.copyWith(
            trackedAllergens: const {'mjölk'},
          ),
          createdBy: 'u1',
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
        );
        final share = HouseholdAllergenShare(
          householdId: 'h1',
          userId: 'u2',
          trackedAllergens: const {'nötter'},
          trackedDietary: const {},
          includeUnknownInMenu: false,
          consentGranted: true,
          consentVersion: HouseholdAllergenShare.currentConsentVersion,
          consentGrantedAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
        );
        when(
          () => householdRepo.getActiveForUser('u1'),
        ).thenAnswer((_) async => household);
        when(
          () => dinerRepo.getByHousehold('h1'),
        ).thenAnswer((_) async => [elsa]);
        when(
          () => shareRepo.getByHousehold('h1'),
        ).thenAnswer((_) async => [share]);

        final sources = HouseholdChoiceSources(
          links: () => HouseholdLinks(
            featureFlags: () => null,
            roster: () => null,
            householdService: () => null,
            currentUserId: () => 'u1',
            households: () => householdRepo,
            dinerProfiles: () => dinerRepo,
            allergenShares: () => shareRepo,
          ),
        );
        GetIt.instance.registerSingleton<HouseholdChoiceSources>(sources);

        await pump(tester, _choiceDish());

        expect(
          find.text('Hushållets allergier: innehåller mjölk'),
          findsOneWidget,
        );
        // Never leaks child or member names in the cooking banner.
        expect(find.textContaining('Elsa'), findsNothing);

        // Opening a second cooking session reuses the cached snapshot: still
        // only one read each.
        await pump(tester, _choiceDish());
        verify(() => householdRepo.getActiveForUser('u1')).called(1);
        verify(() => dinerRepo.getByHousehold('h1')).called(1);
        verify(() => shareRepo.getByHousehold('h1')).called(1);
      },
    );

    testWidgets(
      'long-press substitution forwards household allergens and party guest '
      'needs',
      (tester) async {
        final household = UserAllergenPreferences.none.copyWith(
          trackedAllergens: const {'mjölk'},
        );
        await pump(
          tester,
          _choiceDish(),
          guestNeeds: const GuestNeeds(nutFree),
          householdAllergens: household,
        );

        await tester.longPress(find.text('mjöl'));
        await tester.pumpAndSettle();

        expect(substitutions.lastExtraAvoided, household);
        expect(substitutions.lastGuestNeeds, nutFree);
      },
    );

    /// Verifies the first line of the step stays visible inside its scroll view
    /// even when guest AND household notices appear together at 200 % text.
    void expectFirstStepLineVisible(WidgetTester tester) {
      final step = find.descendant(
        of: find.byType(CookingStepCard),
        matching: find.textContaining(
          nutDish.instructions.first,
          findRichText: true,
        ),
      );
      final paragraph = tester.renderObject<RenderParagraph>(
        find
            .descendant(
              of: step,
              matching: find.byType(RichText),
              matchRoot: true,
            )
            .first,
      );
      final line = paragraph
          .getBoxesForSelection(
            const TextSelection(baseOffset: 0, extentOffset: 1),
          )
          .first
          .toRect()
          .shift(paragraph.localToGlobal(Offset.zero));
      final viewport = tester.getRect(
        find
            .ancestor(
              of: find.byType(CookingStepCard),
              matching: find.byType(SingleChildScrollView),
            )
            .first,
      );
      expect(line.top, greaterThanOrEqualTo(viewport.top));
      expect(line.bottom, lessThanOrEqualTo(viewport.bottom));
    }

    for (final brightness in Brightness.values) {
      for (final (name, size) in [
        ('a phone lying down', const Size(740, 360)),
        ('a phone standing', const Size(360, 740)),
      ]) {
        testWidgets(
          'guest and household notices share height budget without overflow '
          'on $name at 200 %, ${brightness.name}',
          (tester) async {
            await pump(
              tester,
              nutDish,
              guestNeeds: const GuestNeeds({'nötter', 'sesam'}),
              householdAllergens: UserAllergenPreferences.none.copyWith(
                trackedAllergens: const {'nötter', 'mjölk'},
              ),
              size: size,
              textScale: 2,
              brightness: brightness,
            );

            expect(tester.takeException(), isNull);
            expect(find.byKey(GuestNeedsNotice.brokenKey), findsOneWidget);
            expect(
              find.byKey(CookingHouseholdAllergenNotice.containsKey),
              findsOneWidget,
            );
            expect(
              find.byKey(CookingHouseholdAllergenNotice.uncheckedKey),
              findsOneWidget,
            );
            expectFirstStepLineVisible(tester);
          },
        );
      }
    }

    for (final (name, notices) in [
      ('with both notices', true),
      ('bare', false),
    ]) {
      testWidgets('lying on a phone, the step text and the microphone, $name', (
        tester,
      ) async {
        final dish = nutDish.copyWith(
          instructions: const [
            'Rosta valnötterna i en torr panna tills de doftar.',
            'Häll i grädden.',
          ],
        );
        await pump(
          tester,
          dish,
          guestNeeds: notices ? const GuestNeeds({'nötter', 'sesam'}) : null,
          householdAllergens: notices
              ? UserAllergenPreferences.none.copyWith(
                  trackedAllergens: const {'nötter', 'mjölk'},
                )
              : null,
          size: const Size(800, 360),
        );

        final step = find.descendant(
          of: find.byType(CookingStepCard),
          matching: find.byType(InlineTimerText),
        );
        final text = tester.getRect(step);
        final mic = tester.getRect(find.byType(VoiceAssistButton));
        expect(text.right, lessThanOrEqualTo(mic.left));
      });
    }

    testWidgets('a tall landscape window keeps the card at the panel width', (
      tester,
    ) async {
      await pump(tester, nutDish, size: const Size(1280, 800));

      final card = tester.getRect(find.byType(CookingStepCard));
      final area = tester.getRect(
        find
            .ancestor(
              of: find.byType(CookingStepCard),
              matching: find.byType(SingleChildScrollView),
            )
            .first,
      );
      expect(card.right, area.right - AppDimensions.space16);
    });
  });
}
