// test/widget/views/feed_tab_navigation_test.dart
//
// Task 5 (2026-06-21): Wire feed recipe tap to open a friend's shared recipe
// read-only.
// Task 9 (2026-06-21): Replace unavailable-branch with request-recipe dialog.
//
// Behavioral proofs:
// 1. fetchFriendRecipe returns a recipe → navigation pushes Routes.recipeDetail
//    with readOnly:true in the route arguments.
// 2. fetchFriendRecipe returns null → shows request dialog; confirming calls
//    requestRecipeShare and shows feedRecipeRequestSent snackbar.
// 3. With recipe invitations on, a copy already received opens instead of the
//    dialog (BUT-2660, R-77).
//
// Harness: NavigatorObserver (mocktail) captures pushed route settings.
// Uses production.ServiceLocator.initialize + TestServiceLocator bridge,
// mirroring recipe_detail_read_only_test.dart.

library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:butlery/widgets/common/feedback/inline_error.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/social/activity_event.dart';
import 'package:butlery/repositories/firebase/firebase_shared_recipe_repository.dart';
import 'package:butlery/repositories/interfaces/invited_recipe_repository.dart';
import 'package:butlery/services/unified/modules/social_recipe/recipe_copy_sender.dart';
import 'package:butlery/services/unified/modules/social_recipe/social_recipe_coordinator.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/social/modules/recipe_share_request_module.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/social/activity_feed_viewmodel.dart';
import 'package:butlery/views/social/friends_list/feed_tab.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/recipe/cook_snap_photo_carousel.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/mocks/production_mocks.dart';
import '../../test_support/invited_recipes.dart';
import '../../test_support/sent_recipe_copy.dart';
import '../../views/helpers/view_test_helpers.dart';

// ---- Mocks ----

class _MockNavigatorObserver extends Mock implements NavigatorObserver {}

class _MockActivityFeedViewModel extends Mock
    implements ActivityFeedViewModel {}

// ---- Constants ----

const _ownerUserId = 'friend-owner-abc';
// The default currentUserId injected by MockFactory.createPermissionService()
// is 'test-user-123' — used to test the own-recipe (readOnly:false) path.
const _currentUserId = 'test-user-123';
const _recipeId = 'recipe-xyz-123';
const _recipeTitle = 'Vännens Pasta';

class MockRecipeShareRequestModule extends Mock
    implements RecipeShareRequestModule {}

class _InvitedRecipes extends Mock implements InvitedRecipeRepository {}

void main() {
  late MockUnifiedRecipeService recipeService;
  late MockRecipeShareRequestModule shareRequestModule;
  late _MockNavigatorObserver navObserver;
  late Recipe friendRecipe;
  late ActivityEvent sharedEvent;
  late _MockActivityFeedViewModel feedVm;
  late FakeFirebaseFirestore firestore;
  late bool invitationsOn;

  setUpAll(() {
    production.ServiceLocator.initialize(DIContainer());
    registerFallbackValue(const RouteSettings());
    registerFallbackValue(RecipeFactory.build(id: 'fallback'));
    // Route fallback needed for captureAny() inside verify(didPush(...)).
    registerFallbackValue(
      MaterialPageRoute<dynamic>(builder: (_) => const SizedBox()),
    );
  });

  setUp(() async {
    await ViewTestHelpers.setupViewTestEnvironment();

    friendRecipe = RecipeFactory.build(
      id: _recipeId,
      title: _recipeTitle,
      createdBy: _ownerUserId,
      ingredients: ['pasta', 'tomatsås'],
      instructions: ['Koka.', 'Servera.'],
    );

    sharedEvent = ActivityEvent(
      id: 'event-1',
      actorId: _ownerUserId,
      actorDisplayName: 'Anna',
      type: ActivityEventType.shared,
      recipeId: _recipeId,
      recipeTitle: _recipeTitle,
    );

    recipeService = MockUnifiedRecipeService();
    recipeService.setRecipeState(recipes: [], isInitialized: true);
    TestServiceLocator.registerMock<UnifiedRecipeService>(recipeService);

    shareRequestModule = MockRecipeShareRequestModule();
    TestServiceLocator.registerMock<RecipeShareRequestModule>(
      shareRequestModule,
    );

    firestore = FakeFirebaseFirestore();
    invitationsOn = false;
    TestServiceLocator.registerMock<SocialRecipeCoordinator>(
      SocialRecipeCoordinator(
        getCacheHelper: FakeJsonCacheHelper.new,
        getCurrentUserId: () => _currentUserId,
        getCurrentUserDisplayName: () => 'Jag',
        setError: (_) {},
        notifyListeners: () {},
        getRecipe: (_) async => null,
        saveRecipe: (_) async => true,
        serviceAdapter: MockRecipeServiceAdapter(),
        sharedRecipeRepository: FirebaseSharedRecipeRepository(
          firestore: firestore,
          authRepository: FakeAuthRepository()
            ..setAuthState(
              user: FakeUser(uid: _currentUserId, displayName: 'Jag'),
              userId: _currentUserId,
              isAuthenticated: true,
            ),
        ),
        findFriendGroup: (_) => null,
        filterShareRecipients: (ids) async => ids,
        copySender: RecipeCopySender(
          gate: invitationsGate(() => invitationsOn),
          repository: _InvitedRecipes.new,
          getRecipe: (_) async => null,
          findFriendGroup: (_) => null,
          currentUserId: () => _currentUserId,
        ),
      ),
    );

    feedVm = _MockActivityFeedViewModel();
    when(() => feedVm.isLoading).thenReturn(false);
    when(() => feedVm.error).thenReturn(null);
    when(() => feedVm.events).thenReturn([sharedEvent]);
    when(() => feedVm.filteredEvents).thenReturn([sharedEvent]);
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

  Widget buildApp() {
    return MaterialApp(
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
        Routes.recipeDetail: (_) => const Scaffold(body: Text('detail stub')),
      },
      home: Builder(
        builder: (context) => Scaffold(
          body: FeedTab.build(context, feedVm, hasFriends: true),
        ),
      ),
    );
  }

  group('FeedTab post layout', () {
    testWidgets('a share is a line: name, action and the title, no grey icon '
        'box and no chevron', (tester) async {
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      expect(find.text(_recipeTitle), findsOneWidget);
      expect(find.byType(CookSnapPhotoCarousel), findsNothing);
      expect(find.byType(ButleryChevron), findsNothing);
    });

    testWidgets('a cooked recipe with photos shows the album above the title', (
      tester,
    ) async {
      final cooked = ActivityEvent(
        id: 'event-2',
        actorId: _ownerUserId,
        actorDisplayName: 'Anna',
        type: ActivityEventType.cooked,
        recipeId: _recipeId,
        recipeTitle: _recipeTitle,
        extraData: const {
          'photoUrls': ['https://example.invalid/a.jpg'],
        },
      );
      when(() => feedVm.events).thenReturn([cooked]);
      when(() => feedVm.filteredEvents).thenReturn([cooked]);
      await tester.pumpWidget(buildApp());
      await tester.pump();

      final album = tester.getTopLeft(find.byType(CookSnapPhotoCarousel));
      final title = tester.getTopLeft(find.text(_recipeTitle));
      expect(title.dy, greaterThan(album.dy));
    });
  });

  group('FeedTab actor initials', () {
    testWidgets('actors with the same initials get different avatars', (
      tester,
    ) async {
      final events = [
        for (final entry in {'e-a': 'Maria A', 'e-b': 'Mikael A'}.entries)
          ActivityEvent(
            id: entry.key,
            actorId: entry.key,
            actorDisplayName: entry.value,
            type: ActivityEventType.shared,
            recipeId: _recipeId,
            recipeTitle: _recipeTitle,
          ),
      ];
      when(() => feedVm.events).thenReturn(events);
      when(() => feedVm.filteredEvents).thenReturn(events);

      await tester.pumpWidget(buildApp());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Ma'), findsOneWidget);
      expect(find.text('Mi'), findsOneWidget);
      expect(find.text('MA'), findsNothing);
    });
  });

  group('FeedTab next page', () {
    testWidgets('a failed page shows a retry and does not fetch again alone', (
      tester,
    ) async {
      when(() => feedVm.hasMore).thenReturn(true);
      when(
        () => feedVm.loadMoreError,
      ).thenReturn('Fler händelser kunde inte hämtas.');
      when(() => feedVm.loadMore()).thenAnswer((_) async {});

      await tester.pumpWidget(buildApp());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      verifyNever(() => feedVm.loadMore());
      final retry = find.text('Försök igen');
      // The filter chips are a second, horizontal Scrollable.
      await tester.scrollUntilVisible(
        retry,
        200,
        scrollable: find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axis == Axis.vertical,
            )
            .first,
      );
      await tester.tap(retry);
      await tester.pump();

      verify(() => feedVm.loadMore()).called(1);
    });
  });

  group('FeedTab refresh failure with events on screen', () {
    testWidgets('the list stays and the error shows above it with a retry', (
      tester,
    ) async {
      when(() => feedVm.error).thenReturn('Flödet kunde inte uppdateras.');
      when(() => feedVm.refresh()).thenAnswer((_) async {});

      await tester.pumpWidget(buildApp());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byType(InlineError), findsOneWidget);
      expect(find.text('Flödet kunde inte uppdateras.'), findsOneWidget);
      expect(find.text(AppLocalizationsSv().feedFilterAll), findsOneWidget);
    });
  });

  group('FeedTab filter with no match', () {
    testWidgets('the chips stay so the filter can be changed back', (
      tester,
    ) async {
      when(() => feedVm.filteredEvents).thenReturn(const []);
      when(() => feedVm.filter).thenReturn(ActivityEventType.shared);

      await tester.pumpWidget(buildApp());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      final sv = AppLocalizationsSv();
      expect(find.text(sv.feedFilterNoMatch), findsOneWidget);
      expect(find.text(sv.feedFilterAll), findsOneWidget);
      expect(find.text(sv.feedFilterCooked), findsOneWidget);
    });
  });

  group('FeedTab actor initials under a filter', () {
    testWidgets('a filtered-out namesake still counts as a collision', (
      tester,
    ) async {
      ActivityEvent by(String id, String name) => ActivityEvent(
        id: id,
        actorId: id,
        actorDisplayName: name,
        type: ActivityEventType.shared,
        recipeId: _recipeId,
        recipeTitle: _recipeTitle,
      );
      final maria = by('e-a', 'Maria A');
      when(() => feedVm.events).thenReturn([maria, by('e-b', 'Mikael A')]);
      when(() => feedVm.filteredEvents).thenReturn([maria]);

      await tester.pumpWidget(buildApp());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Ma'), findsOneWidget);
      expect(find.text('MA'), findsNothing);
    });
  });

  group('FeedTab recipe tap — Task 5 navigation', () {
    testWidgets(
      'fetchFriendRecipe returns recipe → pushes recipeDetail with readOnly:true',
      (tester) async {
        // Proves: tapping a recipe row in the feed calls fetchFriendRecipe with
        // the event's actorId+recipeId; on success it navigates to recipeDetail
        // with readOnly:true so the friend can view (not edit) the recipe.
        when(
          () => recipeService.fetchFriendRecipe(
            ownerId: _ownerUserId,
            recipeId: _recipeId,
          ),
        ).thenAnswer((_) async => friendRecipe);

        await tester.pumpWidget(buildApp());
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        // Tap the recipe preview row.
        final recipeTile = find.text(_recipeTitle);
        expect(
          recipeTile,
          findsOneWidget,
          reason: 'Recipe title must appear in the feed',
        );
        await tester.tap(recipeTile);
        // Wait for the async _navigateToRecipe to complete.
        await tester.pumpAndSettle();

        // Capture the route that was pushed.
        final captured = verify(
          () => navObserver.didPush(captureAny(), any()),
        ).captured;
        expect(
          captured,
          isNotEmpty,
          reason: 'Navigator should have pushed a route',
        );

        final pushedRoute = captured.last as Route<dynamic>;
        final args = pushedRoute.settings.arguments as Map<String, dynamic>?;
        expect(args, isNotNull, reason: 'Route arguments must be a map');
        expect(
          args!['readOnly'],
          isTrue,
          reason: 'readOnly must be true for a friend recipe',
        );
        expect(
          args['recipe'],
          equals(friendRecipe),
          reason: 'The friend recipe must be passed as the route argument',
        );
      },
    );

    testWidgets(
      'own recipe (ownerId == currentUserId) → pushes recipeDetail with readOnly:false',
      (tester) async {
        // Proves: when the current user taps their own activity in the feed,
        // the recipe must open in edit mode (readOnly:false) so their
        // edit/favorite/delete actions remain visible — not locked read-only.
        final ownRecipe = RecipeFactory.build(
          id: _recipeId,
          title: _recipeTitle,
          createdBy: _currentUserId,
        );
        final ownEvent = ActivityEvent(
          id: 'event-own',
          actorId: _currentUserId, // current user's own activity
          actorDisplayName: 'Mig',
          type: ActivityEventType.cooked,
          recipeId: _recipeId,
          recipeTitle: _recipeTitle,
        );

        when(() => feedVm.events).thenReturn([ownEvent]);
        when(() => feedVm.filteredEvents).thenReturn([ownEvent]);

        when(
          () => recipeService.fetchFriendRecipe(
            ownerId: _currentUserId,
            recipeId: _recipeId,
          ),
        ).thenAnswer((_) async => ownRecipe);

        await tester.pumpWidget(buildApp());
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        final recipeTile = find.text(_recipeTitle);
        expect(
          recipeTile,
          findsOneWidget,
          reason: 'Own recipe title must appear in feed',
        );
        await tester.tap(recipeTile);
        await tester.pumpAndSettle();

        final captured = verify(
          () => navObserver.didPush(captureAny(), any()),
        ).captured;
        expect(
          captured,
          isNotEmpty,
          reason: 'Navigator should have pushed a route',
        );

        final pushedRoute = captured.last as Route<dynamic>;
        final args = pushedRoute.settings.arguments as Map<String, dynamic>?;
        expect(args, isNotNull, reason: 'Route arguments must be a map');
        expect(
          args!['readOnly'],
          isFalse,
          reason:
              'readOnly must be false when the recipe belongs to current user',
        );
        expect(args['recipe'], equals(ownRecipe));
      },
    );

    testWidgets(
      'fetchFriendRecipe returns null → shows request dialog; confirm calls requestRecipeShare and shows success snackbar',
      (tester) async {
        // Proves: when the recipe isn't shared yet, tapping it opens a dialog
        // asking the user if they want to request it. Confirming calls
        // requestRecipeShare and shows the feedRecipeRequestSent success snackbar.
        when(
          () => recipeService.fetchFriendRecipe(
            ownerId: _ownerUserId,
            recipeId: _recipeId,
          ),
        ).thenAnswer((_) async => null);

        when(
          () => shareRequestModule.requestRecipeShare(
            ownerId: _ownerUserId,
            recipeId: _recipeId,
            recipeTitle: _recipeTitle,
          ),
        ).thenAnswer((_) async => true);

        await tester.pumpWidget(buildApp());
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        final recipeTile = find.text(_recipeTitle);
        expect(recipeTile, findsOneWidget);
        await tester.tap(recipeTile);
        await tester.pumpAndSettle();

        // Dialog should appear with the body text including the actor's name.
        expect(
          find.textContaining('Anna'),
          findsWidgets,
          reason: 'Dialog body must include the actor display name',
        );
        expect(
          find.byType(AlertDialog),
          findsOneWidget,
          reason: 'AlertDialog must be shown when recipe is unavailable',
        );

        // Tap the confirm button.
        final confirmButton = find.text('Be om receptet');
        // The button text appears in both title and action; tap the last one
        // (actions row).
        await tester.tap(confirmButton.last);
        await tester.pumpAndSettle();

        // requestRecipeShare must have been called exactly once.
        verify(
          () => shareRequestModule.requestRecipeShare(
            ownerId: _ownerUserId,
            recipeId: _recipeId,
            recipeTitle: _recipeTitle,
          ),
        ).called(1);

        // Success snackbar must appear.
        expect(
          find.byType(SnackBar),
          findsOneWidget,
          reason: 'Success SnackBar must appear after request is sent',
        );
      },
    );
  });

  group('FeedTab recipe tap with a copy already received (BUT-2660)', () {
    CollectionReference<Map<String, dynamic>> shares() =>
        firestore.collection('shared_content');

    Future<void> receive(String id, {int day = 20, String title = 'Kopian'}) =>
        shares()
            .doc(id)
            .set(
              sentCopyRow(
                  sender: _ownerUserId,
                  recipient: _currentUserId,
                  title: title,
                )
                ..['originalRecipeId'] = _recipeId
                ..['sharedAt'] = Timestamp.fromDate(
                  DateTime.utc(2026, 12, day),
                ),
            );

    setUp(() {
      invitationsOn = true;
      when(
        () => recipeService.fetchFriendRecipe(
          ownerId: any(named: 'ownerId'),
          recipeId: any(named: 'recipeId'),
        ),
      ).thenAnswer((_) async => null);
    });

    /// The arguments the recipe page was opened with, or null when it was not.
    Future<Map<String, dynamic>?> tapRecipe(WidgetTester tester) async {
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();
      await tester.tap(find.text(_recipeTitle));
      await tester.pumpAndSettle();
      final pushed = verify(
        () => navObserver.didPush(captureAny(), any()),
      ).captured.cast<Route<dynamic>>();
      return pushed
              .where((r) => r.settings.name == Routes.recipeDetail)
              .singleOrNull
              ?.settings
              .arguments
          as Map<String, dynamic>?;
    }

    testWidgets('opens the newest copy instead of asking again', (
      tester,
    ) async {
      await receive('rc_new', day: 22, title: 'Nyast');
      await receive('rc_old', day: 21, title: 'Äldre');

      final args = await tapRecipe(tester);

      expect((args!['recipe'] as Recipe).title, 'Nyast');
      expect(args['receivedCopy'], isNotNull);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('opens the own recipe once the copy is saved', (tester) async {
      await receive('rc_1');
      await shares()
          .doc('rc_1')
          .collection('engagements')
          .doc(_currentUserId)
          .set({
            'userId': _currentUserId,
            'action': 'import',
            'targetId': 'mine',
            'timestamp': Timestamp.fromDate(DateTime.utc(2026, 12, 23)),
          });
      final mine = RecipeFactory.build(id: 'mine', createdBy: _currentUserId);
      when(
        () => recipeService.fetchFriendRecipe(
          ownerId: _currentUserId,
          recipeId: 'mine',
        ),
      ).thenAnswer((_) async => mine);

      final args = await tapRecipe(tester);

      expect(args!['recipe'], same(mine));
      expect(args.containsKey('receivedCopy'), isFalse);
    });

    testWidgets('a recipe the reader can open is opened, not the copy', (
      tester,
    ) async {
      await receive('rc_1');
      when(
        () => recipeService.fetchFriendRecipe(
          ownerId: _ownerUserId,
          recipeId: _recipeId,
        ),
      ).thenAnswer((_) async => friendRecipe);

      expect((await tapRecipe(tester))!['recipe'], friendRecipe);
    });

    testWidgets('asks when the copy is gone or a block holds it', (
      tester,
    ) async {
      await receive('rc_1');
      await shares().doc('rc_1').update({'sharedToUserIds': <String>[]});

      expect(await tapRecipe(tester), isNull);
      expect(find.byType(AlertDialog), findsOneWidget);
    });

    testWidgets('asks as before while invitations are off', (tester) async {
      invitationsOn = false;
      await receive('rc_1');

      expect(await tapRecipe(tester), isNull);
      expect(find.byType(AlertDialog), findsOneWidget);
    });
  });
}
