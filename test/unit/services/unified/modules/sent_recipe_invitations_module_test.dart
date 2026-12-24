/// "Delat med" for the owner: read once for all recipes, never while the gate
/// is off, and never answered with "nobody" because the read failed.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe/sent_recipe_invitations.dart';
import 'package:butlery/services/unified/modules/sent_recipe_invitations_module.dart';

import '../../../../test_support/invited_recipes.dart';

void main() {
  late FakeInvitedRecipes copies;
  late bool on;
  late SentRecipeInvitationsModule module;

  SentRecipeInvitations to(String userId) => SentRecipeInvitations(
    accepted: [AcceptedRecipeInvitee(userId: userId)],
  );
  List<String> names(SentRecipeInvitations sent) => [
    for (final a in sent.accepted) a.userId,
  ];

  setUp(() {
    copies = FakeInvitedRecipes();
    on = true;
    module = SentRecipeInvitationsModule(
      gate: invitationsGate(() => on),
      repository: () => copies,
    );
    addTearDown(module.stop);
  });

  test('with the gate off nothing is asked for', () async {
    on = false;
    expect((await module.forRecipe('anna', 'r1').first).isEmpty, isTrue);
    expect(copies.askedSent, 0);
  });

  test('with the gate off nothing is sent', () {
    on = false;

    expect(
      () => module.send(recipeId: 'r1', userIds: ['bob'], groups: const []),
      throwsStateError,
    );
    expect(copies.writes, isEmpty);
  });

  test('taking back works with the gate off', () async {
    on = false;

    await module.withdraw(recipeId: 'r1', userId: 'bob');
    await module.withdrawGroup(recipeId: 'r1', groupId: 'g1');

    expect(copies.writes, ['withdraw r1 bob', 'withdrawGroup r1 g1']);
  });

  test('the first recipe opened reads for them all, also after it is '
      'closed', () async {
    final first = module.forRecipe('anna', 'r1').first;
    copies.deliverSent({'r1': to('bob'), 'r2': to('cia')});

    expect(names(await first), ['bob']);
    expect(names(await module.forRecipe('anna', 'r2').first), ['cia']);
    expect((await module.forRecipe('anna', 'r3').first).isEmpty, isTrue);
    expect(copies.askedSent, 1);
    expect(copies.listeningSent, 1);
  });

  test('says nothing before there is an answer', () async {
    final seen = <SentRecipeInvitations>[];
    final sub = module.forRecipe('anna', 'r1').listen(seen.add);
    addTearDown(sub.cancel);
    await pumpEventQueue();

    expect(seen, isEmpty);
  });

  test('an error is passed on, and the next to ask tries again', () async {
    final failed = expectLater(
      module.forRecipe('anna', 'r1'),
      emitsInOrder([emitsError('nej'), emitsDone]),
    );
    copies.failSent('nej');
    await failed;

    final again = module.forRecipe('anna', 'r1').first;
    copies.deliverSent({'r1': to('bob')});
    expect(names(await again), ['bob']);
    expect(copies.askedSent, 2);
  });

  test('another user is never answered with the last one\'s', () async {
    final annas = module.forRecipe('anna', 'r1').first;
    copies.deliverSent({'r1': to('bob')});
    await annas;

    final evas = module.forRecipe('eva', 'r1').first;
    expect(copies.listeningSent, 1);
    copies.deliverSent(const {});
    expect((await evas).isEmpty, isTrue);
  });

  test('what has run out goes though nothing new is read', () {
    final now = DateTime.utc(2026, 12, 23);
    final expiresAt = now.add(const Duration(days: 7));
    final sent = SentRecipeInvitations(
      waiting: [
        WaitingRecipeInvitee(userId: 'bob', sentAt: now, expiresAt: expiresAt),
      ],
      groups: [
        WaitingRecipeGroup(
          groupId: 'g1',
          invitedCount: 3,
          sentAt: now,
          expiresAt: expiresAt,
        ),
      ],
    );

    withClock(Clock.fixed(now), () {
      expect(sent.waiting.single.userId, 'bob');
      expect(sent.groups.single.invitedCount, 3);
    });
    withClock(Clock.fixed(expiresAt), () => expect(sent.isEmpty, isTrue));
  });
}
