// test/widget/common/settings/blocked_users_section_test.dart
//
// BUT-1039: multi-select bulk-unblock on the blocked-users list. "Välj flera"
// enters selection, a tap toggles, cancel exits, and the bulk action opens a
// confirm dialog. Service primitives are unit-tested elsewhere; this guards
// the view wiring.

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/widgets/common/cards/styled_card.dart';
import 'package:butlery/widgets/common/input/butlery_checkbox.dart';
import 'package:butlery/widgets/common/settings/blocked_users_section.dart';
import 'package:butlery/services/unified/unified_friends_service.dart';
import 'package:butlery/core/providers/application_provider.dart'
    as prod_locator;
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../test_support/base_unit_test.dart';

void main() {
  group('BlockedUsersSection — multi-select bulk-unblock (BUT-1039)', () {
    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      await BaseUnitTest.setupUnit();
    });

    const names = {
      'u1': 'Anna Andersson',
      'u2': 'Bo Berg',
      'u3': 'Cia Carlsson',
    };
    late MockFriendsManagementOperations management;

    setUp(() async {
      await TestServiceLocator.initialize();
      // Bridge the production ServiceLocator (the section resolves services via
      // it) to the shared test GetIt.
      prod_locator.ServiceLocator.initialize(DIContainer());

      final friends =
          prod_locator.ServiceLocator.get<UnifiedFriendsService>()
              as MockUnifiedFriendsService;
      friends.setFriendsState(
        management: management = MockFriendsManagementOperations()
          ..setManagementState(blockedUsers: {'u1', 'u2', 'u3'}),
      );
      final users =
          prod_locator.ServiceLocator.get<ProfileDirectory>()
              as MockUserService;
      users.setUserState(
        users: {
          for (final entry in names.entries)
            entry.key: UserProfile(
              uid: entry.key,
              displayName: entry.value,
              email: '${entry.key}@example.com',
              joinedAt: DateTime(2026),
              lastActiveAt: DateTime(2026),
            ),
        },
      );
    });

    tearDown(() async {
      await TestServiceLocator.reset();
      prod_locator.ServiceLocator.reset();
    });

    Future<void> pumpExpanded(WidgetTester tester) async {
      await tester.pumpWidget(
        createLocalizedTestApp(child: const BlockedUsersSection()),
      );
      await tester.pumpAndSettle();
    }

    final enter = find.byKey(const ValueKey('blocked-users-select-enter'));
    final cancel = find.byKey(
      const ValueKey('blocked-users-selection-cancel'),
    );
    final bulk = find.byKey(const ValueKey('blocked-users-selection-count'));

    Future<void> startSelecting(WidgetTester tester, String first) async {
      await tester.tap(enter);
      await tester.pumpAndSettle();
      await tester.tap(find.text(first));
      await tester.pumpAndSettle();
    }

    testWidgets(
      'lists the blocked people as rows, no selection controls open',
      (tester) async {
        await pumpExpanded(tester);

        expect(find.text('Anna Andersson'), findsOneWidget);
        expect(find.text('Bo Berg'), findsOneWidget);
        expect(find.text('Cia Carlsson'), findsOneWidget);
        expect(find.text('u1'), findsNothing);
        // Three person rows plus the "Välj flera" row.
        expect(find.byType(ButleryItemRow), findsNWidgets(3));
        expect(find.byType(ButleryListRow), findsOneWidget);
        expect(enter, findsOneWidget);
        expect(bulk, findsNothing);
        expect(find.byType(StyledCard), findsNothing);
      },
    );

    testWidgets('a row asks before unblocking one person', (tester) async {
      await pumpExpanded(tester);

      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('blocked-user-u1')),
          matching: find.text('Avblockera'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.text('Avbryt'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(management.unblockCalls, isEmpty);
      expect(find.text('Anna Andersson'), findsOneWidget);
    });

    Future<void> unblockAnna(WidgetTester tester) async {
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('blocked-user-u1')),
          matching: find.text('Avblockera'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Avblockera'),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('an unblock that fails says so', (tester) async {
      management.setManagementState(shouldSucceed: false);
      await pumpExpanded(tester);

      await unblockAnna(tester);

      expect(management.unblockCalls, ['u1']);
      expect(
        find.textContaining('Kunde inte avblockera användare'),
        findsOneWidget,
      );
    });

    testWidgets('an unblock that works shows no failure', (tester) async {
      await pumpExpanded(tester);

      await unblockAnna(tester);

      expect(management.unblockCalls, ['u1']);
      expect(
        find.textContaining('Kunde inte avblockera användare'),
        findsNothing,
      );
    });

    testWidgets(
      'Avbryt on the bulk dialog unblocks nobody and keeps the ticks',
      (
        tester,
      ) async {
        await pumpExpanded(tester);
        await startSelecting(tester, 'Anna Andersson');
        await tester.tap(find.text('Bo Berg'));
        await tester.pumpAndSettle();

        await tester.tap(bulk);
        await tester.pumpAndSettle();
        expect(find.text('Vill du avblockera 2 användare?'), findsOneWidget);
        await tester.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text('Avbryt'),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(AlertDialog), findsNothing);
        expect(management.bulkUnblockCalls, isEmpty);
        expect(find.text('2 användare avblockerade'), findsNothing);
        expect(find.text('2 valda'), findsOneWidget);
        expect(find.text('Anna Andersson'), findsOneWidget);
        expect(find.text('Bo Berg'), findsOneWidget);
      },
    );

    // BUT-2169: the list says what a block does to shares, since the blocked
    // person sees their shares disappear too.
    testWidgets('the list explains that shares are hidden, not deleted', (
      tester,
    ) async {
      await pumpExpanded(tester);

      expect(
        find.text(
          'Recept, menyer och inköpslistor ni har skickat till varandra är '
          'dolda för er båda så länge blockeringen gäller. Inget raderas.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('Välj flera starts at zero; a tap ticks a row, Avbryt leaves', (
      tester,
    ) async {
      await pumpExpanded(tester);

      await tester.tap(enter);
      await tester.pumpAndSettle();
      expect(find.text('0 valda'), findsOneWidget);
      expect(enter, findsNothing);
      expect(
        find.byWidgetPredicate(
          (w) => w is ButleryCheckboxMark && !w.checked,
        ),
        findsNWidgets(3),
      );

      await tester.tap(find.text('Bo Berg'));
      await tester.pumpAndSettle();
      expect(
        find.byWidgetPredicate(
          (w) => w is ButleryCheckboxMark && w.checked,
        ),
        findsOneWidget,
      );
      expect(find.text('1 vald'), findsOneWidget);

      await tester.tap(cancel);
      await tester.pumpAndSettle();
      expect(
        find.byWidgetPredicate(
          (w) => w is ButleryCheckboxMark && w.checked,
        ),
        findsNothing,
      );
      expect(enter, findsOneWidget);
    });

    testWidgets('taking the last tick off leaves selection mode', (
      tester,
    ) async {
      await pumpExpanded(tester);
      await startSelecting(tester, 'Anna Andersson');

      await tester.tap(find.text('Anna Andersson'));
      await tester.pumpAndSettle();

      expect(bulk, findsNothing);
      expect(enter, findsOneWidget);
    });

    testWidgets('with nothing ticked there is no unblock row to press', (
      tester,
    ) async {
      await pumpExpanded(tester);
      await tester.tap(enter);
      await tester.pumpAndSettle();

      expect(bulk, findsNothing);
    });

    testWidgets('a screen reader hears which people are ticked', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpExpanded(tester);
      await startSelecting(tester, 'Anna Andersson');

      SemanticsNode row(String id) =>
          tester.getSemantics(find.byKey(ValueKey('blocked-user-$id')));
      expect(row('u1'), isSemantics(isChecked: true));
      expect(row('u2'), isSemantics(isChecked: false));
      handle.dispose();
    });

    testWidgets('bulk-unblock opens the bulk confirmation dialog', (
      tester,
    ) async {
      await pumpExpanded(tester);
      await startSelecting(tester, 'Anna Andersson');

      await tester.tap(bulk);
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      // The message carries the count, so a per-person dialog cannot pass.
      expect(find.text('Vill du avblockera 1 användare?'), findsOneWidget);
    });

    testWidgets('confirming bulk-unblock shows the count snackbar and exits', (
      tester,
    ) async {
      await pumpExpanded(tester);
      await startSelecting(tester, 'Anna Andersson');
      await tester.tap(find.text('Bo Berg'));
      await tester.pumpAndSettle();

      await tester.tap(bulk);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Avblockera'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('2 användare avblockerade'), findsOneWidget);
      expect(bulk, findsNothing);
    });
  });
}
