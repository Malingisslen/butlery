// BUT-2764: what an owner under 18 gets when ending the household or removing
// someone from it. The switch on the group's page is in
// group_detail_view_household_switch_test.dart.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/friend_category.dart';
import 'package:butlery/services/unified/friends/friends_service_roles.dart';
import 'package:butlery/services/unified/operations/friend_categories_operations.dart';
import 'package:butlery/views/social/group_detail/group_detail_actions.dart';
import 'package:butlery/widgets/common/dialogs/destructive_confirmation_dialog.dart';
import 'package:butlery/widgets/social/groups/group_dialogs.dart';
import 'package:butlery/widgets/social/groups/household_switch_flow.dart';

import '../../../infrastructure/di/test_service_locator.dart'
    hide ServiceLocator;
import '../../../infrastructure/factories/social_factory.dart';
import '../../../infrastructure/helpers/child_warning_fixture.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../infrastructure/mocks/production_mocks.dart';

FriendCategory _group({
  bool isHousehold = true,
  List<String> members = const ['me', 'erik'],
}) => FriendCategory(
  id: 'g1',
  name: 'Familjen',
  ownerId: 'me',
  friendUserIds: members,
  isHousehold: isHousehold,
);

void main() {
  final sv = AppLocalizationsSv();
  final erik = SocialFactory.createUserProfile(
    uid: 'erik',
    displayName: 'Erik',
  );
  late MockFriendsCategoriesOperations categories;

  setUpAll(() => ServiceLocator.initialize(DIContainer()));

  setUp(() {
    final friends = MockUnifiedFriendsService();
    categories = MockFriendsCategoriesOperations();
    friends.setFriendsState(categories: categories);
    TestServiceLocator.registerMock<FriendsActions>(friends);
  });

  tearDown(TestServiceLocator.reset);

  Future<void> open(
    WidgetTester tester,
    void Function(BuildContext) show,
  ) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => show(context),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  group('deleting the group', () {
    Future<bool?> delete(WidgetTester tester, FriendCategory group) async {
      bool? result;
      await open(
        tester,
        (context) async => result = await GroupDialogs.showDeleteGroupDialog(
          context,
          group: group,
        ),
      );
      final close = find.text(sv.commonClose);
      final cancel = find.text(sv.commonCancel);
      await tester.tap(close.evaluate().isNotEmpty ? close : cancel);
      await tester.pumpAndSettle();
      return result;
    }

    testWidgets('a minor is told, and nothing is read or deleted', (
      tester,
    ) async {
      final fixture = ChildWarningFixture(adult: false)..register();
      await open(
        tester,
        (context) =>
            GroupDialogs.showDeleteGroupDialog(context, group: _group()),
      );
      expect(find.text(sv.householdCannotEndTitle), findsOneWidget);
      expect(find.text(sv.householdCannotEndMessage), findsOneWidget);
      expect(find.byType(DestructiveConfirmationDialog), findsNothing);
      verifyNever(() => fixture.households.getForUser(any()));
      verifyNever(() => categories.deleteCategory(any()));
    });

    testWidgets('the refused delete answers false', (tester) async {
      ChildWarningFixture(adult: false).register();
      expect(await delete(tester, _group()), isFalse);
    });

    for (final (name, adult, group) in [
      ('an adult', true, _group()),
      ('a minor with an ordinary group', false, _group(isHousehold: false)),
      ('a minor alone in the household', false, _group(members: ['me'])),
    ]) {
      testWidgets('$name gets the ordinary question', (tester) async {
        ChildWarningFixture(adult: adult).register();
        await open(
          tester,
          (context) =>
              GroupDialogs.showDeleteGroupDialog(context, group: group),
        );
        expect(find.byType(DestructiveConfirmationDialog), findsOneWidget);
        expect(find.text(sv.groupDeleteWarning), findsOneWidget);
        expect(find.text(sv.householdCannotEndTitle), findsNothing);
      });
    }

    testWidgets('an unloaded profile gets the ordinary question', (
      tester,
    ) async {
      final fixture = ChildWarningFixture()..register();
      when(() => fixture.profiles.currentUserProfile).thenReturn(null);
      await open(
        tester,
        (context) =>
            GroupDialogs.showDeleteGroupDialog(context, group: _group()),
      );
      expect(find.byType(DestructiveConfirmationDialog), findsOneWidget);
    });
  });

  testWidgets('switching off is refused to a minor and answers false', (
    tester,
  ) async {
    ChildWarningFixture(adult: false).register();
    bool? may;
    await open(
      tester,
      (context) async => may = await HouseholdSwitchFlow.mayChange(
        context,
        group: _group(),
        value: false,
      ),
    );
    await tester.tap(find.text(sv.commonClose));
    await tester.pumpAndSettle();
    expect(may, isFalse);
  });

  group('a removal the server refuses', () {
    void refuse(MemberRemovalFailure reason) => when(
      () => categories.removeFriendFromCategoryWithReason('erik', 'g1'),
    ).thenAnswer((_) async => reason);

    Future<void> remove(WidgetTester tester) async {
      await open(
        tester,
        (context) => GroupDetailActions.removeMember(context, erik, _group()),
      );
      await tester.tap(find.text(sv.groupRemoveFromGroup));
      await tester.pumpAndSettle();
    }

    testWidgets('one removal says only an adult can', (tester) async {
      refuse(MemberRemovalFailure.onlyAdult);
      await remove(tester);
      expect(
        find.textContaining(sv.groupMemberRemoveFailedOnlyAdult('Erik')),
        findsOneWidget,
      );
    });

    testWidgets('one removal without a connection says the network', (
      tester,
    ) async {
      refuse(MemberRemovalFailure.offline);
      await remove(tester);
      expect(find.textContaining(sv.errorNetwork), findsOneWidget);
    });

    testWidgets('a removal that went through says so', (tester) async {
      when(
        () => categories.removeFriendFromCategoryWithReason('erik', 'g1'),
      ).thenAnswer((_) async => null);
      await remove(tester);
      expect(
        find.textContaining(sv.groupMemberRemoved('Erik')),
        findsOneWidget,
      );
    });

    testWidgets('any other refusal is shown too', (tester) async {
      refuse(MemberRemovalFailure.notSaved);
      await remove(tester);
      expect(
        find.textContaining(sv.groupRemoveMemberFailed),
        findsOneWidget,
      );
      expect(
        find.textContaining(sv.groupMemberRemoveFailedOnlyAdult('Erik')),
        findsNothing,
      );
    });

    Future<void> removeOneInBulk(WidgetTester tester) async {
      await open(
        tester,
        (context) => GroupDetailActions.removeMultipleMembers(
          context,
          [erik],
          _group(),
        ),
      );
      await tester.tap(find.text(sv.groupRemoveFromGroup));
      await tester.pumpAndSettle();
    }

    testWidgets('one person picked in bulk gets the reason', (tester) async {
      refuse(MemberRemovalFailure.onlyAdult);
      await removeOneInBulk(tester);
      expect(
        find.textContaining(sv.groupMemberRemoveFailedOnlyAdult('Erik')),
        findsOneWidget,
      );
      expect(find.textContaining(sv.selectionFailedKept), findsOneWidget);
    });

    testWidgets(
      'several refused in bulk get the reason of the one it holds for',
      (
        tester,
      ) async {
        final anna = SocialFactory.createUserProfile(
          uid: 'anna',
          displayName: 'Anna',
        );
        refuse(MemberRemovalFailure.notSaved);
        when(
          () => categories.removeFriendFromCategoryWithReason('anna', 'g1'),
        ).thenAnswer((_) async => MemberRemovalFailure.onlyAdult);
        await open(
          tester,
          (context) => GroupDetailActions.removeMultipleMembers(
            context,
            [erik, anna],
            _group(members: ['me', 'erik', 'anna']),
          ),
        );
        await tester.tap(find.text(sv.groupRemoveFromGroup));
        await tester.pumpAndSettle();
        expect(
          find.textContaining(sv.groupMemberRemoveFailedOnlyAdult('Anna')),
          findsOneWidget,
        );
      },
    );

    testWidgets('one person picked in bulk keeps the general text for '
        'another reason', (tester) async {
      refuse(MemberRemovalFailure.notSaved);
      await removeOneInBulk(tester);
      expect(
        find.textContaining(sv.groupMembersRemoveNone),
        findsOneWidget,
      );
    });
  });
}
