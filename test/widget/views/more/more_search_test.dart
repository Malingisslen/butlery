// Mer del 2: the search field on top of Mer finds pages and the settings
// nested behind them, locked rows stay locked for a guest, and clearing the
// field brings the hub back.

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/services/offline/sync_queue_source.dart';
import 'package:butlery/views/more/more_view.dart';
import 'package:butlery/widgets/common/butlery_search_box.dart';
import 'package:butlery/widgets/more/more_search.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../guest/guest_test_support.dart';
import '../sync/fake_sync_queue_source.dart';

final _sv = AppLocalizationsSv();

class _Pushes extends NavigatorObserver {
  final pushed = <String?>[];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushed.add(route.settings.name);
  }
}

void main() {
  setUp(() => SyncQueueSource.debugOverride = FakeSyncQueueSource());

  tearDown(() async {
    SyncQueueSource.debugOverride = null;
    await resetLocator();
  });

  group('filterMoreSearch', () {
    final entries = moreSearchEntries(_sv);

    List<String> ids(String query) => [
      for (final e in filterMoreSearch(entries, query)) e.id,
    ];

    test('an alias finds the setting behind a page', () {
      expect(ids('radera konto'), contains('delete-account'));
      expect(ids('tema'), contains('theme'));
      expect(ids('allergener'), contains('allergens'));
    });

    test('every word has to match, so a longer query only narrows', () {
      expect(ids('radera'), contains('delete-account'));
      expect(ids('radera tema'), isEmpty);
    });

    test('a blank or unknown query matches nothing', () {
      expect(ids('  '), isEmpty);
      expect(ids('qzxv'), isEmpty);
    });

    test('a nested setting names the page it lives on', () {
      final hit = filterMoreSearch(entries, 'tysta').single;
      expect(hit.parent, _sv.settingsNotificationSettings);
      expect(hit.route, Routes.settingsNotifications);
    });
  });

  group('account sheets are found from the search', () {
    final entries = moreSearchEntries(_sv);

    MoreSearchEntry single(String query, String id) => filterMoreSearch(
      entries,
      query,
    ).singleWhere((e) => e.id == id);

    test('e-post finds the email row under Konto & säkerhet', () {
      final hit = single('e-post', 'email');
      expect(hit.route, Routes.settingsAccount);
      expect(hit.parent, _sv.settingsAccountAreaTitle);
    });

    test('byta lösenord finds the password row', () {
      expect(single('byta lösenord', 'password').route, Routes.settingsAccount);
    });

    test('google finds the sign-in methods row', () {
      expect(single('google', 'sign-in-methods').route, Routes.settingsAccount);
    });
  });

  Future<_Pushes> pump(WidgetTester tester, {bool guest = false}) async {
    tester.view.physicalSize = const Size(412, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    registerAuth(FakeAuthService(FakeUser(isAnonymous: guest)));
    final pushes = _Pushes();
    await tester.pumpWidget(guestApp(const MoreView(), observer: pushes));
    await tester.pump();
    return pushes;
  }

  Future<void> search(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(ButlerySearchBox), text);
    await tester.pump();
  }

  testWidgets('typing replaces the hub with the matching rows', (tester) async {
    final pushes = await pump(tester);
    expect(find.byKey(MoreView.rowKey(Routes.notifications)), findsOneWidget);

    await search(tester, 'radera konto');

    expect(find.byKey(MoreView.rowKey(Routes.notifications)), findsNothing);
    final hit = find.byKey(const ValueKey('more-search-delete-account'));
    expect(hit, findsOneWidget);
    expect(
      find.descendant(
        of: hit,
        matching: find.text(_sv.settingsPrivacyAreaTitle),
      ),
      findsOneWidget,
    );

    pushes.pushed.clear();
    await tester.tap(hit);
    await tester.pumpAndSettle();
    expect(pushes.pushed, [Routes.settingsPrivacy]);
  });

  testWidgets('a hit for e-post opens the account page', (tester) async {
    final pushes = await pump(tester);
    await search(tester, 'e-post');

    pushes.pushed.clear();
    await tester.tap(find.byKey(const ValueKey('more-search-email')));
    await tester.pumpAndSettle();

    expect(pushes.pushed, [Routes.settingsAccount]);
  });

  testWidgets('clearing the field brings the hub back', (tester) async {
    await pump(tester);
    await search(tester, 'tema');
    expect(find.byKey(MoreView.rowKey(Routes.notifications)), findsNothing);

    await search(tester, '');

    expect(find.byKey(MoreView.rowKey(Routes.notifications)), findsOneWidget);
  });

  testWidgets('a query with no match says so', (tester) async {
    await pump(tester);
    await search(tester, 'qzxv');
    expect(find.text(_sv.moreSearchNoResults('qzxv')), findsOneWidget);
  });

  testWidgets('a guest finds a locked row and it stays locked', (tester) async {
    final pushes = await pump(tester, guest: true);
    await search(tester, 'meddelanden');

    final hit = find.byKey(const ValueKey('more-search-messages'));
    expect(
      find.descendant(of: hit, matching: find.text(_sv.guestRequiresAccount)),
      findsOneWidget,
    );

    pushes.pushed.clear();
    await tester.tap(hit);
    await tester.pumpAndSettle();
    expect(pushes.pushed.contains(Routes.messages), isFalse);
  });
}
