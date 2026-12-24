/// Which request a tap on "X wants to see your recipe" is about, and under
/// what name it is shown (BUT-2662).
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/models/social_request.dart';
import 'package:butlery/services/notifications/tapped_share_request.dart';

void main() {
  final now = DateTime.utc(2026, 12, 24, 12);

  SocialRequest ask(String from, {int daysAgo = 0, String? storedName}) =>
      SocialRequest(
        id: 'req-$from',
        type: SocialRequestType.recipeShareRequest,
        fromUserId: from,
        toUserId: 'me',
        recipeId: 'r1',
        recipeTitle: 'Lasagne',
        fromUserName: storedName,
        sentAt: now.subtract(Duration(days: daysAgo)),
      );

  Future<(SocialRequest?, List<String>)> find(
    List<SocialRequest> pending, {
    Set<String> blocked = const {},
    Map<String, String> names = const {'anna': 'Anna', 'bo': 'Bo'},
  }) async {
    final lookedUp = <String>[];
    final found = await withClock(
      Clock.fixed(now),
      () => findTappedShareRequest(
        'r1',
        pendingFor: (id) async => id == 'r1' ? pending : const [],
        isBlocked: blocked.contains,
        nameOf: (uid) async {
          lookedUp.add(uid);
          return names[uid];
        },
      ),
    );
    return (found, lookedUp);
  }

  test('takes the first one, and reads one name only', () async {
    final (found, lookedUp) = await find([ask('anna'), ask('bo', daysAgo: 1)]);

    expect(found?.id, 'req-anna');
    expect(found?.fromUserId, 'anna');
    expect(found?.toUserId, 'me');
    expect(found?.recipeId, 'r1');
    expect(found?.isRecipeShareRequest, isTrue);
    expect(found?.isPending, isTrue);
    expect(lookedUp, ['anna']);
  });

  test('shows the profile name, never the one the sender stored', () async {
    final (found, _) = await find([ask('bo', storedName: 'Anna')]);

    expect(found?.fromUserName, 'Bo');
  });

  test('says unknown when the profile gives no name', () async {
    for (final names in [
      <String, String>{},
      {'bo': '  '},
    ]) {
      final (found, _) = await find([
        ask('bo', storedName: 'Anna'),
      ], names: names);

      expect(found?.fromUserName, AppLocale.current.displayUnknownUser);
    }
  });

  test('passes over a blocked sender', () async {
    final (found, _) = await find(
      [ask('anna'), ask('bo', daysAgo: 1)],
      blocked: {'anna'},
    );

    expect(found?.id, 'req-bo');
  });

  test('offers nothing older than seven days, and nothing when none is '
      'left', () async {
    for (final pending in [
      [ask('anna', daysAgo: 8)],
      <SocialRequest>[],
    ]) {
      final (found, lookedUp) = await find(pending);

      expect(found, isNull);
      expect(lookedUp, isEmpty);
    }
  });
}
