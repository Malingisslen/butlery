/// BUT-2660: "Delat med" reads, errors and take back.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/providers/application_provider.dart' as production;

import 'package:butlery/models/recipe/sent_recipe_invitations.dart';
import 'package:butlery/services/unified/friends/friends_service_roles.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/sent_recipe_invitations_viewmodel.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../test_support/base_unit_test.dart';
import '../../test_support/recipe_share_harness.dart';

class _Profiles extends Mock implements ProfileDirectory {}

void main() {
  late ShareHarness h;
  late SentRecipeInvitationsViewModel viewModel;

  const row = SentInviteRow(kind: SentInviteKind.waiting, id: 'bob');
  const sent = SentRecipeInvitations(
    accepted: [AcceptedRecipeInvitee(userId: 'bob')],
  );

  setUpAll(() async => BaseUnitTest.setupUnit());

  setUp(() async {
    h = ShareHarness();
    await h.setUp();
    viewModel = SentRecipeInvitationsViewModel(
      recipeId: 'r1',
      recipes: h.recipes,
      isOnline: () => h.offline.isOnline,
      connectivity: h.offline,
    );
  });

  tearDown(() async {
    viewModel.dispose();
    await TestServiceLocator.reset();
  });

  test('offline, nothing is taken back', () async {
    h.offline.setOnline(false);

    expect(await viewModel.takeBack(row), isFalse);
    expect(h.recipes.withdrawn, isEmpty);
  });

  test('a retry that answers clears the error', () {
    h.recipes.fail();
    expect(viewModel.unreadable, isTrue);

    viewModel.retry();
    h.recipes.deliver(sent);

    expect(viewModel.unreadable, isFalse);
    expect(viewModel.rows.single.id, 'bob');
  });

  SentRecipeInvitationsViewModel withPeople(_Profiles profiles) {
    final people = SentRecipeInvitationsViewModel(
      recipeId: 'r1',
      recipes: h.recipes,
      friends: production.ServiceLocator.get<FriendsReader>(),
      profiles: profiles,
    );
    addTearDown(people.dispose);
    return people;
  }

  test('a retry asks again for a name that did not come', () async {
    final profiles = _Profiles();
    var calls = 0;
    when(() => profiles.getUserProfile('bob')).thenAnswer((_) async {
      if (calls++ == 0) throw Exception('no');
      return ShareHarness.person('bob', 'Bob Ek');
    });
    final people = withPeople(profiles);
    h.recipes.deliver(sent);
    await pumpEventQueue();
    expect(people.rows.single.name, isNull);

    people.retry();
    h.recipes.deliver(sent);
    await pumpEventQueue();

    expect(people.rows.single.name, 'Bob Ek');
  });

  test('a blocked person is neither looked up nor named', () async {
    h.friends.setFriendsState(isInitialized: true, blockedUsers: {'bob'});
    final profiles = _Profiles();
    final people = withPeople(profiles);
    h.recipes.deliver(sent);
    await pumpEventQueue();

    expect(people.rows.single.name, isNull);
    verifyNever(() => profiles.getUserProfile(any()));
  });

  test('losing the network turns an empty answer unreadable', () {
    h.recipes.deliver(const SentRecipeInvitations());
    var notified = 0;
    viewModel.addListener(() => notified++);
    expect(viewModel.unreadable, isFalse);

    h.offline.setOnline(false);

    expect(viewModel.unreadable, isTrue);
    expect(notified, 1);
  });
}
