/// BUT-2525: the "har publicerat" rows in Flöde, and "Publikt · sparat av 3"
/// on the owner's recipe, 360 dp wide, light and dark.
///
/// Made and compared on Linux only (linux_golden_helper.dart).
library;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/models/social/activity_event.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/recipe/public_recipe_service.dart';
import 'package:butlery/viewmodels/social/activity_feed_viewmodel.dart';
import 'package:butlery/views/recipe_detail/recipe_profile_visibility.dart';
import 'package:butlery/views/social/friends_list/feed_tab.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/recipe_factory.dart';
import '../design_states/state_harness.dart';
import 'linux_golden_helper.dart';

class _MockFeed extends Mock implements ActivityFeedViewModel {}

class _FeedFlags extends Mock implements FeatureFlagService {}

class _MockPublicRecipes extends Mock implements PublicRecipeService {}

const _boundary = ValueKey('published-pill-boundary');
final _now = DateTime(2026, 12, 25, 12);

ActivityEvent _published(String name, List<String> titles) => ActivityEvent(
  id: 'published_$name',
  actorId: name,
  actorDisplayName: name,
  type: ActivityEventType.published,
  recipeId: 'r0',
  recipeTitle: titles.first,
  extraData: {
    'recipes': [
      for (final (i, title) in titles.indexed.toList().reversed)
        {'id': 'r$i', 'title': title},
    ],
  },
  createdAt: _now.subtract(const Duration(hours: 2)),
);

final _events = [
  _published('Anna', [
    'Kycklinggryta med citron',
    'Rabarberpaj',
    'Linssoppa med spiskummin',
    'Kanelbullar',
  ]),
  _published('Erik', ['Fiskgratäng med dill']),
];

void main() {
  refuseUpdateOffLinux();

  setUpAll(() async {
    await loadGoldenFonts();
    production.ServiceLocator.initialize(DIContainer());
  });

  setUp(() async {
    await TestServiceLocator.initialize();
    final service = _MockPublicRecipes();
    registerFallbackValue(RecipeFactory.build());
    when(() => service.savedByLabel(any())).thenAnswer((_) async => '3');
    TestServiceLocator.registerMock<PublicRecipeService>(service);
  });

  tearDown(TestServiceLocator.reset);

  void size(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  for (final mode in [Brightness.light, Brightness.dark]) {
    final modeName = mode == Brightness.dark ? 'dark' : 'light';

    testWidgets(
      'flode_publicerat ($modeName)',
      (tester) async {
        size(tester, const Size(360, 640));
        // This baseline shows a household with published activity enabled.
        final flags = _FeedFlags();
        when(
          () => flags.isEnabled(FeatureFlags.enablePublishedFeed),
        ).thenReturn(true);
        TestServiceLocator.registerMock<FeatureFlagService>(flags);
        final feed = _MockFeed();
        when(() => feed.events).thenReturn(_events);
        when(() => feed.filteredEvents).thenReturn(_events);
        when(() => feed.isLoading).thenReturn(false);
        when(() => feed.hasMore).thenReturn(false);
        await withClock(Clock.fixed(_now), () async {
          await tester.pumpWidget(
            stateApp(
              mode: mode,
              home: Builder(
                builder: (context) =>
                    Scaffold(body: FeedTab.build(context, feed)),
              ),
            ),
          );
          await tester.pumpAndSettle();
        });
        expect(find.text('Nya recept'), findsOneWidget);
        if (goldenSmokeRun) return;
        await expectScreenGolden('goldens/flode_publicerat_$modeName.png');
      },
      skip: !linuxGoldensCompareHere && !goldenSmokeRun,
    );

    testWidgets(
      'recept_sparat_av ($modeName)',
      (tester) async {
        size(tester, const Size(360, 80));
        await tester.pumpWidget(
          stateApp(
            mode: mode,
            home: Scaffold(
              body: Center(
                child: RepaintBoundary(
                  key: _boundary,
                  child: RecipeProfileVisibilityPill(
                    recipe: RecipeFactory.build(
                      createdBy: 'test-user-123',
                    ).copyWith(showOnProfile: true),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('PUBLIKT · SPARAT AV 3'), findsOneWidget);
        if (goldenSmokeRun) return;
        await expectScreenGolden(
          'goldens/recept_sparat_av_$modeName.png',
          of: find.byKey(_boundary),
        );
      },
      skip: !linuxGoldensCompareHere && !goldenSmokeRun,
    );
  }
}
