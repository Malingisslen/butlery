/// BUT-2660: the server's limits and the send failures of the share sheet.
library;

import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/services/unified/friends/friends_service_roles.dart';
import 'package:butlery/services/unified/modules/social_recipe/recipe_copy_sender.dart';
import 'package:butlery/viewmodels/recipe_share_viewmodel.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../test_support/base_unit_test.dart';
import '../../test_support/recipe_share_harness.dart';

void main() {
  late ShareHarness h;
  late RecipeShareViewModel viewModel;

  setUpAll(() async => BaseUnitTest.setupUnit());

  setUp(() async {
    h = ShareHarness();
    await h.setUp();
    h.friends.setFriendsState(
      isInitialized: true,
      friends: [
        for (var i = 0; i <= kMaxFriendsPerInvite; i++)
          ShareHarness.person('f$i', 'Vän $i'),
      ],
    );
    viewModel = RecipeShareViewModel(
      recipe: ShareHarness.ownRecipe(),
      friends: production.ServiceLocator.get<FriendsReader>(),
      session: production.ServiceLocator.get<FriendsSession>(),
      recipes: h.recipes,
      copies: h.copies,
      isOnline: () => h.offline.isOnline,
    );
  });

  tearDown(() async {
    viewModel.dispose();
    await TestServiceLocator.reset();
  });

  test('one friend too many cannot be invited, but can get a copy', () async {
    for (var i = 0; i < kMaxFriendsPerInvite; i++) {
      viewModel.toggleFriend('f$i');
    }
    expect(viewModel.canSend, isTrue);

    viewModel.toggleFriend('f$kMaxFriendsPerInvite');
    expect(viewModel.canSend, isFalse);
    expect(await viewModel.invite(''), (null, null));
    expect(h.recipes.sends, isEmpty);

    viewModel.choose(RecipeShareChoice.copy);
    expect(viewModel.canSend, isTrue);
  });

  test('a send that fails says whether it was the network, and can be '
      'tried again', () async {
    viewModel.toggleFriend('f0');
    for (final (refusal, failure) in [
      (
        FirebaseException(plugin: 'x', code: 'unavailable'),
        RecipeInviteFailure.offline,
      ),
      (StateError('off'), RecipeInviteFailure.failed),
    ]) {
      h.recipes.refusal = refusal;

      expect(await viewModel.invite(''), (null, failure));
      expect(viewModel.canSend, isTrue);
    }
  });

  test('someone no longer a friend is not counted or sent to', () async {
    viewModel
      ..toggleFriend('f0')
      ..toggleFriend('f1');
    h.friends.setFriendsState(
      isInitialized: true,
      friends: [ShareHarness.person('f1', 'Vän 1')],
    );

    expect(viewModel.pickedCount, 1);
    await viewModel.invite('');
    expect(h.recipes.sends.single.userIds, ['f1']);

    h.friends.setFriendsState(isInitialized: true, friends: []);
    expect(viewModel.canSend, isFalse);
  });

  test('the limits are the ones the server enforces', () {
    int server(String file, String name) => int.parse(
      RegExp(
        'const $name = (\\d+);',
      ).firstMatch(File('functions/src/$file').readAsStringSync())!.group(1)!,
    );
    const send = 'social/recipe-recipients.ts';

    expect(kMaxGroupsPerInvite, server(send, 'MAX_GROUPS_PER_CALL'));
    expect(kMaxInviteMessageLength, server(send, 'MAX_MESSAGE_LENGTH'));
    expect(
      kMaxFriendsPerInvite,
      server('recipes/recipe-invitation-store.ts', 'MAX_INVITED_PER_RECIPE'),
    );
    expect(RecipeCopySender.maxFriendsPerCall, kMaxFriendsPerInvite);
    expect(RecipeCopySender.maxGroupsPerCall, kMaxGroupsPerInvite);
  });
}
