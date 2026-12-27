// V-257: a recipe opened from a party warns for the guests' needs on the
// recipe page, and hands them on to cooking mode.

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/core/router/recipe_detail_route_args.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/cook_snap.dart';
import 'package:butlery/models/cooking/cooking_session.dart';
import 'package:butlery/models/menu/guest_needs.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_comment.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/cook_snap_service.dart';
import 'package:butlery/services/cooking/cooking_step_memory.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/recipe/recipe_cooking_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/models/recipe/recipe_origin.dart';
import 'package:butlery/models/shared_recipe.dart';
import 'package:butlery/views/recipe_detail/linked_recipe_parts.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/social_recipe_viewmodel.dart';
import 'package:butlery/views/recipe_detail/handlers/cooked_finish_flow.dart';
import 'package:butlery/views/recipe_detail_view.dart';
import 'package:butlery/widgets/cooking/cooking_session_card.dart';
import 'package:butlery/widgets/menu/calendar/week_dish_link.dart';
import 'package:butlery/widgets/menu/calendar/week_recipe_route.dart';
import 'package:butlery/widgets/menu/party/guest_needs_notice.dart';
import 'package:butlery/widgets/recipe/recipe_allergen_row.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/fakes/fake_week_view_model.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../infrastructure/mocks/widget_mocks.dart';
import '../../../test_support/party_fixtures.dart';
import '../../../test_support/week_wish_fixtures.dart';
import '../../../views/helpers/view_test_helpers.dart';

class _MockFlags extends Mock implements FeatureFlagService {}

class _MockWeeks extends Mock implements WeeklyMenuPlanService {}

class _FakeCookSnapService extends Fake implements CookSnapService {
  @override
  Stream<List<CookSnap>> watchCookSnaps(String recipeId, {int limit = 20}) =>
      Stream.value(const <CookSnap>[]);
}

final _broken = find.byKey(GuestNeedsNotice.brokenKey);
final _unchecked = find.byWidgetPredicate(
  (w) =>
      w.key == GuestNeedsNotice.uncheckedKey ||
      w.key == GuestNeedsNotice.unreadKey,
);
final _unread = find.text(
  'Veckan gick inte att läsa. Är rätten till en bjudning är den inte '
  'kontrollerad för gästerna.',
);

void main() {
  late _MockFlags flags;
  RouteSettings? pushed;
  var pushes = 0;

  setUpAll(() => production.ServiceLocator.initialize(DIContainer()));

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await ViewTestHelpers.setupViewTestEnvironment();
    pushed = null;
    pushes = 0;
    flags = _MockFlags();
    when(() => flags.isEnabled(any())).thenReturn(false);
    when(
      () => flags.isEnabled(FeatureFlags.enablePartyDinner),
    ).thenReturn(true);
    TestServiceLocator.registerMock<FeatureFlagService>(flags);
    TestServiceLocator.registerMock<RecipeCookingService>(
      MockFactory.createRecipeCookingService(),
    );
    final user = MockUserService();
    // The guests' needs are the party's, so neither what the reader tracks
    // nor their choice to hide allergens on recipe pages may silence them.
    when(() => user.allergenPreferences).thenReturn(
      const UserAllergenPreferences(
        trackedAllergens: {'nötter'},
        trackedDietary: {},
        showOnDetail: false,
      ),
    );
    when(() => user.addListener(any())).thenReturn(null);
    when(() => user.removeListener(any())).thenReturn(null);
    TestServiceLocator.registerMock<UserService>(user);
    final social = MockSocialRecipeViewModel();
    when(() => social.initialize()).thenAnswer((_) async {});
    when(() => social.refreshComments(any())).thenAnswer((_) async {});
    when(() => social.topLevelComments).thenReturn(const <RecipeComment>[]);
    TestServiceLocator.registerMock<SocialRecipeViewModel>(social);
    final offline = MockOfflineService();
    when(() => offline.isOnline).thenReturn(false);
    when(() => offline.addListener(any())).thenReturn(null);
    when(() => offline.removeListener(any())).thenReturn(null);
    TestServiceLocator.registerMock<OfflineService>(offline);
    TestServiceLocator.registerMock<CookSnapService>(_FakeCookSnapService());
  });

  tearDown(() async {
    await TestServiceLocator.reset();
    await ViewTestHelpers.teardownViewTestEnvironment();
  });

  Future<void> pumpHome(
    WidgetTester tester,
    Widget home, {
    Size size = const Size(420, 2400),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        locale: const Locale('sv', 'SE'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: home,
        onGenerateRoute: (settings) {
          pushed = settings;
          pushes++;
          return MaterialPageRoute<Object?>(
            settings: settings,
            builder: (_) => const Text('nästa'),
          );
        },
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  /// The page the router builds for [entry] of [week]'s plan.
  Future<void> open(
    WidgetTester tester,
    Recipe recipe,
    FakeWeekViewModel week,
    WeeklyMenuPlanEntry entry, {
    Size size = const Size(420, 2400),
  }) async {
    addTearDown(week.dispose);
    final service = MockUnifiedRecipeService();
    service.setRecipeState(recipes: [recipe], isInitialized: true);
    TestServiceLocator.registerMock<UnifiedRecipeService>(service);
    await pumpHome(
      tester,
      RecipeDetailView.fromRouteArgs(
        decodeRecipeDetailRouteArgs(
          WeekRecipeRoute.args(
            recipe,
            entry: entry,
            week: WeekDishLink(week: week, entryId: entry.id),
          ),
        ),
      ),
      size: size,
    );
  }

  Future<FakeWeekViewModel> openFrom(
    WidgetTester tester,
    Recipe recipe,
    WeeklyMenuPlan plan,
    String entryId, {
    Size size = const Size(420, 2400),
  }) async {
    final week = FakeWeekViewModel.of(plan);
    await open(
      tester,
      recipe,
      week,
      plan.entries.firstWhere((e) => e.id == entryId),
      size: size,
    );
    return week;
  }

  for (final (id, plan) in [
    ('e-main', saturdayParty(needs: nutFree, main: 'nut')),
    ('e-dessert', saturdayParty(needs: nutFree, dessert: 'nut')),
  ]) {
    testWidgets('$id with nuts at a nut-free party says so', (tester) async {
      await openFrom(tester, nutDish, plan, id);

      expect(
        find.text('Passar inte bjudningen. Innehåller nötter'),
        findsOneWidget,
      );
      expect(_unchecked, findsNothing);
      expect(find.byType(RecipeAllergenRow), findsOneWidget);
    });
  }

  testWidgets('a diet the dish breaks is told in foods', (tester) async {
    await openFrom(
      tester,
      wishRecipe('meat', vegetarian: TriState.contains),
      saturdayParty(needs: {'vegetarisk'}, main: 'meat'),
      'e-main',
    );

    expect(
      find.text('Passar inte bjudningen. Innehåller kött eller fisk'),
      findsOneWidget,
    );
  });

  for (final (name, recipe) in [
    ('whose nuts nobody has read', unknownDish),
    ('the app has not read at all', wishRecipe('raw', tagged: false)),
  ]) {
    testWidgets('a dish $name is not checked, never "nötfri"', (tester) async {
      await openFrom(
        tester,
        recipe,
        saturdayParty(needs: nutFree, main: recipe.id),
        'e-main',
      );

      expect(
        find.text('Ej kontrollerat för bjudningen: nötter'),
        findsOneWidget,
      );
      expect(find.textContaining('nötfri'), findsNothing);
      expect(_broken, findsNothing);
    });
  }

  testWidgets('a dish known to be right for the guests says nothing', (
    tester,
  ) async {
    await openFrom(
      tester,
      safeDish,
      saturdayParty(needs: nutFree, main: 'safe'),
      'e-main',
    );

    expect(_broken, findsNothing);
    expect(_unchecked, findsNothing);
  });

  testWidgets('a week that could not be read leaves the dish not checked', (
    tester,
  ) async {
    final week = FakeWeekViewModel.of(saturdayParty(needs: nutFree))
      ..changePlan(null);
    await open(tester, safeDish, week, partyDish('e-main', DayOfWeek.sat));

    expect(
      find.text(
        'Veckan gick inte att läsa. Är rätten till en bjudning är den inte '
        'kontrollerad för gästerna.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a week that stops answering under the page keeps the warning', (
    tester,
  ) async {
    final week = await openFrom(
      tester,
      nutDish,
      saturdayParty(needs: nutFree, main: 'nut'),
      'e-main',
    );

    week.changePlan(null);
    await tester.pump();

    expect(_broken, findsOneWidget);
  });

  testWidgets('a pushed page follows what the food must be', (tester) async {
    final week = await openFrom(
      tester,
      nutDish,
      saturdayParty(main: 'nut'),
      'e-main',
    );
    await tester.pump();
    expect(_broken, findsNothing);

    week.changePlan(saturdayParty(needs: nutFree, main: 'nut'));
    await tester.pump();

    expect(_broken, findsOneWidget);
  });

  testWidgets('with the switch off the page and cooking mode are as before', (
    tester,
  ) async {
    when(() => flags.isEnabled(any())).thenReturn(false);
    await openFrom(
      tester,
      nutDish,
      saturdayParty(needs: nutFree, main: 'nut'),
      'e-main',
    );
    expect(_broken, findsNothing);
    expect(_unchecked, findsNothing);

    await tester.tap(
      find.byKey(const ValueKey('test-recipe-detail-start-cooking')),
    );
    await tester.pumpAndSettle();
    expect(pushed!.arguments! as Map, isNot(contains('guestNeeds')));
  });

  testWidgets('"Börja laga" takes the needs into cooking mode', (tester) async {
    await openFrom(
      tester,
      nutDish,
      saturdayParty(needs: nutFree, main: 'nut'),
      'e-main',
    );

    await tester.tap(
      find.byKey(const ValueKey('test-recipe-detail-start-cooking')),
    );
    await tester.pumpAndSettle();

    expect(pushed!.name, Routes.cookingMode);
    expect(
      (pushed!.arguments! as Map)['guestNeeds'],
      const GuestNeeds(nutFree),
    );
  });

  testWidgets('cooked straight from Hem the needs go along', (tester) async {
    await pumpHome(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => CookedFinishFlow.cook(
            context,
            nutDish,
            guestNeeds: const GuestNeeds(nutFree),
          ),
          child: const Text('laga'),
        ),
      ),
    );
    await tester.tap(find.text('laga'));
    await tester.pumpAndSettle();

    expect(pushed!.name, Routes.cookingMode);
    expect(
      (pushed!.arguments! as Map)['guestNeeds'],
      const GuestNeeds(nutFree),
    );

    // A recipe without steps goes on to its page, which still warns.
    Navigator.of(tester.element(find.text('nästa'))).pop('annat');
    await tester.pumpAndSettle();
    expect(pushed!.name, Routes.recipeDetail);
    expect(
      decodeRecipeDetailRouteArgs(pushed!.arguments).guestNeeds,
      const GuestNeeds(nutFree),
    );
  });

  group('opened outside the week', () {
    const resume = ValueKey('test-recipe-detail-resume');

    // The fixtures' Friday, the day before the party.
    Future<void> onFriday(Future<void> Function() body) =>
        withClock(Clock.fixed(DateTime(2099, 1, 9, 17)), body);

    late _MockWeeks weeks;
    setUp(() {
      registerFallbackValue(DateTime(2099));
      CookingStepMemory.reset();
      weeks = _MockWeeks();
      // This phone holds no copy unless a test says so.
      when(() => weeks.readWeekCopy(any())).thenAnswer(
        (_) async => WeeklyMenuPlanRead(plan: partyWeek(), readFailed: false),
      );
      TestServiceLocator.registerMock<WeeklyMenuPlanService>(weeks);
    });
    tearDown(CookingStepMemory.reset);

    void answer(FutureOr<WeeklyMenuPlanRead> Function() read) => when(
      () => weeks.readWeekFromServer(any()),
    ).thenAnswer((_) async => read());

    void stored(WeeklyMenuPlan plan) => answer(
      () => WeeklyMenuPlanRead(plan: plan, readFailed: false),
    );

    Recipe cookable(Recipe recipe) =>
        recipe.copyWith(instructions: ['Hacka', 'Stek', 'Koka']);

    void readsNoWeek() {
      verifyNever(() => weeks.readWeekFromServer(any()));
      verifyNever(() => weeks.readWeekCopy(any()));
    }

    Future<void> openBare(
      WidgetTester tester,
      Recipe recipe, {
      Object? arguments,
    }) async {
      final service = MockUnifiedRecipeService();
      service.setRecipeState(recipes: [recipe], isInitialized: true);
      TestServiceLocator.registerMock<UnifiedRecipeService>(service);
      await pumpHome(
        tester,
        RecipeDetailView.fromRouteArgs(
          decodeRecipeDetailRouteArgs(arguments ?? recipe),
        ),
      );
    }

    final sent = SharedRecipe(
      id: 's1',
      sharedByUserId: 'u2',
      sharedByDisplayName: 'Erik',
      sharedAt: DateTime(2099),
      recipeTitle: 'nut',
      originalRecipeId: 'nut',
      sentCopy: nutDish,
    );
    for (final (how, arguments) in [
      ('from the library, a search or the user\'s own link', nutDish),
      (
        'as a copy somebody sent',
        <String, dynamic>{'recipe': nutDish, 'receivedCopy': sent},
      ),
      (
        'on somebody\'s profile',
        <String, dynamic>{'recipe': nutDish, 'publicCopy': true},
      ),
    ]) {
      testWidgets('a party\'s dish opened $how warns, for one read of the '
          'week', (tester) async {
        await onFriday(() async {
          stored(saturdayParty(needs: nutFree, main: 'nut'));
          await openBare(tester, nutDish, arguments: arguments);

          expect(_broken, findsOneWidget);
          verify(() => weeks.readWeekFromServer(any())).called(1);
          verifyNever(() => weeks.readWeekCopy(any()));
        });
      });
    }

    testWidgets('a kept recipe the week names as it was in the invitation '
        'warns', (tester) async {
      await onFriday(() async {
        stored(saturdayParty(needs: nutFree, main: 'invited'));
        final kept = wishRecipe('nut', nuts: TriState.contains);
        kept.core.origin = RecipeOrigin.fromStored(const {
          'core': <String, dynamic>{},
          RecipeOrigin.invitedFromIdKey: 'invited',
        });
        await openBare(tester, kept);

        expect(_broken, findsOneWidget);
      });
    });

    testWidgets('somebody else\'s open link is on no week, and reads none', (
      tester,
    ) async {
      await onFriday(() async {
        stored(saturdayParty(needs: nutFree, main: 'nut'));
        await pumpHome(
          tester,
          RecipeDetailView(
            recipe: nutDish,
            link: const OpenRecipeLink(code: 't'),
          ),
        );

        expect(_broken, findsNothing);
        expect(_unchecked, findsNothing);
        readsNoWeek();
      });
    });

    group('when the server does not answer', () {
      void copy(WeeklyMenuPlan plan) =>
          when(() => weeks.readWeekCopy(any())).thenAnswer(
            (_) async => WeeklyMenuPlanRead(plan: plan, readFailed: false),
          );

      for (final (how, server)
          in <(String, FutureOr<WeeklyMenuPlanRead> Function())>[
            (
              'fails',
              () => WeeklyMenuPlanRead(plan: partyWeek(), readFailed: true),
            ),
            ('is silent', () => Completer<WeeklyMenuPlanRead>().future),
          ]) {
        testWidgets('and $how, this phone\'s "no party" is not believed', (
          tester,
        ) async {
          await onFriday(() async {
            answer(server);
            copy(partyWeek());
            await openBare(tester, safeDish);
            await tester.pump(const Duration(seconds: 3));
            await tester.pump();

            expect(_unread, findsOneWidget);
            expect(_broken, findsNothing);
          });
        });

        testWidgets('and $how, a party in this phone\'s copy still warns', (
          tester,
        ) async {
          await onFriday(() async {
            answer(server);
            copy(saturdayParty(needs: nutFree, main: 'nut'));
            await openBare(tester, nutDish);
            await tester.pump(const Duration(seconds: 3));
            await tester.pump();

            expect(_broken, findsOneWidget);
            expect(_unread, findsOneWidget);
          });
        });
      }

      testWidgets('the copy it gave back is used as it is', (tester) async {
        await onFriday(() async {
          answer(
            () => WeeklyMenuPlanRead(
              plan: saturdayParty(needs: nutFree, main: 'nut'),
              readFailed: true,
            ),
          );
          await openBare(tester, nutDish);

          expect(_broken, findsOneWidget);
          expect(_unread, findsOneWidget);
          verifyNever(() => weeks.readWeekCopy(any()));
        });
      });

      for (final (day, warns) in [
        (DayOfWeek.sat, true),
        (DayOfWeek.sun, false),
      ]) {
        testWidgets('the copy it gave back is used when it holds only a box, '
            'on $day', (tester) async {
          await onFriday(() async {
            answer(
              () => WeeklyMenuPlanRead(
                plan: partyWeek(parties: {DayOfWeek.sat: nutFree}).copyWith(
                  lunchboxes: {
                    BoxSlots.lunch(day): const Lunchbox(
                      source: LunchboxSource.prepDay,
                      recipeId: 'nut',
                    ),
                  },
                ),
                readFailed: true,
              ),
            );
            await openBare(tester, nutDish);

            expect(_broken, warns ? findsOneWidget : findsNothing);
            expect(_unread, findsOneWidget);
            verifyNever(() => weeks.readWeekCopy(any()));
          });
        });
      }
    });

    testWidgets('"Fortsätt laga" on a party\'s dish warns, and takes the '
        'needs into cooking mode', (tester) async {
      await onFriday(() async {
        stored(saturdayParty(needs: nutFree, main: 'nut'));
        CookingStepMemory.remember('nut', 1);
        await openBare(tester, cookable(nutDish));

        expect(_broken, findsOneWidget);
        await tester.tap(find.byKey(resume));
        await tester.pumpAndSettle();
        expect(
          (pushed!.arguments! as Map)['guestNeeds'],
          const GuestNeeds(nutFree),
        );
      });
    });

    testWidgets('a week that cannot be read is said, never passed as free', (
      tester,
    ) async {
      await onFriday(() async {
        answer(
          () => WeeklyMenuPlanRead(plan: partyWeek(), readFailed: true),
        );
        CookingStepMemory.remember('safe', 1);
        await openBare(tester, cookable(safeDish));

        expect(_unchecked, findsOneWidget);
      });
    });

    testWidgets('"Fortsätt laga" waits for the week, and no longer than three '
        'seconds', (tester) async {
      await onFriday(() async {
        final never = Completer<WeeklyMenuPlanRead>();
        answer(() => never.future);
        CookingStepMemory.remember('nut', 1);
        await openBare(tester, cookable(nutDish));

        await tester.tap(find.byKey(resume));
        await tester.pump();
        await tester.tap(find.byKey(resume));
        await tester.pump();
        expect(pushed, isNull);
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
        expect(pushes, 1);
        expect(
          (pushed!.arguments! as Map)['guestNeeds'],
          const GuestNeeds.unread(),
        );
      });
    });

    testWidgets('back from cooking the week is asked, and a week that stops '
        'answering keeps the warning', (tester) async {
      await onFriday(() async {
        stored(partyWeek());
        await openBare(tester, cookable(nutDish));
        expect(_broken, findsNothing);
        stored(saturdayParty(needs: nutFree, main: 'nut'));

        Future<void> cook(ValueKey<String> button) async {
          await tester.tap(find.byKey(button));
          await tester.pumpAndSettle();
          CookingStepMemory.remember('nut', 1);
          tester.state<NavigatorState>(find.byType(Navigator)).pop();
          await tester.pumpAndSettle();
        }

        await cook(const ValueKey('test-recipe-detail-start-cooking'));
        expect(_broken, findsOneWidget);

        answer(() => WeeklyMenuPlanRead(plan: partyWeek(), readFailed: true));
        await cook(resume);
        expect(_broken, findsOneWidget);
        expect(_unchecked, findsNothing);
      });
    });

    testWidgets('a partly read week adds its needs to the ones the page '
        'already knows', (tester) async {
      var later = false;
      when(() => weeks.readWeekFromServer(any())).thenAnswer((call) async {
        final sunday = call.positionalArguments.single == partyMonday;
        if (later && !sunday) {
          return WeeklyMenuPlanRead(plan: partyWeek(), readFailed: true);
        }
        return WeeklyMenuPlanRead(
          plan: sunday
              ? partyWeek(
                  entries: [partyDish('e', DayOfWeek.sun, recipeId: 'nut')],
                  parties: {
                    DayOfWeek.sun: later ? {'vegetarisk'} : nutFree,
                  },
                )
              : partyWeek(),
          readFailed: false,
        );
      });
      await withClock(Clock.fixed(DateTime(2099, 1, 11, 17)), () async {
        CookingStepMemory.remember('nut', 1);
        await openBare(tester, cookable(nutDish));

        Future<void> resumeAndReturn() async {
          await tester.tap(find.byKey(resume));
          await tester.pumpAndSettle();
          CookingStepMemory.remember('nut', 1);
          tester.state<NavigatorState>(find.byType(Navigator)).pop();
          await tester.pumpAndSettle();
        }

        later = true;
        await resumeAndReturn();

        expect(_broken, findsOneWidget);
        expect(_unread, findsOneWidget);
        await tester.tap(find.byKey(resume));
        await tester.pumpAndSettle();
        expect(
          (pushed!.arguments! as Map)['guestNeeds'],
          const GuestNeeds.partlyRead({...nutFree, 'vegetarisk'}),
        );
      });
    });

    testWidgets('a page opened from the week has been told, and reads none', (
      tester,
    ) async {
      await onFriday(() async {
        stored(saturdayParty(needs: nutFree, main: 'nut'));
        CookingStepMemory.remember('nut', 1);
        await openFrom(
          tester,
          cookable(nutDish),
          partyWeek(entries: [partyDish('e', DayOfWeek.fri, recipeId: 'nut')]),
          'e',
        );

        readsNoWeek();
        expect(_broken, findsNothing);
      });
    });

    for (final (day, warns) in [
      (DayOfWeek.sat, true),
      (DayOfWeek.sun, false),
    ]) {
      testWidgets('a recipe only in a box on $day, the party being on '
          'Saturday, warns: $warns', (tester) async {
        await onFriday(() async {
          stored(
            saturdayParty(needs: nutFree).copyWith(
              lunchboxes: {
                BoxSlots.lunch(day): const Lunchbox(
                  source: LunchboxSource.prepDay,
                  recipeId: 'nut',
                ),
              },
            ),
          );
          await openBare(tester, nutDish);

          expect(_broken, warns ? findsOneWidget : findsNothing);
        });
      });
    }

    testWidgets('a dish on no party says nothing', (tester) async {
      await onFriday(() async {
        stored(saturdayParty(needs: nutFree));
        CookingStepMemory.remember('nut', 1);
        await openBare(tester, cookable(nutDish));

        expect(_broken, findsNothing);
        expect(_unchecked, findsNothing);
      });
    });

    testWidgets('on Sunday the dish of Monday\'s party is known', (
      tester,
    ) async {
      final monday = DateTime(2099, 1, 12);
      when(() => weeks.readWeekFromServer(any())).thenAnswer(
        (call) async => WeeklyMenuPlanRead(
          plan: call.positionalArguments.single == monday
              ? partyWeek(
                  monday: monday,
                  entries: [partyDish('e', DayOfWeek.mon, recipeId: 'nut')],
                  parties: {DayOfWeek.mon: nutFree},
                )
              : partyWeek(),
          readFailed: false,
        ),
      );
      await withClock(Clock.fixed(DateTime(2099, 1, 11, 17)), () async {
        CookingStepMemory.remember('nut', 1);
        await openBare(tester, cookable(nutDish));

        expect(_broken, findsOneWidget);
      });
    });

    for (final (failed, how) in [
      (DateTime(2099, 1, 12), 'fails'),
      (DateTime(2099, 1, 5), 'fails'),
      (DateTime(2099, 1, 12), 'never answers'),
    ]) {
      testWidgets('on Sunday, when the week of $failed $how, the other week\'s '
          'needs stand and the dish is said not to be checked', (tester) async {
        WeeklyMenuPlan party(DateTime monday, DayOfWeek day) => partyWeek(
          monday: monday,
          entries: [partyDish('e', day, recipeId: 'nut')],
          parties: {day: nutFree},
        );
        when(() => weeks.readWeekFromServer(any())).thenAnswer((call) async {
          final monday = call.positionalArguments.single as DateTime;
          if (monday == failed) {
            if (how == 'never answers') {
              return Completer<WeeklyMenuPlanRead>().future;
            }
            return WeeklyMenuPlanRead(plan: partyWeek(), readFailed: true);
          }
          return WeeklyMenuPlanRead(
            plan: monday == partyMonday
                ? party(monday, DayOfWeek.sun)
                : party(monday, DayOfWeek.mon),
            readFailed: false,
          );
        });
        await withClock(Clock.fixed(DateTime(2099, 1, 11, 17)), () async {
          CookingStepMemory.remember('nut', 1);
          await openBare(tester, cookable(nutDish));
          await tester.pump(const Duration(seconds: 3));
          await tester.pump();

          expect(_broken, findsOneWidget);
          expect(_unread, findsOneWidget);
          await tester.tap(find.byKey(resume));
          await tester.pumpAndSettle();
          expect(
            (pushed!.arguments! as Map)['guestNeeds'],
            const GuestNeeds.partlyRead(nutFree),
          );
        });
      });
    }

    testWidgets('on Sunday a dish of two parties carries what both need', (
      tester,
    ) async {
      when(() => weeks.readWeekFromServer(any())).thenAnswer((call) async {
        final monday = call.positionalArguments.single as DateTime;
        final sunday = monday == partyMonday;
        final day = sunday ? DayOfWeek.sun : DayOfWeek.mon;
        return WeeklyMenuPlanRead(
          plan: partyWeek(
            monday: monday,
            entries: [partyDish('e', day, recipeId: 'nut')],
            parties: {
              day: sunday ? {'vegetarisk'} : nutFree,
            },
          ),
          readFailed: false,
        );
      });
      await withClock(Clock.fixed(DateTime(2099, 1, 11, 17)), () async {
        CookingStepMemory.remember('nut', 1);
        await openBare(tester, cookable(nutDish));

        expect(_broken, findsOneWidget);
        expect(_unread, findsNothing);

        await tester.tap(find.byKey(resume));
        await tester.pumpAndSettle();
        expect(
          (pushed!.arguments! as Map)['guestNeeds'],
          const GuestNeeds({...nutFree, 'vegetarisk'}),
        );
      });
    });

    testWidgets('the card of who is cooking opens a page that warns', (
      tester,
    ) async {
      await onFriday(() async {
        stored(saturdayParty(needs: nutFree, main: 'nut'));
        final service = MockUnifiedRecipeService();
        service.setRecipeState(recipes: [nutDish], isInitialized: true);
        TestServiceLocator.registerMock<UnifiedRecipeService>(service);
        await pumpHome(
          tester,
          Material(
            child: CookingSessionCard(
              sessions: [
                CookingSession(
                  recipeId: 'nut',
                  recipeTitle: 'nut',
                  startedAt: DateTime(2099, 1, 9, 16),
                  userId: 'u2',
                  userName: 'Erik',
                ),
              ],
            ),
          ),
        );
        await tester.tap(find.byType(CookingSessionCard));
        await tester.pump();
        final arguments = pushed!.arguments;
        await tester.pumpWidget(const SizedBox());
        await openBare(tester, nutDish, arguments: arguments);

        expect(_broken, findsOneWidget);
      });
    });

    testWidgets('with the switch off no week is read and the card opens as '
        'before', (tester) async {
      when(() => flags.isEnabled(any())).thenReturn(false);
      await onFriday(() async {
        stored(saturdayParty(needs: nutFree, main: 'nut'));
        CookingStepMemory.remember('nut', 1);
        await openBare(tester, cookable(nutDish));

        expect(_broken, findsNothing);
        await tester.tap(find.byKey(resume));
        await tester.pumpAndSettle();
        expect(pushed!.arguments! as Map, isNot(contains('guestNeeds')));
        readsNoWeek();

        await tester.pumpWidget(const SizedBox());
        await pumpHome(
          tester,
          Builder(
            builder: (context) => TextButton(
              onPressed: () => openCookingSessionRecipe(
                context,
                CookingSession(
                  recipeId: 'nut',
                  recipeTitle: 'nut',
                  startedAt: DateTime(2099, 1, 9, 16),
                  userId: 'u2',
                  userName: 'Erik',
                ),
              ),
              child: const Text('öppna'),
            ),
          ),
        );
        await tester.tap(find.text('öppna'));
        await tester.pump();
        expect(pushed!.arguments, isA<Recipe>());
      });
    });
  });

  testWidgets('a wide page shows it too', (tester) async {
    await openFrom(
      tester,
      nutDish,
      saturdayParty(needs: nutFree, main: 'nut'),
      'e-main',
      size: const Size(1400, 1400),
    );

    expect(_broken, findsOneWidget);
  });
}
