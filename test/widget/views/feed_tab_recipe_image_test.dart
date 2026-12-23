// A feed card without a cook-snap photo shows the recipe's own picture beside
// the title; the cook-snap album keeps precedence. Same harness as
// feed_tab_navigation_test.dart.

library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/social/activity_event.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/social/activity_feed_viewmodel.dart';
import 'package:butlery/views/social/friends_list/feed_tab.dart';
import 'package:butlery/widgets/common/recipe_thumbnail.dart';
import 'package:butlery/widgets/recipe/cook_snap_photo_carousel.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/mocks/production_mocks.dart';
import '../../views/helpers/view_test_helpers.dart';

class _MockActivityFeedViewModel extends Mock
    implements ActivityFeedViewModel {}

class _MockNavigatorObserver extends Mock implements NavigatorObserver {}

const _recipeTitle = 'Vännens Pasta';

void main() {
  late _MockActivityFeedViewModel feedVm;
  late _MockNavigatorObserver navObserver;

  setUpAll(() {
    production.ServiceLocator.initialize(DIContainer());
    registerFallbackValue(
      MaterialPageRoute<dynamic>(builder: (_) => const SizedBox()),
    );
  });

  setUp(() async {
    await ViewTestHelpers.setupViewTestEnvironment();
    feedVm = _MockActivityFeedViewModel();
    when(() => feedVm.isLoading).thenReturn(false);
    when(() => feedVm.error).thenReturn(null);
    when(() => feedVm.hasMore).thenReturn(false);
    when(() => feedVm.filter).thenReturn(null);
    when(() => feedVm.isLoadingMore).thenReturn(false);
    when(() => feedVm.loadMoreError).thenReturn(null);
    when(() => feedVm.addListener(any())).thenReturn(null);
    when(() => feedVm.removeListener(any())).thenReturn(null);
    navObserver = _MockNavigatorObserver();
    when(() => navObserver.navigator).thenReturn(null);
  });

  tearDown(() async {
    await TestServiceLocator.reset();
    await ViewTestHelpers.teardownViewTestEnvironment();
  });

  Future<void> pumpFeed(WidgetTester tester, ActivityEvent event) async {
    when(() => feedVm.events).thenReturn([event]);
    when(() => feedVm.filteredEvents).thenReturn([event]);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('sv', 'SE'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: AppTheme.lightTheme,
        navigatorObservers: [navObserver],
        routes: {
          Routes.recipeDetail: (_) => const Scaffold(body: Text('detail')),
        },
        home: Builder(
          builder: (context) => Scaffold(
            body: FeedTab.build(context, feedVm, hasFriends: true),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  ActivityEvent shared(Map<String, dynamic> extra) => ActivityEvent(
    id: 'event-img',
    actorId: 'friend-owner-abc',
    actorDisplayName: 'Anna',
    type: ActivityEventType.shared,
    recipeId: 'recipe-xyz-123',
    recipeTitle: _recipeTitle,
    extraData: extra,
  );

  testWidgets('a share with a recipe image shows the thumbnail left of the '
      'title', (tester) async {
    await pumpFeed(
      tester,
      shared(const {'recipeImageUrl': 'https://example.invalid/r.jpg'}),
    );

    final thumb = find.byType(RecipeThumbnail);
    expect(thumb, findsOneWidget);
    expect(
      tester.getTopLeft(thumb).dx,
      lessThan(tester.getTopLeft(find.text(_recipeTitle)).dx),
    );
    expect(find.byType(CookSnapPhotoCarousel), findsNothing);
  });

  testWidgets('the cook-snap album wins over the recipe image', (tester) async {
    await pumpFeed(
      tester,
      shared(const {
        'recipeImageUrl': 'https://example.invalid/r.jpg',
        'photoUrls': ['https://example.invalid/a.jpg'],
      }),
    );

    expect(find.byType(CookSnapPhotoCarousel), findsOneWidget);
    expect(find.byType(RecipeThumbnail), findsNothing);
  });

  ActivityEvent cooked(Map<String, dynamic> extra) => ActivityEvent(
    id: 'event-cooked',
    actorId: 'friend-owner-abc',
    actorDisplayName: 'Anna',
    type: ActivityEventType.cooked,
    recipeId: 'recipe-xyz-123',
    recipeTitle: _recipeTitle,
    extraData: extra,
  );

  testWidgets("a cook without a photo shows the recipe's picture", (
    tester,
  ) async {
    await pumpFeed(
      tester,
      cooked(const {'recipeImageUrl': 'https://example.invalid/r.jpg'}),
    );

    final thumb = tester.widget<RecipeThumbnail>(find.byType(RecipeThumbnail));
    expect(thumb.imageUrls, ['https://example.invalid/r.jpg']);
    expect(find.byType(CookSnapPhotoCarousel), findsNothing);
    expect(find.textContaining('lagade', findRichText: true), findsOneWidget);
  });

  testWidgets('a cook with no picture at all shows the empty square, reads as '
      'one button and fits at double text size', (tester) async {
    final handle = tester.ensureSemantics();
    tester.view
      ..physicalSize = const Size(320, 640)
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await pumpFeed(tester, cooked(const {}));
    // The row fades in, and is not read out until it shows.
    await tester.pumpAndSettle();

    final thumb = tester.widget<RecipeThumbnail>(find.byType(RecipeThumbnail));
    expect(thumb.imageUrls, isEmpty);
    expect(tester.takeException(), isNull);
    final title = find.bySemanticsLabel(RegExp(_recipeTitle));
    expect(title, findsOneWidget);
    expect(
      tester.getSemantics(title).flagsCollection.isButton,
      isTrue,
    );
    handle.dispose();
  });

  testWidgets('without any image only the title row is drawn', (tester) async {
    await pumpFeed(tester, shared(const {}));

    expect(find.byType(RecipeThumbnail), findsNothing);
    expect(find.text(_recipeTitle), findsOneWidget);
  });

  testWidgets('tapping the thumbnail opens the recipe like tapping the title', (
    tester,
  ) async {
    final friendRecipe = RecipeFactory.build(
      id: 'recipe-xyz-123',
      title: _recipeTitle,
      createdBy: 'friend-owner-abc',
    );
    final recipeService = MockUnifiedRecipeService();
    recipeService.setRecipeState(recipes: [], isInitialized: true);
    TestServiceLocator.registerMock<UnifiedRecipeService>(recipeService);
    when(
      () => recipeService.fetchFriendRecipe(
        ownerId: 'friend-owner-abc',
        recipeId: 'recipe-xyz-123',
      ),
    ).thenAnswer((_) async => friendRecipe);

    await pumpFeed(
      tester,
      shared(const {'recipeImageUrl': 'https://example.invalid/r.jpg'}),
    );
    await tester.tap(find.byType(RecipeThumbnail));
    await tester.pumpAndSettle();

    final pushed = verify(
      () => navObserver.didPush(captureAny(), any()),
    ).captured.cast<Route<dynamic>>();
    final detail = pushed.where((r) => r.settings.name == Routes.recipeDetail);
    expect(detail, hasLength(1));
    final args = detail.single.settings.arguments as Map<String, dynamic>;
    expect(args['recipe'], friendRecipe);
    expect(args['readOnly'], isTrue);
  });

  testWidgets('the actor name is drawn in the theme onSurface colour, not the '
      'RichText default', (tester) async {
    await pumpFeed(tester, shared(const {}));

    final cs = Theme.of(
      tester.element(find.byType(Scaffold).first),
    ).colorScheme;
    expect(cs.brightness, Brightness.light);

    final rich = tester
        .widgetList<RichText>(find.byType(RichText))
        .firstWhere((r) => r.text.toPlainText().contains('Anna'));
    final root = rich.text as TextSpan;
    final nameSpan = root.children!.whereType<TextSpan>().firstWhere(
      (s) => s.text == 'Anna',
    );
    final effective = nameSpan.style?.color ?? root.style?.color;

    expect(effective, cs.onSurface);
  });
}
