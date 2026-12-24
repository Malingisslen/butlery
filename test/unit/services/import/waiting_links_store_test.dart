import 'package:butlery/services/import/waiting_links_store.dart';
import 'package:butlery/services/persistence/auto_save_manager.dart';
import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const aliceKey = '${WaitingLinksStore.keyPrefix}alice';
  const bobKey = '${WaitingLinksStore.keyPrefix}bob';
  const single = WaitingLinksStore.singleLinkKey;
  final singleOwner = AutoSaveManager.ownerKeyFor(single);

  String? signedIn;
  late WaitingLinksStore store;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    signedIn = 'alice';
    store = WaitingLinksStore(currentUserId: () => signedIn);
  });

  Future<List<String>> urls() async => [
    for (final link in await store.load()) link.url,
  ];

  test('keeps the links in the order they were saved, with the time', () async {
    final first = DateTime(2026, 12, 24, 10);
    final second = DateTime(2026, 12, 24, 11);
    await withClock(Clock.fixed(first), () => store.add('https://a.se/1'));
    await withClock(Clock.fixed(second), () => store.add('https://b.se/2'));

    // A new instance reads it from the device.
    final later = WaitingLinksStore(currentUserId: () => signedIn);
    expect(await later.load(), [
      WaitingLink(url: 'https://a.se/1', savedAt: first),
      WaitingLink(url: 'https://b.se/2', savedAt: second),
    ]);
  });

  test('a link already waiting is kept once, in its place', () async {
    await store.add('https://a.se/1');
    await store.add('https://b.se/2');

    expect(await store.add(' HTTPS://A.se/1 '), WaitingLinkAdd.alreadyWaiting);
    expect(await urls(), ['https://a.se/1', 'https://b.se/2']);
  });

  test('two links saved at once are both kept', () async {
    await Future.wait([
      store.add('https://a.se/1'),
      WaitingLinksStore(currentUserId: () => signedIn).add('https://b.se/2'),
    ]);

    expect(await urls(), unorderedEquals(['https://a.se/1', 'https://b.se/2']));
  });

  test('a link without its scheme is saved with https', () async {
    expect(await store.add('ica.se/recept/lax'), WaitingLinkAdd.added);
    expect(await urls(), ['https://ica.se/recept/lax']);
  });

  test('only a web link is saved', () async {
    for (final refused in [
      '',
      '   ',
      'javascript:alert(1)',
      'file:///etc/passwd',
      'intent://a.se#Intent;end',
      'https://',
      '2 dl mjölk',
      'https://a.se/1 500 g mjöl',
      'https://a.se/${'x' * WaitingLinksStore.maxUrlLength}',
    ]) {
      expect(
        await store.add(refused),
        WaitingLinkAdd.notALink,
        reason: refused,
      );
    }
    expect(await store.load(), isEmpty);
  });

  test('a full list refuses the new link and drops no old one', () async {
    for (var i = 0; i < WaitingLinksStore.maxLinks; i++) {
      expect(await store.add('https://a.se/$i'), WaitingLinkAdd.added);
    }

    expect(await store.add('https://b.se/ny'), WaitingLinkAdd.full);
    final kept = await urls();
    expect(kept, hasLength(WaitingLinksStore.maxLinks));
    expect(kept.first, 'https://a.se/0');
  });

  test('remove takes one link and leaves the rest', () async {
    await store.add('https://a.se/1');
    await store.add('https://b.se/2');

    await store.remove('https://a.se/1');
    await store.remove('https://c.se/okänd');

    expect(await urls(), ['https://b.se/2']);
  });

  group('a held link', () {
    test('is read back as held, beside one that is not', () async {
      await store.add('https://a.se/1', held: true);
      await store.add('https://b.se/2');

      final later = WaitingLinksStore(currentUserId: () => signedIn);
      expect([for (final l in await later.load()) l.held], [true, false]);
    });

    test('holding a link already waiting keeps its place and time', () async {
      final saved = DateTime(2026, 12, 1, 10);
      await withClock(Clock.fixed(saved), () => store.add('https://a.se/1'));
      await store.add('https://b.se/2');
      var fired = 0;
      void count() => fired++;
      WaitingLinksStore.changes.addListener(count);
      addTearDown(() => WaitingLinksStore.changes.removeListener(count));

      expect(
        await store.add('https://a.se/1', held: true),
        WaitingLinkAdd.alreadyWaiting,
      );

      final links = await store.load();
      expect(
        links.first,
        WaitingLink(url: 'https://a.se/1', savedAt: saved, held: true),
      );
      expect(links, hasLength(2));
      expect(fired, 1);
    });

    test('adding it again without held releases it, since the user asked for '
        'the import again', () async {
      await store.add('https://a.se/1', held: true);
      await store.add('https://a.se/1');

      expect((await store.load()).single.held, isFalse);
    });

    test('can be held when the list is full', () async {
      for (var i = 0; i < WaitingLinksStore.maxLinks; i++) {
        await store.add('https://a.se/$i');
      }

      await store.add('https://a.se/3', held: true);

      expect((await store.load())[3].held, isTrue);
    });
  });

  group('accounts', () {
    test('another account sees nothing and the left list is deleted', () async {
      await store.add('https://a.se/1');

      signedIn = 'bob';

      expect(await store.load(), isEmpty);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey(aliceKey), isFalse);
    });

    test('with nobody signed in the list is hidden, not deleted', () async {
      await store.add('https://a.se/1');

      signedIn = null;
      expect(await store.load(), isEmpty);
      expect(await store.add('https://b.se/2'), WaitingLinkAdd.notSaved);

      signedIn = 'alice';
      expect(await urls(), ['https://a.se/1']);
    });

    test('a save under way when the account changes is not written to the '
        'one before', () async {
      final slow = WaitingLinksStore(
        currentUserId: () => signedIn,
        preferences: () async {
          final prefs = await SharedPreferences.getInstance();
          signedIn = null;
          return prefs;
        },
      );

      expect(await slow.add('https://a.se/1'), WaitingLinkAdd.notSaved);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys(), isEmpty);
    });
  });

  test('broken rows are skipped and the rest is read', () async {
    SharedPreferences.setMockInitialValues({
      aliceKey: [
        'not json',
        '[]',
        '{"url":"https://a.se/1"}',
        '{"url":"file:///x","savedAt":1}',
        '{"url":"https://b.se/2","savedAt":5}',
      ],
    });

    expect(await store.load(), [
      WaitingLink(
        url: 'https://b.se/2',
        savedAt: DateTime.fromMillisecondsSinceEpoch(5),
      ),
    ]);
  });

  test('storage that fails is reported as not saved, never thrown', () async {
    final broken = WaitingLinksStore(
      currentUserId: () => 'alice',
      preferences: () async => throw StateError('no storage'),
    );

    expect(await broken.add('https://a.se/1'), WaitingLinkAdd.notSaved);
    expect(await broken.load(), isEmpty);
    await broken.remove('https://a.se/1');
  });

  group('the single waiting link from before the list', () {
    test('comes first in its owner\'s list, once', () async {
      SharedPreferences.setMockInitialValues({
        single: 'https://old.se/1',
        singleOwner: 'alice',
      });

      await store.add('https://new.se/2');

      expect(await urls(), ['https://old.se/1', 'https://new.se/2']);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys(), {aliceKey});
      await store.remove('https://old.se/1');
      expect(await urls(), ['https://new.se/2']);
    });

    test('of someone else, or of nobody, is deleted unread', () async {
      for (final owner in ['bob', null]) {
        SharedPreferences.setMockInitialValues({
          single: 'https://old.se/1',
          singleOwner: ?owner,
        });

        expect(await store.load(), isEmpty, reason: '$owner');
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getKeys(), isEmpty, reason: '$owner');
      }
    });

    test('stays while nobody is known to be signed in', () async {
      SharedPreferences.setMockInitialValues({
        single: 'https://old.se/1',
        singleOwner: 'alice',
      });
      signedIn = null;
      expect(await store.load(), isEmpty);

      signedIn = 'alice';
      expect(await urls(), ['https://old.se/1']);
    });
  });

  test('clearAll removes every account\'s list and the single link', () async {
    SharedPreferences.setMockInitialValues({
      aliceKey: ['{"url":"https://a.se/1","savedAt":1}'],
      bobKey: ['{"url":"https://b.se/2","savedAt":1}'],
      single: 'https://old.se/1',
      singleOwner: 'alice',
      'unrelated_setting': 'keep',
    });

    await WaitingLinksStore.clearAll();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), {'unrelated_setting'});
  });

  test('changes fires when a list changed, and not otherwise', () async {
    var fired = 0;
    void count() => fired++;
    WaitingLinksStore.changes.addListener(count);
    addTearDown(() => WaitingLinksStore.changes.removeListener(count));

    await store.add('https://a.se/1');
    expect(fired, 1);
    await store.add('https://a.se/1');
    await store.remove('https://b.se/2');
    await store.load();
    expect(fired, 1);
    await store.remove('https://a.se/1');
    expect(fired, 2);
    await store.add('https://a.se/1');
    await WaitingLinksStore.clearAll();
    expect(fired, 4);
    await WaitingLinksStore.clearAll();
    expect(fired, 4);
  });
}
