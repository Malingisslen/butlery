// BUT-2660: what the share sheet and "Delat med" are tested against.

import 'dart:async';

import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/di/service_roles_registration.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/models/friend_category.dart';
import 'package:butlery/models/recipe/sent_recipe_invitations.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/invited_recipe_repository.dart';
import 'package:butlery/services/feature_flags/recipe_invitations_gate.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/unified/friends/friends_service_roles.dart';
import 'package:butlery/services/unified/unified_friends_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/viewmodels/universal_share_dialog_viewmodel.dart';

import '../infrastructure/di/test_service_locator.dart';
import '../infrastructure/factories/user_profile_factory.dart';
import '../infrastructure/mocks/production_mocks.dart';
import '../widget/views/sync/fake_sync_queue_source.dart';
import 'invited_recipes.dart';

const ownerUid = 'malin';

class ShareRecipes extends MockUnifiedRecipeService {
  final List<
    ({
      List<String> userIds,
      List<RecipeInviteGroup> groups,
      String? message,
    })
  >
  sends = [];
  SendRecipeInvitationsResult answer = const SendRecipeInvitationsResult();
  Object? refusal;

  /// Keeps a send or a withdrawal running until completed.
  Completer<void>? hold;

  final List<StreamController<SentRecipeInvitations>> _watched = [];
  int get watched => _watched.length;
  int get listening => _watched.where((s) => s.hasListener).length;
  void deliver(SentRecipeInvitations sent) => _watched.last.add(sent);
  void fail() => _watched.last.addError(Exception('no'));

  final List<String> withdrawn = [];

  @override
  Stream<SentRecipeInvitations> watchSentInvitations(String recipeId) {
    final stream = StreamController<SentRecipeInvitations>(sync: true);
    _watched.add(stream);
    return stream.stream;
  }

  @override
  Future<SendRecipeInvitationsResult> sendRecipeInvitations({
    required String recipeId,
    List<String> userIds = const [],
    List<RecipeInviteGroup> groups = const [],
    String? message,
  }) async {
    await hold?.future;
    if (refusal case final refusal?) throw refusal;
    sends.add((userIds: userIds, groups: groups, message: message));
    return answer;
  }

  @override
  Future<void> withdrawRecipeInvitation({
    required String recipeId,
    required String userId,
  }) async {
    await hold?.future;
    if (refusal case final refusal?) throw refusal;
    withdrawn.add('user $userId');
  }

  @override
  Future<void> withdrawRecipeGroupInvitation({
    required String recipeId,
    required String groupId,
  }) async {
    if (refusal case final refusal?) throw refusal;
    withdrawn.add('group $groupId');
  }
}

class CopyShares extends Mock implements UniversalShareDialogViewModel {}

class ShareHarness {
  late final ShareRecipes recipes;
  late final MockUnifiedFriendsService friends;
  late final CopyShares copies;
  late final FakeOfflineService offline;
  bool on = true;

  static UserProfile person(String uid, String name) =>
      UserProfileFactory.build(uid: uid, displayName: name);

  static FriendCategory group(
    String id,
    String name, {
    int members = 5,
    String ownerId = ownerUid,
  }) => FriendCategory(
    id: id,
    ownerId: ownerId,
    name: name,
    friendUserIds: [for (var i = 0; i < members; i++) 'm$i'],
  );

  Future<void> setUp() async {
    await TestServiceLocator.initialize();
    production.ServiceLocator.initialize(DIContainer());
    recipes = ShareRecipes();
    friends = MockUnifiedFriendsService();
    copies = CopyShares();
    offline = FakeOfflineService();
    when(() => copies.isSharing).thenReturn(false);
    when(() => copies.errorMessage).thenReturn(null);
    TestServiceLocator.registerMock<RecipeInvitationsGate>(
      invitationsGate(() => on),
    );
    TestServiceLocator.registerMock<UnifiedRecipeService>(recipes);
    TestServiceLocator.registerMock<UniversalShareDialogViewModel>(copies);
    TestServiceLocator.registerMock<OfflineService>(offline);
    TestServiceLocator.registerMock<UnifiedFriendsService>(friends);
    if (!GetIt.instance.isRegistered<FriendsReader>()) {
      registerFriendsServiceRoles(GetIt.instance);
    }
    final permissions = FakePermissionService()
      ..setPermissionState(currentUserId: ownerUid);
    TestServiceLocator.registerMock<PermissionService>(permissions);
  }

  static Recipe ownRecipe({String createdBy = ownerUid}) => Recipe(
    type: RecipeType.personal,
    core: RecipeCore(
      id: 'r1',
      title: 'Krämig svamppasta med timjan',
      description: '',
      ingredients: const [],
      instructions: const [],
      mealType: 'Middag',
      createdBy: createdBy,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    ),
  );
}
