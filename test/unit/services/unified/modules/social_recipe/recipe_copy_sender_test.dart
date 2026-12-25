// BUT-2660: "Dela en kopia", from the coordinator down to the server call.

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/friend_category.dart';
import 'package:butlery/models/permissions/resource_permission.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/shared_recipe.dart';
import 'package:butlery/repositories/firebase/firebase_shared_recipe_repository.dart';
import 'package:butlery/repositories/firebase/shared_content/received_copy_lookup.dart';
import 'package:butlery/repositories/interfaces/invited_recipe_repository.dart';
import 'package:butlery/services/unified/modules/social_recipe/recipe_copy_sender.dart';
import 'package:butlery/services/unified/modules/social_recipe/social_recipe_coordinator.dart';

import '../../../../../infrastructure/factories/recipe_factory.dart';
import '../../../../../infrastructure/mocks/production_mocks.dart';
import '../../../../../test_support/base_unit_test.dart';
import '../../../../../test_support/invited_recipes.dart';
import '../../../../../test_support/sent_recipe_copy.dart';

class _SharedRecipes extends Mock implements FirebaseSharedRecipeRepository {}

class _Lookup extends Mock implements ReceivedCopyLookup {}

typedef _Call = ({List<String> userIds, List<String> groups, String? message});

class _Server extends Fake implements InvitedRecipeRepository {
  final List<_Call> calls = [];
  RecipeCopiesResult answer = const RecipeCopiesResult(people: 1);
  Object? refusal;

  @override
  Future<RecipeCopiesResult> shareCopies({
    required String recipeId,
    List<String> userIds = const [],
    List<RecipeInviteGroup> groups = const [],
    String? message,
  }) async {
    if (refusal case final refusal?) throw refusal;
    calls.add((
      userIds: userIds,
      groups: [for (final g in groups) '${g.ownerId}/${g.groupId}'],
      message: message,
    ));
    return answer;
  }
}

void main() {
  late _Server server;
  late Recipe recipe;
  late bool on;
  late List<Recipe> saved;
  late _SharedRecipes sharedRecipes;

  setUpAll(BaseUnitTest.setupUnit);

  setUp(() {
    server = _Server();
    recipe = RecipeFactory.build(id: 'r1', createdBy: 'malin');
    on = true;
    saved = [];
    sharedRecipes = _SharedRecipes();
  });

  RecipeCopySender sender() => RecipeCopySender(
    gate: invitationsGate(() => on),
    repository: () => server,
    getRecipe: (id) async => id == 'r1' ? recipe : null,
    findFriendGroup: (id) => id == 'gone'
        ? null
        : FriendCategory(
            id: id,
            ownerId: 'eva',
            name: id,
            friendUserIds: const ['anna'],
          ),
    currentUserId: () => 'malin',
  );

  SocialRecipeCoordinator coordinator() => SocialRecipeCoordinator(
    getCacheHelper: FakeJsonCacheHelper.new,
    getCurrentUserId: () => 'malin',
    getCurrentUserDisplayName: () => 'Malin',
    setError: (_) {},
    notifyListeners: () {},
    getRecipe: (_) async => recipe,
    saveRecipe: (r) async {
      saved.add(r);
      return false;
    },
    serviceAdapter: MockRecipeServiceAdapter(),
    sharedRecipeRepository: sharedRecipes,
    findFriendGroup: (id) => FriendCategory(
      id: id,
      ownerId: 'eva',
      name: id,
      friendUserIds: const ['anna'],
    ),
    filterShareRecipients: (ids) async => ids,
    copySender: sender(),
  );

  group('copies already received', () {
    late _Lookup lookup;

    setUp(() {
      lookup = _Lookup();
      when(() => sharedRecipes.receivedCopies).thenReturn(lookup);
      when(
        () => lookup.find(ownerId: 'anna', recipeId: 'r9'),
      ).thenAnswer((_) async => [sentCopy()]);
    });

    test('are read only while copies are on, and never for an own '
        'recipe', () async {
      final social = coordinator();
      on = false;
      expect(
        await social.receivedCopiesOf(ownerId: 'anna', recipeId: 'r9'),
        isEmpty,
      );
      on = true;
      expect(
        await social.receivedCopiesOf(ownerId: 'malin', recipeId: 'r1'),
        isEmpty,
      );
      verifyNever(() => sharedRecipes.receivedCopies);

      expect(
        await social.receivedCopiesOf(ownerId: 'anna', recipeId: 'r9'),
        hasLength(1),
      );
    });

    test('a refused read counts as none', () async {
      // A failed future, as the real query fails: a synchronous throw would
      // be caught even if the coordinator stopped awaiting the lookup.
      when(() => lookup.find(ownerId: 'anna', recipeId: 'r9')).thenAnswer(
        (_) => Future<List<SharedRecipe>>.error(
          FirebaseException(plugin: 'firestore', code: 'permission-denied'),
        ),
      );

      expect(
        await coordinator().receivedCopiesOf(ownerId: 'anna', recipeId: 'r9'),
        isEmpty,
      );
    });
  });

  group('the sender', () {
    test(
      'names a group by its owner and sends everything in one call',
      () async {
        server.answer = const RecipeCopiesResult(people: 1, groups: {'g1': 3});

        final (sent, failure) = await sender().send(
          recipeId: 'r1',
          friendIds: ['anna'],
          groupIds: ['g1'],
          message: 'Prova',
        );

        expect(failure, isNull);
        expect(sent!.reached, 4);
        expect(server.calls.single.userIds, ['anna']);
        expect(server.calls.single.groups, ['eva/g1']);
        expect(server.calls.single.message, 'Prova');
      },
    );

    test('splits what is over the limits of one call', () async {
      final (sent, _) = await sender().send(
        recipeId: 'r1',
        friendIds: [for (var i = 0; i < 51; i++) 'f$i', 'f0'],
        groupIds: [for (var i = 0; i < 21; i++) 'g$i'],
      );

      expect(server.calls.map((c) => c.userIds.length), [50, 1, 0]);
      expect(server.calls.map((c) => c.groups.length), [10, 10, 1]);
      expect(sent!.people, 3);
    });

    test('says nobody was reached, and never why', () async {
      server.answer = const RecipeCopiesResult(groups: {'g1': 0});
      final (sent, failure) = await sender().send(
        recipeId: 'r1',
        groupIds: ['g1'],
      );
      expect(sent, isNull);
      expect(failure, RecipeCopyFailure.nobody);
    });

    test("nothing is sent of someone else's recipe", () async {
      recipe = RecipeFactory.build(id: 'r1', createdBy: 'eva');
      final (_, failure) = await sender().send(
        recipeId: 'r1',
        friendIds: ['anna'],
      );
      expect(failure, RecipeCopyFailure.notOwn);
      expect(server.calls, isEmpty);
    });

    test('nothing is sent of a recipe with a coarse word', () async {
      recipe = RecipeFactory.build(
        id: 'r1',
        createdBy: 'malin',
        title: 'Fuck',
      );
      final (_, failure) = await sender().send(
        recipeId: 'r1',
        friendIds: ['anna'],
      );
      expect(failure, RecipeCopyFailure.coarseWords);
      expect(server.calls, isEmpty);
    });

    test('a coarse word in what the recipe makes counts too', () async {
      recipe = RecipeFactory.build(
        id: 'r1',
        createdBy: 'malin',
      ).copyWith(portions: null, yieldText: '20 fuck');
      final (_, failure) = await sender().send(
        recipeId: 'r1',
        friendIds: ['anna'],
      );
      expect(failure, RecipeCopyFailure.coarseWords);
      expect(server.calls, isEmpty);
    });

    test('an unknown group stops the whole send', () async {
      final (_, failure) = await sender().send(
        recipeId: 'r1',
        friendIds: ['anna'],
        groupIds: ['gone'],
      );
      expect(failure, RecipeCopyFailure.failed);
      expect(server.calls, isEmpty);
    });

    test('no connection is told apart from a refusal', () async {
      server.refusal = FirebaseException(plugin: 'f', code: 'unavailable');
      expect(
        (await sender().send(recipeId: 'r1', friendIds: ['anna'])).$2,
        RecipeCopyFailure.offline,
      );
      server.refusal = FirebaseException(plugin: 'f', code: 'internal');
      expect(
        (await sender().send(recipeId: 'r1', friendIds: ['anna'])).$2,
        RecipeCopyFailure.failed,
      );
    });
  });

  group('the coordinator', () {
    test('on: every way of sharing sends a copy and the recipe is never '
        'opened to anyone', () async {
      final c = coordinator();
      expect(
        await c.shareRecipeForReading(
          recipeId: 'r1',
          friendIds: ['anna'],
          groupIds: const [],
        ),
        isTrue,
      );
      expect(
        await c.shareRecipeForReading(
          recipeId: 'r1',
          friendIds: const [],
          groupIds: ['g1'],
        ),
        isTrue,
      );
      expect(
        await c.createRecipeInvitation(
          recipeId: 'r1',
          inviteeUserIds: ['anna'],
          allowCollaboration: true,
        ),
        'r1',
      );
      expect(server.calls, hasLength(3));
      expect(saved, isEmpty);
    });

    test('off: shares as before and calls no function', () async {
      on = false;
      final c = coordinator();
      expect(c.copies, isNull);
      await c.shareRecipeForReading(
        recipeId: 'r1',
        friendIds: ['anna'],
        groupIds: const [],
      );
      await c.shareRecipeWithGroups('r1', ['g1'], ResourcePermission.read);
      expect(server.calls, isEmpty);
      expect(saved, hasLength(2));
      expect(saved.first.socialData!.memberPermissions!.keys, contains('anna'));
    });
  });
}
