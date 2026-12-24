/// Intent-driven unit tests for the recipe-share *request* flow, now targeting
/// [RecipeShareRequestModule] directly (BUT read-friend-recipe plan Task 7;
/// extracted from SocialRecipeService in the Task-7 refactor).
///
/// Behaviours pinned:
/// 1. `requestRecipeShare` writes exactly ONE social_requests doc (type
///    recipeShareRequest, pending) AND sends exactly ONE notification to the
///    owner. This is the "ask a friend for a recipe" primitive.
/// 2. A second identical call (same from/owner/recipe) while a request is
///    pending is idempotent: NO second doc write, NO second notification.
///    Without this, a double-tap or re-open spams the owner.
/// 3. `acceptRecipeShareRequest` shares the recipe with the *requester* (by
///    uid) by adding them to the ORIGINAL recipe's memberPermissions (via
///    [SocialRecipeCoordinator.shareRecipeWithUsers]) and flips the request
///    status to accepted. This is the "accept → share" primitive the owner
///    runs. Sharing in place (not creating a new collaborative copy) is what
///    makes the recipe readable to the requester — the read path keys off the
///    original doc.
/// 4. While recipes are shared as copies (BUT-2660), accepting sends the
///    requester a copy and never opens the original. The request is accepted
///    only when the server says the copy reached them.
library;

import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/models/social_request.dart';
import 'package:butlery/models/permissions/resource_permission.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/interfaces/invited_recipe_repository.dart';
import 'package:butlery/services/social/modules/recipe_share_request_module.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/unified/modules/social_recipe/recipe_copy_sender.dart';
import 'package:butlery/services/unified/modules/social_recipe/social_recipe_coordinator.dart';
import 'package:butlery/services/unified/modules/social_recipe/social_recipe_sharing_service.dart'
    show RecipeShareResult;
import 'package:butlery/services/notifications/notification_service.dart';
import 'package:butlery/services/notifications/notification_types.dart';
import 'package:butlery/repositories/firebase/firebase_social_request_repository.dart';

import '../../infrastructure/factories/recipe_factory.dart';
import '../../test_support/invited_recipes.dart';

// -------------------- Fakes --------------------------------------------------

class _FakePermissionService extends Fake implements PermissionService {
  String? _uid;
  void setUserId(String? uid) => _uid = uid;

  @override
  String? get currentUserId => _uid;

  @override
  bool get isAuthenticated => _uid != null;
}

class _FakeUserService extends Fake implements UserService {
  /// The name the user chose and the profile document stores.
  String? profileName = 'Malin';

  /// The Firebase Auth handle — the real name the OAuth provider supplied.
  /// Display-only; BUT-1705 forbids persisting it as attribution.
  String? authHandle = 'Malin Gisslen';

  @override
  String? get profileDisplayName => profileName;

  @override
  String? get currentDisplayName => profileName ?? authHandle;
}

/// Records `createRequest` writes and `updateRequestStatus` calls, and lets a
/// test pre-seed a pending request so the idempotency query short-circuits.
class _FakeSocialRequestRepository extends Fake
    implements FirebaseSocialRequestRepository {
  final List<SocialRequest> created = [];
  final List<(String, Map<String, dynamic>)> statusUpdates = [];
  Object? statusRefusal;

  // When true, `recipeShareRequestExists` reports a pending duplicate.
  bool existingPending = false;

  @override
  Future<bool> recipeShareRequestExists(
    String fromUserId,
    String toUserId,
    String recipeId,
  ) async => existingPending;

  @override
  Future<void> createRequest(SocialRequest request) async {
    created.add(request);
  }

  @override
  Future<void> updateRequestStatus(
    String requestId,
    Map<String, dynamic> data,
  ) async {
    if (statusRefusal case final refusal?) throw refusal;
    statusUpdates.add((requestId, data));
  }
}

/// Mocktail mock of the coordinator that owns the in-place share. The accept
/// flow now goes through [SocialRecipeCoordinator.shareRecipeWithUsers], which
/// adds the requester to the ORIGINAL recipe's memberPermissions.
class _MockSocialRecipeCoordinator extends Mock
    implements SocialRecipeCoordinator {}

/// The server's side of sending copies.
class _CopyServer extends Fake implements InvitedRecipeRepository {
  final List<(String, List<String>, List<RecipeInviteGroup>, String?)> calls =
      [];
  RecipeCopiesResult answer = const RecipeCopiesResult(people: 1);
  Object? refusal;

  @override
  Future<RecipeCopiesResult> shareCopies({
    required String recipeId,
    List<String> userIds = const [],
    List<RecipeInviteGroup> groups = const [],
    String? message,
  }) async {
    calls.add((recipeId, userIds, groups, message));
    if (refusal case final refusal?) throw refusal;
    return answer;
  }
}

/// Spy notification service: counts `sendImmediateNotification` invocations and
/// records the strategy + additionalData so we can assert deterministic content.
class _SpyNotificationService extends Fake implements NotificationService {
  int sendCount = 0;
  final List<List<String>> targets = [];
  final List<NotificationStrategy> strategies = [];
  final List<Map<String, String>> variables = [];
  final List<Map<String, dynamic>?> additionalData = [];

  @override
  Future<void> sendImmediateNotification({
    required List<String> targetUserIds,
    required NotificationStrategy strategy,
    required Map<String, String> variables,
    Map<String, Map<String, String>>? variablesByLocale,
    Map<String, dynamic>? additionalData,
    String? imageUrl,
    List<NotificationAction>? actions,
  }) async {
    sendCount++;
    targets.add(targetUserIds);
    strategies.add(strategy);
    this.variables.add(variables);
    this.additionalData.add(additionalData);
  }
}

/// Always throws when `sendImmediateNotification` is called — used to verify
/// that a notification failure does not fail the overall request operation.
class _ThrowingNotificationService extends Fake implements NotificationService {
  @override
  Future<void> sendImmediateNotification({
    required List<String> targetUserIds,
    required NotificationStrategy strategy,
    required Map<String, String> variables,
    Map<String, Map<String, String>>? variablesByLocale,
    Map<String, dynamic>? additionalData,
    String? imageUrl,
    List<NotificationAction>? actions,
  }) async {
    throw Exception('Simulated notification failure');
  }
}

void main() {
  late _FakePermissionService permission;
  late _FakeUserService userService;
  late _FakeSocialRequestRepository requestRepo;
  late _MockSocialRecipeCoordinator coordinator;
  late _SpyNotificationService notifier;
  late NotificationService? notificationService;
  late RecipeShareRequestModule module;

  setUpAll(() {
    production.ServiceLocator.initialize(DIContainer());
    registerFallbackValue(<String>[]);
    registerFallbackValue(ResourcePermission.viewer);
  });

  setUp(() {
    permission = _FakePermissionService()..setUserId('me-uid');
    userService = _FakeUserService();
    requestRepo = _FakeSocialRequestRepository();
    coordinator = _MockSocialRecipeCoordinator();
    notifier = _SpyNotificationService();

    // Default: the in-place share fully succeeds. Individual tests override.
    when(
      () => coordinator.shareRecipeWithUsers(any(), any(), any()),
    ).thenAnswer((_) async => RecipeShareResult.full);

    notificationService = notifier;

    // The module takes both in its constructor. The locator holds other
    // instances, so a lookup that comes back sends no counted notification
    // and shares through an unstubbed coordinator, and the tests below fail.
    if (GetIt.instance.isRegistered<NotificationService>()) {
      GetIt.instance.unregister<NotificationService>();
    }
    GetIt.instance.registerSingleton<NotificationService>(
      _SpyNotificationService(),
    );

    if (GetIt.instance.isRegistered<SocialRecipeCoordinator>()) {
      GetIt.instance.unregister<SocialRecipeCoordinator>();
    }
    GetIt.instance.registerSingleton<SocialRecipeCoordinator>(
      _MockSocialRecipeCoordinator(),
    );

    module = RecipeShareRequestModule(
      socialRequestRepository: requestRepo,
      permissionService: permission,
      userService: userService,
      getRecipeCoordinator: () => coordinator,
      getNotificationService: () => notificationService,
    );
  });

  tearDown(() {
    if (GetIt.instance.isRegistered<NotificationService>()) {
      GetIt.instance.unregister<NotificationService>();
    }
    if (GetIt.instance.isRegistered<SocialRecipeCoordinator>()) {
      GetIt.instance.unregister<SocialRecipeCoordinator>();
    }
  });

  group('requestRecipeShare', () {
    test('writes one pending request and sends one notification', () async {
      final ok = await module.requestRecipeShare(
        ownerId: 'owner-uid',
        recipeId: 'recipe-1',
        recipeTitle: 'Pannkakor',
      );

      expect(ok, isTrue);

      // One request written, of the right type/status/triple.
      expect(requestRepo.created, hasLength(1));
      final req = requestRepo.created.single;
      expect(req.type, SocialRequestType.recipeShareRequest);
      expect(req.status, SocialRequestStatus.pending);
      expect(req.fromUserId, 'me-uid');
      expect(req.toUserId, 'owner-uid');
      expect(req.recipeId, 'recipe-1');
      expect(req.recipeTitle, 'Pannkakor');
      // Requester display name is stamped so the owner sees who asked.
      expect(req.fromUserName, 'Malin');
      final sv = lookupAppLocalizations(const Locale('sv'));
      final en = lookupAppLocalizations(const Locale('en'));
      final loc = notifier.strategies.single.localization;
      expect(
        loc['body_sv'],
        sv.recipeShareRequestNotifBody('Malin', 'Pannkakor'),
      );
      expect(
        loc['body_en'],
        en.recipeShareRequestNotifBody('Malin', 'Pannkakor'),
      );

      // Exactly one notification, to the owner.
      expect(notifier.sendCount, 1);
      expect(notifier.targets.single, ['owner-uid']);

      // Deep-link payload carries both recipeId and fromUserId so the owner
      // can be routed to the recipe and back to the requester.
      final data = notifier.additionalData.single!;
      expect(data['recipeId'], 'recipe-1');
      expect(data['fromUserId'], 'me-uid');
      // Payload type must be recipeShareRequest, not friendRequest.
      expect(data['type'], NotificationPayloadType.recipeShareRequest);
    });

    // BUT-1705: `fromUserName` is PERSISTED on a document the recipient reads
    // and is forwarded into a push notification. A profile without a chosen
    // name must never fall back to the Auth handle — the
    // OAuth provider's real name is unconsented here and account deletion does
    // not scrub it.
    test(
      'an empty profile name stamps nothing, not the auth handle',
      () async {
        userService.profileName = null;
        userService.authHandle = 'Malin Gisslen';

        final ok = await module.requestRecipeShare(
          ownerId: 'owner-uid',
          recipeId: 'recipe-1',
          recipeTitle: 'Pannkakor',
        );

        expect(ok, isTrue);
        final req = requestRepo.created.single;
        // BUT-1744: nothing is stamped — a label resolved here would be in
        // the sender's language. The field is left out of the document.
        expect(req.fromUserName, isNull);
        expect(req.toFirestore().containsKey('fromUserName'), isFalse);
        expect(
          notifier.additionalData.single!.containsKey('fromUserName'),
          isFalse,
        );
      },
    );

    // BUT-1744: the push text is baked on the sender's device. Each language
    // slot must carry its own language's fallback, whatever the sender's
    // locale is.
    test(
      'a nameless sender gets each push language its own fallback label',
      () async {
        userService.profileName = null;
        AppLocale.updateLocale(const Locale('en'));
        addTearDown(() => AppLocale.updateLocale(const Locale('sv')));

        await module.requestRecipeShare(
          ownerId: 'owner-uid',
          recipeId: 'recipe-1',
          recipeTitle: 'Pannkakor',
        );

        final sv = lookupAppLocalizations(const Locale('sv'));
        final en = lookupAppLocalizations(const Locale('en'));
        final loc = notifier.strategies.single.localization;
        expect(
          loc['body_sv'],
          sv.recipeShareRequestNotifBody(sv.displayUnknownUser, 'Pannkakor'),
        );
        expect(
          loc['body_en'],
          en.recipeShareRequestNotifBody(en.displayUnknownUser, 'Pannkakor'),
        );
        expect(sv.displayUnknownUser, isNot(en.displayUnknownUser));
        expect(
          sv.recipeShareRequestNotifTitle,
          isNot(en.recipeShareRequestNotifTitle),
        );
        expect(loc['title_sv'], sv.recipeShareRequestNotifTitle);
        expect(loc['title_en'], en.recipeShareRequestNotifTitle);
      },
    );

    test('null current user → false, no write, no notification', () async {
      permission.setUserId(null);

      final ok = await module.requestRecipeShare(
        ownerId: 'owner-uid',
        recipeId: 'recipe-1',
        recipeTitle: 'Pannkakor',
      );

      expect(ok, isFalse);
      expect(requestRepo.created, isEmpty);
      expect(notifier.sendCount, 0);
    });

    test(
      'idempotent: second identical call while pending → no 2nd write, no 2nd notification',
      () async {
        // First call lands.
        final first = await module.requestRecipeShare(
          ownerId: 'owner-uid',
          recipeId: 'recipe-1',
          recipeTitle: 'Pannkakor',
        );
        expect(first, isTrue);
        expect(requestRepo.created, hasLength(1));
        expect(notifier.sendCount, 1);

        // Simulate the now-pending request being visible to the dedup query.
        requestRepo.existingPending = true;

        final second = await module.requestRecipeShare(
          ownerId: 'owner-uid',
          recipeId: 'recipe-1',
          recipeTitle: 'Pannkakor',
        );

        // Still "succeeds" (returns true — the request exists), but is a no-op.
        expect(second, isTrue);
        expect(
          requestRepo.created,
          hasLength(1),
          reason: 'no duplicate request doc',
        );
        expect(notifier.sendCount, 1, reason: 'no duplicate notification');
      },
    );

    test(
      'notification failure is non-fatal: returns true and request is persisted',
      () async {
        // Replace the spy with one that throws on send.
        notificationService = _ThrowingNotificationService();

        final ok = await module.requestRecipeShare(
          ownerId: 'owner-uid',
          recipeId: 'recipe-1',
          recipeTitle: 'Pannkakor',
        );

        // The request doc is written even though the notification threw.
        expect(
          ok,
          isTrue,
          reason: 'notification failure must not flip the result',
        );
        expect(
          requestRepo.created,
          hasLength(1),
          reason: 'request persisted before the notification attempt',
        );
      },
    );
  });

  group('acceptRecipeShareRequest', () {
    SocialRequest makeRequest() => SocialRequest.recipeShareRequest(
      fromUserId: 'requester-uid',
      toUserId: 'me-uid',
      recipeId: 'recipe-1',
      recipeTitle: 'Pannkakor',
      fromUserName: 'Alex',
    );

    test(
      'adds requester to the ORIGINAL recipe in place and flips status to accepted',
      () async {
        final req = makeRequest();

        final ok = await module.acceptRecipeShareRequest(req);

        expect(ok, isTrue);

        // In-place share: requester added to the ORIGINAL recipe id as viewer.
        // This is what makes the recipe readable to the requester.
        verify(
          () => coordinator.shareRecipeWithUsers(
            'recipe-1',
            ['requester-uid'],
            ResourcePermission.viewer,
          ),
        ).called(1);

        // Status flipped to accepted for this request id.
        expect(requestRepo.statusUpdates, hasLength(1));
        final update = requestRepo.statusUpdates.single;
        expect(update.$1, req.id);
        expect(update.$2['status'], SocialRequestStatus.accepted.name);
      },
    );

    test('null recipeId → false, no share, no status update', () async {
      final req = SocialRequest(
        id: 'rq-1',
        type: SocialRequestType.recipeShareRequest,
        fromUserId: 'requester-uid',
        toUserId: 'me-uid',
        // recipeId intentionally omitted (null)
      );

      final ok = await module.acceptRecipeShareRequest(req);

      expect(ok, isFalse);
      verifyNever(() => coordinator.shareRecipeWithUsers(any(), any(), any()));
      expect(requestRepo.statusUpdates, isEmpty);
    });

    test(
      'share fails (no access granted) → false, status NOT flipped',
      () async {
        when(
          () => coordinator.shareRecipeWithUsers(any(), any(), any()),
        ).thenAnswer((_) async => RecipeShareResult.failed);
        final req = makeRequest();

        final ok = await module.acceptRecipeShareRequest(req);

        expect(ok, isFalse);
        expect(
          requestRepo.statusUpdates,
          isEmpty,
          reason: 'must not mark accepted when access was never granted',
        );
      },
    );

    test(
      'BUT-1503: partial share (access granted, discovery-doc write failed) → '
      'accepted, status flipped',
      () async {
        // The primary memberPermissions write succeeded (requester can open
        // the recipe) but the secondary shared_recipes doc failed. The request
        // must NOT be left stuck pending forever — access exists.
        when(
          () => coordinator.shareRecipeWithUsers(any(), any(), any()),
        ).thenAnswer((_) async => RecipeShareResult.partial);
        final req = makeRequest();

        final ok = await module.acceptRecipeShareRequest(req);

        expect(ok, isTrue, reason: 'access was granted, so accept succeeds');
        expect(
          requestRepo.statusUpdates,
          hasLength(1),
          reason:
              'BUT-1503: a granted-access partial share must flip to '
              'accepted, not stay pending forever',
        );
        expect(
          requestRepo.statusUpdates.single.$2['status'],
          SocialRequestStatus.accepted.name,
        );
      },
    );

    test('owner guard: non-owner currentUserId → false, no share', () async {
      // Current user is someone other than the request's toUserId ('me-uid').
      permission.setUserId('intruder-uid');
      final req = makeRequest(); // toUserId == 'me-uid'

      final ok = await module.acceptRecipeShareRequest(req);

      expect(
        ok,
        isFalse,
        reason: 'only the recipe owner (toUserId) may accept',
      );
      verifyNever(() => coordinator.shareRecipeWithUsers(any(), any(), any()));
      expect(
        requestRepo.statusUpdates,
        isEmpty,
        reason: 'status must not be flipped for a non-owner',
      );
    });
  });

  group('acceptRecipeShareRequest while recipes are shared as copies', () {
    late _CopyServer server;
    late Recipe recipe;
    late SocialRequest request;

    setUp(() {
      server = _CopyServer();
      recipe = RecipeFactory.build(id: 'recipe-1', createdBy: 'me-uid');
      request = SocialRequest.recipeShareRequest(
        fromUserId: 'requester-uid',
        toUserId: 'me-uid',
        recipeId: 'recipe-1',
        recipeTitle: 'Pannkakor',
        fromUserName: 'Alex',
      );
      final copies = RecipeCopySender(
        gate: invitationsGate(() => true),
        repository: () => server,
        getRecipe: (_) async => recipe,
        findFriendGroup: (_) => null,
        currentUserId: () => 'me-uid',
      );
      when(() => coordinator.copies).thenReturn(copies);
    });

    // Every case: the original is never opened to the requester.
    tearDown(() {
      verifyNever(() => coordinator.shareRecipeWithUsers(any(), any(), any()));
    });

    test('sends the requester a copy and accepts the request', () async {
      expect(await module.acceptRecipeShareRequest(request), isTrue);

      final (recipeId, userIds, groups, message) = server.calls.single;
      expect(recipeId, 'recipe-1');
      expect(userIds, ['requester-uid']);
      expect(groups, isEmpty);
      expect(message, isNull);
      expect(requestRepo.statusUpdates.single.$1, request.id);
      expect(
        requestRepo.statusUpdates.single.$2['status'],
        SocialRequestStatus.accepted.name,
      );
      // The server tells the requester; a second notice from here would be
      // about the same copy.
      expect(notifier.sendCount, 0);
    });

    test('a copy that reached nobody leaves the request unanswered', () async {
      server.answer = const RecipeCopiesResult();

      expect(await module.acceptRecipeShareRequest(request), isFalse);

      expect(server.calls, hasLength(1));
      expect(requestRepo.statusUpdates, isEmpty);
    });

    test('a server that refuses leaves the request unanswered', () async {
      server.refusal = Exception('recipe-invitations-off');

      expect(await module.acceptRecipeShareRequest(request), isFalse);

      expect(server.calls, hasLength(1));
      expect(requestRepo.statusUpdates, isEmpty);
    });

    test("someone else's recipe is not sent", () async {
      recipe = RecipeFactory.build(id: 'recipe-1', createdBy: 'other-uid');

      expect(await module.acceptRecipeShareRequest(request), isFalse);

      expect(server.calls, isEmpty);
      expect(requestRepo.statusUpdates, isEmpty);
    });

    test('a sent copy whose request could not be marked can be tried '
        'again', () async {
      requestRepo.statusRefusal = Exception('offline');
      expect(await module.acceptRecipeShareRequest(request), isFalse);

      requestRepo.statusRefusal = null;
      expect(await module.acceptRecipeShareRequest(request), isTrue);

      expect(server.calls, hasLength(2));
      expect(requestRepo.statusUpdates, hasLength(1));
    });

    test('only the owner can send it', () async {
      permission.setUserId('intruder-uid');

      expect(await module.acceptRecipeShareRequest(request), isFalse);

      expect(server.calls, isEmpty);
      expect(requestRepo.statusUpdates, isEmpty);
    });
  });
}
