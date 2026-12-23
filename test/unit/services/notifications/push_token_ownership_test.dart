// A push token belongs to the phone, so one that outlives a sign-out keeps
// delivering the old account's notifications to the next person.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/services/notifications/push_token_ownership.dart';

import '../../../test_support/push_messaging_fake.dart';

const _patience = Duration(milliseconds: 20);

void main() {
  late PushMessagingFake messaging;
  late PushTokenOwnership ownership;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    messaging = PushMessagingFake();
    ownership = PushTokenOwnership(
      messaging: () => messaging,
      serverPushSupported: true,
      patience: _patience,
    );
  });

  Future<String?> owner() async => (await SharedPreferences.getInstance())
      .getString(PushTokenOwnership.ownerKey);

  test('a claim writes the owner down, and the same account claiming again '
      'deletes nothing', () async {
    expect(await ownership.claim('a'), isTrue);
    expect(await owner(), 'a');

    expect(await ownership.claim('a'), isTrue);
    expect(messaging.deleteTokenCalls, 0);
  });

  test(
    'another account gets the phone only after the first token is deleted',
    () async {
      await ownership.claim('a');
      messaging.holdDeleteToken = Completer<void>();
      var answered = false;

      final claim = ownership.claim('b').whenComplete(() => answered = true);
      await pumpEventQueue();
      expect(answered, isFalse);
      expect(await owner(), 'a');

      messaging.holdDeleteToken!.complete();
      expect(await claim, isTrue);
      expect(messaging.deleteTokenCalls, 1);
      expect(await owner(), 'b');
    },
  );

  test('a claim is refused while the old token cannot be deleted, and a later '
      'try succeeds', () async {
    await ownership.claim('a');
    messaging.failDeleteToken = true;

    expect(await ownership.claim('b'), isFalse);
    expect(await ownership.claim('b'), isFalse);
    // The second try must really reach Google, not reuse the failed one.
    expect(messaging.deleteTokenCalls, 2);
    expect(await owner(), 'a');

    messaging.failDeleteToken = false;
    expect(await ownership.settleFor('b'), isTrue);
    expect(await owner(), isNull);
  });

  test('a deletion that never answers refuses everyone, the old owner too, '
      'until it finishes', () async {
    await ownership.claim('a');
    messaging.holdDeleteToken = Completer<void>();

    expect(await ownership.claim('b'), isFalse);
    expect(await ownership.claim('a'), isFalse);
    expect(await ownership.claim('b'), isFalse);
    expect(messaging.deleteTokenCalls, 1);
    expect(await owner(), 'a');

    messaging.holdDeleteToken!.complete();
    await pumpEventQueue();

    expect(await owner(), isNull);
    expect(await ownership.claim('b'), isTrue);
    expect(await owner(), 'b');
  });

  test('settling releases another account\'s token, signed out or not, and '
      'leaves your own', () async {
    await ownership.claim('a');

    expect(await ownership.settleFor('a'), isTrue);
    expect(messaging.deleteTokenCalls, 0);

    expect(await ownership.settleFor(null), isTrue);
    expect(messaging.deleteTokenCalls, 1);
    expect(await owner(), isNull);

    await ownership.claim('a');
    expect(await ownership.settleFor('b'), isTrue);
    expect(messaging.deleteTokenCalls, 2);
    expect(await owner(), isNull);
  });

  test(
    'work left over from a sign-out cannot take the next account\'s token',
    () async {
      await ownership.claim('b');

      expect(await ownership.releaseFor('a'), isTrue);
      expect(messaging.deleteTokenCalls, 0);
      expect(await owner(), 'b');

      expect(await ownership.releaseFor('b'), isTrue);
      expect(await owner(), isNull);
    },
  );

  test('turning push off is finished at the same person\'s next start when '
      'Google could not be reached', () async {
    await ownership.claim('a');
    expect(await ownership.isHeldBy('a'), isTrue);
    messaging.failDeleteToken = true;

    expect(await ownership.revoke(), isFalse);
    expect(await ownership.isHeldBy('a'), isFalse);

    messaging.failDeleteToken = false;
    expect(await ownership.settleFor('a'), isTrue);
    expect(messaging.deleteTokenCalls, 2);
    expect(await owner(), isNull);
  });

  test(
    'a messaging lookup that throws fails the release without throwing',
    () async {
      SharedPreferences.setMockInitialValues({
        PushTokenOwnership.ownerKey: 'a',
      });
      final broken = PushTokenOwnership(
        messaging: () => throw StateError('no Firebase'),
        serverPushSupported: true,
        patience: _patience,
      );

      expect(await broken.settleFor(null), isFalse);
      expect(await broken.claim('b'), isFalse);
      expect(await owner(), 'a');
    },
  );

  test(
    'a build without server push touches neither the mark nor Google',
    () async {
      SharedPreferences.setMockInitialValues({
        PushTokenOwnership.ownerKey: 'a',
      });
      final web = PushTokenOwnership(
        messaging: () => messaging,
        serverPushSupported: false,
      );

      expect(await web.claim('b'), isFalse);
      expect(await web.settleFor(null), isTrue);
      expect(await web.releaseFor('a'), isTrue);
      expect(await web.release(), isTrue);
      expect(messaging.deleteTokenCalls, 0);
      expect(await owner(), 'a');
    },
  );
}
