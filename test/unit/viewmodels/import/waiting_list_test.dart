/// BUT-2484: which waiting link the box fetches by itself.
library;

import 'package:butlery/services/import/waiting_links_store.dart';
import 'package:butlery/viewmodels/import/waiting_list.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late WaitingLinksStore store;
  late WaitingList list;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    store = WaitingLinksStore(currentUserId: () => 'alice');
    list = WaitingList(store: store);
  });

  tearDown(() => list.dispose());

  test('a held link is listed and never picked', () async {
    await store.add('https://a.se/held', held: true);
    await store.add('https://b.se/2');

    expect(await list.next(), 'https://b.se/2');
    expect(await list.next(), isNull);
    expect([for (final l in list.links) l.url], hasLength(2));
  });

  test('a link held after it was listed is not picked', () async {
    await store.add('https://a.se/1');
    await list.reload();
    var notified = 0;
    list.addListener(() => notified++);

    await store.add('https://a.se/1', held: true);
    await list.reload();

    expect(await list.next(), isNull);
    expect(list.links.single.held, isTrue);
    expect(notified, greaterThan(0));
  });
}
