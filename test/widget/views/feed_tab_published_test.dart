// BUT-2525: the "har publicerat" row in Flöde. Same harness as
// feed_tab_recipe_image_test.dart.

library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';

import 'package:butlery/widgets/common/recipe_thumbnail.dart';
import 'package:butlery/widgets/common/avatar_circle.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/social/activity_event.dart';
import 'package:butlery/services/recipe/public_recipe_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/social/activity_feed_viewmodel.dart';
import 'package:butlery/views/social/friends_list/feed_tab.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/recipe_factory.dart';
import '../../views/helpers/view_test_helpers.dart';

class _MockActivityFeedViewModel extends Mock
    implements ActivityFeedViewModel {}

class _MockPublicRecipeService extends Mock implements PublicRecipeService {}

class _Flags extends Mock implements FeatureFlagService {}

void main() {
  late _Flags flags;
  late _MockActivityFeedViewModel feedVm;
  late _MockPublicRecipeService publicRecipes;
  late List<RouteSettings> pushed;

  setUpAll(() {
    production.ServiceLocator.initialize(DIContainer());
  });

  setUp(() async {
    await ViewTestHelpers.setupViewTestEnvironment();
    flags = _Flags();
    when(
      () => flags.isEnabled(FeatureFlags.enablePublishedFeed),
    ).thenReturn(false);
    TestServiceLocator.registerMock<FeatureFlagService>(flags);
    feedVm = _MockActivityFeedViewModel();
    when(() => feedVm.isLoading).thenReturn(false);
    when(() => feedVm.error).thenReturn(null);
    when(() => feedVm.hasMore).thenReturn(false);
    when(() => feedVm.filter).thenReturn(null);
    when(() => feedVm.isLoadingMore).thenReturn(false);
    when(() => feedVm.loadMoreError).thenReturn(null);
    when(() => feedVm.loadFeed()).thenAnswer((_) async {});
    publicRecipes = _MockPublicRecipeService();
    TestServiceLocator.registerMock<PublicRecipeService>(publicRecipes);
    pushed = [];
  });

  tearDown(() async {
    await TestServiceLocator.reset();
    await ViewTestHelpers.teardownViewTestEnvironment();
  });

  ActivityEvent published(int count) => ActivityEvent(
    id: 'published_anna_20261225',
    actorId: 'anna',
    actorDisplayName: 'Anna',
    type: ActivityEventType.published,
    recipeId: 'r${count - 1}',
    recipeTitle: 'Rätt ${count - 1}',
    // Stored oldest first.
    extraData: {
      'recipes': [
        for (var i = 0; i < count; i++) {'id': 'r$i', 'title': 'Rätt $i'},
      ],
    },
  );

  Future<void> pumpFeed(
    WidgetTester tester,
    List<ActivityEvent> events, {
    ThemeData? theme,
  }) async {
    when(() => feedVm.events).thenReturn(events);
    when(() => feedVm.filteredEvents).thenReturn(events);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('sv'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: theme ?? AppTheme.lightTheme,
        onGenerateRoute: (settings) {
          if (settings.name != '/') pushed.add(settings);
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (context) => settings.name == '/'
                ? Scaffold(body: FeedTab.build(context, feedVm))
                : const Scaffold(),
          );
        },
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('one recipe: its title, no "Visa alla", never "delade"', (
    tester,
  ) async {
    await pumpFeed(tester, [published(1)]);

    expect(
      find.textContaining('har publicerat ett nytt recept', findRichText: true),
      findsOneWidget,
    );
    expect(find.textContaining('delade', findRichText: true), findsNothing);
    expect(find.text('Rätt 0'), findsOneWidget);
    expect(find.text('Visa alla'), findsNothing);
  });

  testWidgets('many: the three newest, and "Visa alla" opens the profile', (
    tester,
  ) async {
    await pumpFeed(tester, [published(12)]);

    expect(
      find.textContaining('har publicerat 12 nya recept', findRichText: true),
      findsOneWidget,
    );
    for (final title in ['Rätt 11', 'Rätt 10', 'Rätt 9']) {
      expect(find.text(title), findsOneWidget);
    }
    expect(find.text('Rätt 8'), findsNothing);

    await tester.tap(find.text('Visa alla'));
    await tester.pumpAndSettle();
    expect(pushed.single.name, Routes.publicProfile);
    expect(pushed.single.arguments, 'anna');
  });

  testWidgets('rows and "Visa alla" keep the page margin', (tester) async {
    await pumpFeed(tester, [published(12)]);

    final picture = tester.getTopLeft(find.byType(RecipeThumbnail).first).dx;
    expect(tester.getTopLeft(find.text('Visa alla')).dx, picture);
    expect(tester.getTopLeft(find.byType(AvatarCircle)).dx, 16);
    expect(
      tester.getSize(find.byType(TextButton)).height,
      greaterThanOrEqualTo(48),
    );
  });

  testWidgets('a tap opens the profile copy', (tester) async {
    final copy = RecipeFactory.build(id: 'r0', title: 'Rätt 0');
    when(
      () => publicRecipes.fetchPublicRecipe(ownerId: 'anna', recipeId: 'r0'),
    ).thenAnswer((_) async => copy);
    await pumpFeed(tester, [published(1)]);

    await tester.tap(find.text('Rätt 0'));
    await tester.pumpAndSettle();

    expect(pushed.single.name, Routes.recipeDetail);
    final args = pushed.single.arguments! as Map<String, dynamic>;
    expect(args['recipe'], copy);
    expect(args['publicCopy'], isTrue);
    expect(args['readOnly'], isTrue);
  });

  testWidgets('a second tap while the copy is read opens it only once', (
    tester,
  ) async {
    final read = Completer<Recipe?>();
    when(
      () => publicRecipes.fetchPublicRecipe(ownerId: 'anna', recipeId: 'r0'),
    ).thenAnswer((_) => read.future);
    await pumpFeed(tester, [published(1)]);

    await tester.tap(find.text('Rätt 0'));
    await tester.pump();
    await tester.tap(find.text('Rätt 0'));
    read.complete(RecipeFactory.build(id: 'r0', title: 'Rätt 0'));
    await tester.pumpAndSettle();

    expect(pushed, hasLength(1));
  });

  testWidgets('a recipe taken off the profile says so', (tester) async {
    when(
      () => publicRecipes.fetchPublicRecipe(ownerId: 'anna', recipeId: 'r0'),
    ).thenAnswer((_) async => null);
    await pumpFeed(tester, [published(1)]);

    await tester.tap(find.text('Rätt 0'));
    await tester.pump();

    expect(find.text('Receptet visas inte längre.'), findsOneWidget);
    expect(pushed, isEmpty);
  });

  testWidgets('a copy that cannot be read asks for a connection', (
    tester,
  ) async {
    when(
      () => publicRecipes.fetchPublicRecipe(ownerId: 'anna', recipeId: 'r0'),
    ).thenThrow(Exception('unavailable'));
    await pumpFeed(tester, [published(1)]);

    await tester.tap(find.text('Rätt 0'));
    await tester.pump();

    expect(
      find.textContaining('Du behöver vara uppkopplad'),
      findsOneWidget,
    );
    expect(pushed, isEmpty);
  });

  testWidgets('no publish filter when the feature is off', (tester) async {
    await pumpFeed(tester, [published(1)]);
    expect(find.text('Nya recept'), findsNothing);
    expect(find.text('Allt'), findsOneWidget);
  });

  testWidgets('the "Nya recept" chip filters to published rows', (
    tester,
  ) async {
    when(
      () => flags.isEnabled(FeatureFlags.enablePublishedFeed),
    ).thenReturn(true);
    await pumpFeed(tester, [published(1)]);

    await tester.ensureVisible(find.text('Nya recept'));
    await tester.tap(find.text('Nya recept'));

    verify(() => feedVm.setFilter(ActivityEventType.published)).called(1);
  });

  testWidgets('a first load that failed offers to try again', (tester) async {
    when(() => feedVm.error).thenReturn('Kunde inte ladda flödet');
    await pumpFeed(tester, const []);

    await tester.tap(find.text('Försök igen'));

    verify(() => feedVm.loadFeed()).called(1);
  });

  testWidgets('the empty feed names new recipes', (tester) async {
    await pumpFeed(tester, const []);

    expect(
      find.text(
        'När dina vänner lagar mat eller publicerar ett nytt recept dyker '
        'det upp här. Recept de delar med en grupp kan också synas.',
      ),
      findsOneWidget,
    );
  });

  for (final brightness in Brightness.values) {
    testWidgets('fits a narrow phone at 200 % text (${brightness.name})', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(320, 640)
        ..devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await pumpFeed(
        tester,
        [published(12)],
        theme: brightness == Brightness.dark
            ? AppTheme.darkTheme
            : AppTheme.lightTheme,
      );

      expect(tester.takeException(), isNull);
      expect(find.text('Rätt 11'), findsOneWidget);
    });
  }
}
