/// Unit tests for [NotificationDeepLinkRouter] (BUT-641).
///
/// Verifies that each known route maps to the expected navigator action,
/// and that missing/unknown routes default to home + log analytics so push
/// CTR can be measured even on edge cases.
///
/// Recipe-bearing routes (`/recipe`, `/comment_thread`) resolve the id to a
/// full [Recipe] before navigating — the recipeDetail route requires a
/// Recipe object, not an id string (the pre-release-audit B2 fix). The fetch
/// is injected as a test seam so these tests never touch Firebase.
library;

import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/services/unified/modules/social_recipe/opened_copy.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/router/recipe_detail_route_args.dart';
import 'package:butlery/models/menu/weekly_menu_launch.dart';
import 'package:butlery/models/social/decision_detail_args.dart';
import 'package:butlery/models/social/moderation_outcome.dart';
import 'package:butlery/models/account/user_consent.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/social_request.dart';
import 'package:butlery/repositories/interfaces/analytics_repository.dart';
import 'package:butlery/services/account/consent_service.dart';
import 'package:butlery/services/analytics_service.dart';
import 'package:butlery/services/notifications/notification_deep_link_router.dart';
import 'package:butlery/services/notifications/notification_types.dart';

import '../../../test_support/sent_recipe_copy.dart';
import '../../../infrastructure/factories/recipe_factory.dart';

class _FakeAnalyticsRepository extends Fake implements AnalyticsRepository {
  final List<_LoggedEvent> events = <_LoggedEvent>[];

  @override
  Future<void> logEvent({
    required String name,
    Map<String, Object>? parameters,
  }) async {
    events.add(_LoggedEvent(name, parameters));
  }

  @override
  Future<void> setUserProperty({
    required String name,
    required String? value,
  }) async {}
}

class _LoggedEvent {
  _LoggedEvent(this.name, this.parameters);
  final String name;
  final Map<String, Object>? parameters;
}

/// Recording NavigatorState that captures the routes pushed by the router.
/// We override only the methods the router actually calls — letting the
/// rest fall through to the real implementation would require a fully
/// constructed widget tree, which is overkill for a routing-table test.
///
/// `Mock` (rather than `Fake`) is used because `NavigatorState` mixes in
/// `Diagnosticable` whose `toString({DiagnosticLevel minLevel})` signature
/// is incompatible with `Fake`'s noSuchMethod-backed default — a
/// compile-time error mocktail's Mock doesn't trigger.
class _RecordingNavigator extends Mock implements NavigatorState {
  final List<_NavCall> calls = <_NavCall>[];

  // NavigatorState mixes in Diagnosticable, whose toString takes a named
  // `minLevel` argument. Mock's default 0-arg toString doesn't satisfy
  // that interface — declare a matching override here.
  @override
  String toString({DiagnosticLevel minLevel = DiagnosticLevel.info}) =>
      '_RecordingNavigator';

  // The router guards navigation with `navigator.mounted` after the async
  // recipe fetch. A live navigator is the default for these routing tests.
  @override
  bool get mounted => true;

  @override
  Future<T?> pushNamed<T extends Object?>(
    String routeName, {
    Object? arguments,
  }) {
    calls.add(_NavCall.push(routeName, arguments));
    return Future<T?>.value(null);
  }

  @override
  Future<T?> pushNamedAndRemoveUntil<T extends Object?>(
    String newRouteName,
    RoutePredicate predicate, {
    Object? arguments,
  }) {
    calls.add(_NavCall.pushAndRemoveUntil(newRouteName, arguments));
    return Future<T?>.value(null);
  }

  // Home is reached by unwinding to the first route, which is `/` here.
  @override
  void popUntil(RoutePredicate predicate) {
    if (predicate(_FirstHomeRoute())) {
      calls.add(_NavCall._('returnHome', Routes.home, null));
    }
  }
}

class _FirstHomeRoute extends Route<void> {
  _FirstHomeRoute() : super(settings: const RouteSettings(name: Routes.home));

  @override
  bool get isFirst => true;
}

class _NavCall {
  _NavCall._(this.kind, this.route, this.arguments);
  factory _NavCall.push(String r, Object? a) => _NavCall._('push', r, a);
  factory _NavCall.pushAndRemoveUntil(String r, Object? a) =>
      _NavCall._('pushAndRemoveUntil', r, a);

  final String kind;
  final String route;
  final Object? arguments;
}

void main() {
  group('NotificationDeepLinkRouter', () {
    late _RecordingNavigator nav;
    late _FakeAnalyticsRepository analyticsRepo;
    late AnalyticsService analytics;
    late NotificationDeepLinkRouter router;
    late List<String> fetchedIds;
    // Reassignable per-test so a test can force a null (recipe not accessible)
    // result. Defaults to resolving any id to a stub Recipe.
    late Future<Recipe?> Function(String id) fetchRecipe;
    late List<String> askedShareRequests;
    late String? signedIn;
    late Future<SocialRequest?> Function(String recipeId) fetchShareRequest;

    /// Drains the microtask queue enough for the fire-and-forget async
    /// navigation (`unawaited(_openRecipe...)`) to run: one turn for the
    /// recipe fetch, one for the subsequent pushNamed.
    Future<void> drain() async {
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
    }

    setUpAll(() {
      registerFallbackValue(ConsentPurpose.analytics);
    });

    setUp(() {
      nav = _RecordingNavigator();
      analyticsRepo = _FakeAnalyticsRepository();
      analytics = AnalyticsService(
        repository: analyticsRepo,
        winbackAttribution: () => throw StateError('no win-back in this test'),
      );
      fetchedIds = <String>[];
      fetchRecipe = (id) async {
        fetchedIds.add(id);
        return RecipeFactory.build(id: id);
      };
      askedShareRequests = <String>[];
      signedIn = 'user-a';
      fetchShareRequest = (id) async {
        askedShareRequests.add(id);
        return null;
      };
      // Without a consent service the AnalyticsService check-fails-closed
      // and would suppress every event. The router test doesn't care about
      // GDPR — wire a permissive stub so we can observe events directly
      // through the repo.
      final consent = _AlwaysGrantedConsent();
      when(() => consent.hasConsent(any())).thenAnswer((_) async => true);
      analytics.setConsentService(consent);
      router = NotificationDeepLinkRouter(
        navigatorResolver: () => nav,
        analyticsResolver: () => analytics,
        currentUserId: () => signedIn,
        fetchRecipe: (id) => fetchRecipe(id),
        fetchShareRequest: (id) => fetchShareRequest(id),
      );
    });

    test('recipe route resolves id and pushes recipe detail', () async {
      router.handle('/recipe', {'id': 'abc123', 'notificationType': 'share'});
      await drain();

      expect(fetchedIds, <String>['abc123']);
      expect(nav.calls, hasLength(1));
      expect(nav.calls.single.kind, 'push');
      expect(nav.calls.single.route, Routes.recipeDetail);
      final args = nav.calls.single.arguments as Map<String, dynamic>;
      expect((args['recipe'] as Recipe).id, 'abc123');
      expect(args['scrollToComments'], isFalse);

      final event = analyticsRepo.events.firstWhere(
        (e) => e.name == 'notification_opened',
      );
      expect(event.parameters?['route'], '/recipe');
      expect(event.parameters?['notificationType'], 'share');
    });

    test(
      'comment_thread route opens recipe with scrollToComments arg',
      () async {
        router.handle('/comment_thread', {
          'id': 'r1',
          'notificationType': 'comment',
        });
        await drain();

        expect(nav.calls.single.route, Routes.recipeDetail);
        final args = nav.calls.single.arguments as Map<String, dynamic>;
        expect((args['recipe'] as Recipe).id, 'r1');
        expect(args['scrollToComments'], isTrue);
      },
    );

    test(
      'recipe route falls back to home when recipe is not accessible',
      () async {
        // `read` is user-scoped → returns null for a recipe the current user
        // can't see (e.g. a stale notification about a friend's recipe). Must
        // land on home, never the "page not found" error route.
        fetchRecipe = (id) async => null;

        router.handle('/recipe', {'id': 'gone', 'notificationType': 'share'});
        await drain();

        expect(nav.calls.single.kind, 'returnHome');
        expect(nav.calls.single.route, Routes.home);
      },
    );

    group('a copy somebody sent (BUT-2660)', () {
      const tapped = {'id': 'rc_1', 'notificationType': 'recipe_shared'};
      final asked = <String>[];
      OpenedCopy? opened;

      setUp(() {
        asked.clear();
        opened = null;
        router = NotificationDeepLinkRouter(
          navigatorResolver: () => nav,
          analyticsResolver: () => analytics,
          currentUserId: () => signedIn,
          fetchRecipe: (id) => fetchRecipe(id),
          fetchShareRequest: (id) => fetchShareRequest(id),
          fetchSentCopy: (id) async {
            asked.add(id);
            return opened;
          },
        );
      });

      Map<String, dynamic> args() =>
          nav.calls.single.arguments! as Map<String, dynamic>;

      test('opens the copy, without looking for a recipe', () async {
        final shared = sentCopy();
        opened = OpenedCopy(shared.sentCopy!, received: shared);
        router.handle('/recipe', tapped);
        await drain();
        expect(nav.calls.single.route, Routes.recipeDetail);
        expect(args()['receivedCopy'], same(shared));
        expect(fetchedIds, isEmpty);
      });

      test('opens the recipe it became when it is already saved', () async {
        opened = OpenedCopy(RecipeFactory.build(id: 'mine'));
        router.handle('/recipe', tapped);
        await drain();
        expect((args()['recipe'] as Recipe).id, 'mine');
        expect(args().containsKey('receivedCopy'), isFalse);
      });

      test('a notice about an older share opens its recipe', () async {
        router.handle('/recipe', tapped);
        await drain();
        expect(fetchedIds, ['rc_1']);
        expect((args()['recipe'] as Recipe).id, 'rc_1');
      });

      test('no other notice asks for a copy', () async {
        router.handle('/recipe', {'id': 'r1', 'notificationType': 'share'});
        router.handle('/comment_thread', {
          'id': 'r1',
          'notificationType': 'recipe_comment',
        });
        await drain();
        expect(asked, isEmpty);
      });
    });

    group('a request to share a recipe', () {
      const tapped = {'id': 'r1', 'notificationType': 'recipe_share_request'};
      final request = SocialRequest(
        id: 'req-1',
        type: SocialRequestType.recipeShareRequest,
        fromUserId: 'anna',
        toUserId: 'me',
        recipeId: 'r1',
      );
      Map<String, dynamic> openedWith() {
        expect(nav.calls.single.route, Routes.recipeDetail);
        return nav.calls.single.arguments! as Map<String, dynamic>;
      }

      test('is the type the app sends the notice under', () {
        expect(
          tapped['notificationType'],
          NotificationPayloadType.recipeShareRequest,
        );
      });

      test('opens the recipe with the request on it', () async {
        fetchShareRequest = (id) async {
          askedShareRequests.add(id);
          return request;
        };

        router.handle('/recipe', tapped);
        await drain();

        expect(askedShareRequests, ['r1']);
        final args = decodeRecipeDetailRouteArgs(openedWith());
        expect(args.recipe?.id, 'r1');
        expect(args.shareRequest, same(request));
      });

      test('that is already answered opens the recipe alone', () async {
        router.handle('/recipe', tapped);
        await drain();

        expect(openedWith().containsKey('shareRequest'), isFalse);
      });

      test('that cannot be read opens the recipe alone', () async {
        for (final fail in <Future<SocialRequest?> Function(String)>[
          (_) async => throw Exception('permission-denied'),
          (_) => throw StateError('not signed in'),
        ]) {
          nav.calls.clear();
          fetchShareRequest = fail;

          router.handle('/recipe', tapped);
          await drain();

          expect(openedWith().containsKey('shareRequest'), isFalse);
        }
      });

      test('that never answers holds the recipe back three seconds', () {
        fakeAsync((async) {
          fetchShareRequest = (_) => Completer<SocialRequest?>().future;

          router.handle('/recipe', tapped);
          async.elapse(const Duration(milliseconds: 2900));
          expect(nav.calls, isEmpty);

          async.elapse(const Duration(milliseconds: 200));
          expect(openedWith().containsKey('shareRequest'), isFalse);
        });
      });

      test('is looked up while the recipe is still being read', () async {
        fetchRecipe = (_) => Completer<Recipe?>().future;

        router.handle('/recipe', tapped);
        await drain();

        expect(askedShareRequests, ['r1']);
      });

      test('for a recipe that is gone goes home without waiting', () async {
        fetchRecipe = (_) async => null;
        fetchShareRequest = (_) => Completer<SocialRequest?>().future;

        router.handle('/recipe', tapped);
        await drain();

        expect(nav.calls.single.kind, 'returnHome');
      });

      test('is not looked for from any other notice', () async {
        for (final type in ['recipe_shared', 'rating_notice', null]) {
          router.handle('/recipe', {'id': 'r1', 'notificationType': type});
        }
        router.handle('/comment_thread', {
          'id': 'r1',
          'notificationType': 'comment_posted',
        });
        await drain();

        expect(nav.calls, hasLength(4));
        expect(askedShareRequests, isEmpty);
      });
    });

    test('recipe route falls back to home when fetch throws', () async {
      fetchRecipe = (id) async => throw Exception('network down');

      router.handle('/recipe', {'id': 'x', 'notificationType': 'share'});
      await drain();

      expect(nav.calls.single.route, Routes.home);
    });

    test('friend_request route opens friend requests inbox', () async {
      router.handle('/friend_request', {
        'id': null,
        'notificationType': 'friend_request',
      });
      await drain();

      expect(nav.calls.single.route, Routes.friendRequests);
    });

    test('cooking_session route falls back to home (no live sender)', () async {
      // `targetId` is a cooking-session id, not a recipeId, and no Cloud
      // Function emits this route yet — it must land on home, not the error
      // screen, until a real session→recipe resolver exists.
      router.handle('/cooking_session', {
        'id': 'sess42',
        'notificationType': 'cooking',
      });
      await drain();

      expect(nav.calls.single.kind, 'returnHome');
      expect(nav.calls.single.route, Routes.home);
    });

    test('menu_voting route opens realtime menu', () async {
      router.handle('/menu_voting', {'id': null, 'notificationType': 'menu'});
      await drain();

      expect(nav.calls.single.route, Routes.realtimeMenu);
    });

    test('my_reports with a report id opens the reporter decision', () async {
      router.handle('/my_reports', {
        'id': 'rep1',
        'notificationType': 'moderation_decision',
      });
      await drain();

      final call = nav.calls.single;
      expect(call.route, Routes.decisionDetail);
      final args = call.arguments! as DecisionDetailArgs;
      expect(args.role, AppealRole.reporter);
      expect(args.reportId, 'rep1');
    });

    test(
      'my_content_decisions with a report id opens the owner decision',
      () async {
        router.handle('/my_content_decisions', {
          'id': 'rep2',
          'notificationType': 'moderation_decision',
        });
        await drain();

        final args = nav.calls.single.arguments! as DecisionDetailArgs;
        expect(nav.calls.single.route, Routes.decisionDetail);
        expect(args.role, AppealRole.owner);
        expect(args.reportId, 'rep2');
      },
    );

    test(
      'the decision routes fall back to their lists without an id',
      () async {
        router.handle('/my_reports', {'id': null, 'notificationType': 'x'});
        router.handle('/my_content_decisions', {
          'id': '',
          'notificationType': 'x',
        });
        await drain();

        expect(nav.calls.map((c) => c.route), [
          Routes.myReports,
          Routes.myContentDecisions,
        ]);
      },
    );

    test('the decision routes are in the allowlist', () {
      expect(
        NotificationRoutes.all,
        containsAll(['/my_reports', '/my_content_decisions']),
      );
    });

    test('conversation route opens the chat it names', () async {
      router.handle('/conversation', {
        'id': 'conv-1',
        'notificationType': 'new_message',
      });
      await drain();

      expect(nav.calls.single.route, Routes.chat);
      expect(nav.calls.single.arguments, 'conv-1');
    });

    test('friends route opens the friends list', () async {
      router.handle('/friends', {
        'id': '',
        'notificationType': 'friend_request_accepted',
      });
      await drain();

      expect(nav.calls.single.route, Routes.friends);
    });

    test('group route opens the group it names', () async {
      router.handle('/group', {'id': 'grp-1'});
      await drain();

      expect(nav.calls.single.route, Routes.groupDetail);
      expect(nav.calls.single.arguments, 'grp-1');
    });

    test('conversation and group without an id land on home', () async {
      router.handle('/conversation', {'id': '', 'notificationType': 'x'});
      router.handle('/group', {'id': null, 'notificationType': 'x'});
      await drain();

      expect(nav.calls.map((c) => c.route), [Routes.home, Routes.home]);
      expect(nav.calls.map((c) => c.kind).toSet(), {'returnHome'});
    });

    test('home route lands on home', () async {
      router.handle('/home', {'id': '', 'notificationType': 'digest'});
      await drain();

      expect(nav.calls.single.kind, 'returnHome');
      expect(nav.calls.single.route, Routes.home);
    });

    test('winback route lands on home (back to the first route)', () async {
      router.handle('/winback', {'id': null, 'notificationType': 'winback'});
      await drain();

      expect(nav.calls.single.kind, 'returnHome');
      expect(nav.calls.single.route, Routes.home);
    });

    test(
      'missing route defaults to home and logs missing-route event',
      () async {
        // Legacy in-flight notification payload — no `route` field.
        router.handle(null, {'id': null, 'notificationType': null});
        await drain();

        expect(nav.calls.single.route, Routes.home);
        expect(nav.calls.single.kind, 'returnHome');
        final names = analyticsRepo.events.map((e) => e.name).toList();
        expect(names, contains('notification_payload_missing_route'));
        expect(names, isNot(contains('notification_opened')));
      },
    );

    test('empty-string route defaults to home + missing-route event', () async {
      // NotificationService normalizes a null route to '' before forwarding;
      // the router must treat empty the same as null.
      router.handle('', {'id': null, 'notificationType': null});
      await drain();

      expect(nav.calls.single.route, Routes.home);
      final names = analyticsRepo.events.map((e) => e.name).toList();
      expect(names, contains('notification_payload_missing_route'));
    });

    test(
      'unknown route defaults to home and logs unknown-route event',
      () async {
        // Defends against client-server drift: a Cloud Functions sender
        // could ship a new route string before the client knows about it.
        router.handle('/unsupported_route_v9', {
          'id': 'x',
          'notificationType': 'rogue',
        });
        await drain();

        expect(nav.calls.single.route, Routes.home);
        final names = analyticsRepo.events.map((e) => e.name).toList();
        expect(names, contains('notification_payload_unknown_route'));
        final unknown = analyticsRepo.events.firstWhere(
          (e) => e.name == 'notification_payload_unknown_route',
        );
        expect(unknown.parameters?['route'], '/unsupported_route_v9');
      },
    );

    test('a local planning payload opens the week menu on that week with the '
        'wishes sheet asked for', () async {
      router.handle('local:planning:2026-12-21', <String, String?>{});
      await drain();

      expect(nav.calls, hasLength(1));
      expect(nav.calls.single.kind, 'push');
      expect(nav.calls.single.route, Routes.weeklyMenu);
      final launch = nav.calls.single.arguments as WeeklyMenuLaunch;
      expect(launch.weekStart, DateTime(2026, 12, 21));
      expect(launch.openWishes, isTrue);
      expect(fetchedIds, isEmpty);
      final opened = analyticsRepo.events.firstWhere(
        (e) => e.name == 'notification_opened',
      );
      expect(opened.parameters?['route'], 'local:planning');
    });

    test('a reminder scheduled for the signed-in account opens as usual, and '
        'the account id stays out of the analytics', () async {
      router.handle('local:planning:2026-12-21|user-a', <String, String?>{});
      router.handle('local:thaw:2026-12-21|user-a', <String, String?>{});
      router.handle('local:unknown|user-a', <String, String?>{});
      await drain();

      expect(nav.calls.map((c) => c.route), [
        Routes.weeklyMenu,
        Routes.home,
        Routes.home,
      ]);
      expect(
        (nav.calls.first.arguments as WeeklyMenuLaunch).weekStart,
        DateTime(2026, 12, 21),
      );
      expect(
        analyticsRepo.events.map((e) => '${e.parameters}').join(),
        isNot(contains('user-a')),
      );
    });

    test('a reminder for another account, or with nobody signed in, opens '
        'nothing', () async {
      for (final now in ['user-b', null]) {
        signedIn = now;
        router.handle('local:planning:2026-12-21|user-a', <String, String?>{});
        router.handle('local:thaw:2026-12-21|user-a', <String, String?>{});
      }
      await drain();

      expect(nav.calls, isEmpty);
      expect(analyticsRepo.events, isEmpty);
    });

    test('a local payload this build does not know goes home', () async {
      for (final payload in [
        'local:something:else',
        'local:planning:not-a-date',
        'local:planning:2026-12-22',
      ]) {
        nav.calls.clear();
        router.handle(payload, <String, String?>{});
        await drain();

        expect(nav.calls.single.route, Routes.home, reason: payload);
      }
      expect(
        analyticsRepo.events.map((e) => e.name),
        contains('notification_payload_unknown_route'),
      );
    });

    test('local routes stay out of the server route contract', () {
      expect(
        NotificationRoutes.all.any((r) => r.startsWith('local:')),
        isFalse,
      );
    });

    test('does not crash when navigator is null', () async {
      // Push notification can fire before the navigator has been built
      // (very early app start). Analytics still goes out so CTR isn't
      // dropped, but no navigation can happen.
      final routerNoNav = NotificationDeepLinkRouter(
        navigatorResolver: () => null,
        analyticsResolver: () => analytics,
        currentUserId: () => signedIn,
        fetchRecipe: (id) => fetchRecipe(id),
        fetchShareRequest: (id) => fetchShareRequest(id),
      );
      // Should not throw.
      routerNoNav.handle('/recipe', {'id': 'abc', 'notificationType': 'x'});
      await drain();

      expect(nav.calls, isEmpty);
      // The event was still logged.
      final names = analyticsRepo.events.map((e) => e.name).toList();
      expect(names, contains('notification_opened'));
    });

    test('recipe route with null/empty target id falls back to home', () async {
      // Without a recipe id there's nothing to resolve — never reaches fetch.
      router.handle('/recipe', {'id': null, 'notificationType': 'share'});
      await drain();

      expect(nav.calls.single.route, Routes.home);
      expect(fetchedIds, isEmpty);
    });

    test('does not crash on null analytics', () async {
      final routerNoAnalytics = NotificationDeepLinkRouter(
        navigatorResolver: () => nav,
        analyticsResolver: () => null,
        currentUserId: () => signedIn,
        fetchRecipe: (id) => fetchRecipe(id),
        fetchShareRequest: (id) => fetchShareRequest(id),
      );
      // Should not throw.
      routerNoAnalytics.handle(null, const <String, String?>{});
      await drain();

      expect(nav.calls.single.route, Routes.home);
    });

    // -----------------------------------------------------------------
    // Security-review C1 follow-up: server-side open-event recording.
    // The recordOpened seam is fire-and-forget — assert on call shape
    // (correct fields), conditional invocation (skipped without id),
    // and failure-tolerance (navigation proceeds even on rejection).
    // -----------------------------------------------------------------

    test('records server-side open event with id, type, and route', () async {
      final calls = <_RecordedOpen>[];
      Future<void> seam({
        required String notificationId,
        required String notificationType,
        String? route,
      }) async {
        calls.add(_RecordedOpen(notificationId, notificationType, route));
      }

      final routerWithSeam = NotificationDeepLinkRouter(
        navigatorResolver: () => nav,
        analyticsResolver: () => analytics,
        currentUserId: () => signedIn,
        recordOpened: seam,
        fetchRecipe: (id) => fetchRecipe(id),
        fetchShareRequest: (id) => fetchShareRequest(id),
      );

      routerWithSeam.handle('/recipe', const {
        'id': 'recipe-1',
        'notificationId': 'msg-abc',
        'notificationType': 'recipe_shared',
      });
      await drain();

      expect(calls, hasLength(1));
      expect(calls.single.notificationId, 'msg-abc');
      expect(calls.single.notificationType, 'recipe_shared');
      expect(calls.single.route, '/recipe');
      // Navigation still happened.
      expect(nav.calls.single.route, Routes.recipeDetail);
    });

    test(
      'skips server-side recording when notificationId is missing',
      () async {
        final calls = <_RecordedOpen>[];
        Future<void> seam({
          required String notificationId,
          required String notificationType,
          String? route,
        }) async {
          calls.add(_RecordedOpen(notificationId, notificationType, route));
        }

        final routerWithSeam = NotificationDeepLinkRouter(
          navigatorResolver: () => nav,
          analyticsResolver: () => analytics,
          currentUserId: () => signedIn,
          recordOpened: seam,
          fetchRecipe: (id) => fetchRecipe(id),
          fetchShareRequest: (id) => fetchShareRequest(id),
        );

        // No `notificationId` key — server-side dedup requires one,
        // so we must NOT call the recorder at all.
        routerWithSeam.handle('/recipe', const {
          'id': 'recipe-1',
          'notificationType': 'recipe_shared',
        });
        await drain();

        expect(calls, isEmpty);
        // Navigation still happened — analytics path unaffected.
        expect(nav.calls.single.route, Routes.recipeDetail);
      },
    );

    test('navigates even when recordOpened throws', () async {
      // Simulates a rejected Future from the callable — the kind of
      // failure mode FirebaseFunctionsException(code: "unavailable")
      // produces in production. Without the call-site try/catch this
      // would emit an unhandled-async-error to the test zone and the
      // test would fail with a "test completed with errors" warning.
      Future<void> failingSeam({
        required String notificationId,
        required String notificationType,
        String? route,
      }) {
        return Future<void>.error(
          Exception('FirebaseFunctionsException(code: "unavailable")'),
        );
      }

      final routerWithSeam = NotificationDeepLinkRouter(
        navigatorResolver: () => nav,
        analyticsResolver: () => analytics,
        currentUserId: () => signedIn,
        recordOpened: failingSeam,
        fetchRecipe: (id) => fetchRecipe(id),
        fetchShareRequest: (id) => fetchShareRequest(id),
      );

      routerWithSeam.handle('/recipe', const {
        'id': 'recipe-1',
        'notificationId': 'msg-abc',
        'notificationType': 'recipe_shared',
      });
      // Navigation is async now (after the recipe fetch) — drain first.
      await drain();
      expect(nav.calls.single.route, Routes.recipeDetail);
    });
  });
}

/// Record-shape capture for the recordOpened seam tests.
class _RecordedOpen {
  _RecordedOpen(this.notificationId, this.notificationType, this.route);
  final String notificationId;
  final String notificationType;
  final String? route;
}

/// Minimal consent stub that always grants — keeps AnalyticsService from
/// silently dropping the events under test.
class _AlwaysGrantedConsent extends Mock implements ConsentService {}
