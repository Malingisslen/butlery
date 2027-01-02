/// BUT-2267: the group-page row through which a member of a household-marked
/// group joins its household. Joining is the member's own act, behind a
/// confirmation, and it shares nothing — the joined state points to Settings,
/// where the consent lives.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/friend_category.dart';
import 'package:butlery/models/household.dart';
import 'package:butlery/repositories/household_pantry_scope.dart';
import 'package:butlery/repositories/household_week_scope.dart';
import 'package:butlery/services/pantry/household_pantry_merge_service.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/views/social/group_detail/group_detail_header.dart';
import 'package:butlery/widgets/social/groups/group_household_join_tile.dart';

import '../../../infrastructure/helpers/widget_test_app.dart';

class _MockHouseholdRepository extends Mock implements HouseholdRepository {}

class _MockMergeService extends Mock implements HouseholdPantryMergeService {}

class _MockFeatureFlags extends Mock implements FeatureFlagService {}

class _MockPermissionService extends Mock implements PermissionService {}

const _owner = 'owner';
const _me = 'me';
const _groupId = 'fredagsmiddag';
final sv = AppLocalizationsSv();

FriendCategory _group({
  bool isHousehold = true,
  List<String> friendUserIds = const [_me],
}) => FriendCategory(
  id: _groupId,
  ownerId: _owner,
  name: 'Fredagsmiddag',
  friendUserIds: friendUserIds,
  isHousehold: isHousehold,
);

Household _household({String? sourceGroupId, String createdBy = _owner}) =>
    Household(
      id: 'hh-1',
      name: Household.defaultName,
      members: [
        HouseholdMember(
          userId: createdBy,
          permission: SharedListPermission.admin,
          addedAt: DateTime.utc(2026, 1, 1),
        ),
        HouseholdMember(
          userId: _me,
          permission: SharedListPermission.view,
          addedAt: DateTime.utc(2026, 1, 1),
        ),
      ],
      createdBy: createdBy,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
      sourceGroupId: sourceGroupId,
      sourceGroupOwnerId: sourceGroupId == null ? null : _owner,
    );

void main() {
  late _MockHouseholdRepository households;
  late _MockMergeService pantryMerge;

  tearDown(() async {
    ServiceLocator.reset();
    await GetIt.instance.reset();
  });

  void wire({
    bool enabled = true,
    String? userId = _me,
    List<Household> mine = const [],
    bool week = false,
    bool list = false,
    bool boxes = false,
  }) {
    households = _MockHouseholdRepository();
    final flags = _MockFeatureFlags();
    final permissions = _MockPermissionService();
    when(() => flags.isEnabled(any())).thenReturn(false);
    when(
      () => flags.isEnabled(FeatureFlags.enableHouseholdAllergenSharing),
    ).thenReturn(enabled);
    when(
      () => flags.isEnabled(FeatureFlags.enableHouseholdWeek),
    ).thenReturn(week);
    when(
      () => flags.isEnabled(FeatureFlags.enableHouseholdList),
    ).thenReturn(list);
    when(
      () => flags.isEnabled(FeatureFlags.enableMealBoxes),
    ).thenReturn(boxes);
    pantryMerge = _MockMergeService();
    when(() => pantryMerge.merge(any())).thenAnswer(
      (_) async =>
          const HouseholdPantryMergeResult(moved: 1, merged: 0, skipped: 0),
    );
    when(() => permissions.currentUserId).thenReturn(userId);
    // Any uid, so a hidden row is hidden by the eligibility check and not by
    // an unstubbed read failing.
    when(() => households.getForUser(any())).thenAnswer((_) async => mine);
    when(
      () => households.joinGroupHousehold(
        ownerId: any(named: 'ownerId'),
        groupId: any(named: 'groupId'),
      ),
    ).thenAnswer((_) async => 'hh-1');

    final container = DIContainer();
    container.container.registerSingleton<HouseholdRepository>(households);
    container.container.registerSingleton<FeatureFlagService>(flags);
    container.container.registerSingleton<PermissionService>(permissions);
    container.container.registerSingleton<HouseholdPantryMergeService>(
      pantryMerge,
    );
    ServiceLocator.initialize(container);
  }

  final pushed = <String?>[];
  final pushedArguments = <Object?>[];
  Future<void> pump(WidgetTester tester, FriendCategory group) async {
    pushed.clear();
    pushedArguments.clear();
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: GroupHouseholdJoinTile(group: group),
        onGenerateRoute: (settings) {
          pushed.add(settings.name);
          pushedArguments.add(settings.arguments);
          return MaterialPageRoute<void>(builder: (_) => const SizedBox());
        },
      ),
    );
    await tester.pumpAndSettle();
  }

  group('hidden', () {
    testWidgets('for the group\'s owner', (tester) async {
      wire(userId: _owner);
      await pump(tester, _group(friendUserIds: const [_me, _owner]));
      expect(find.text(sv.householdJoinTitle), findsNothing);
    });

    testWidgets('for someone not in the group', (tester) async {
      wire();
      await pump(tester, _group(friendUserIds: const ['someone-else']));
      expect(find.text(sv.householdJoinTitle), findsNothing);
    });

    testWidgets('on a group not marked as household', (tester) async {
      wire();
      await pump(tester, _group(isHousehold: false));
      expect(find.text(sv.householdJoinTitle), findsNothing);
    });

    testWidgets('with the feature switched off', (tester) async {
      wire(enabled: false);
      await pump(tester, _group());
      expect(find.text(sv.householdJoinTitle), findsNothing);
      verifyNever(() => households.getForUser(any()));
    });

    testWidgets('while membership cannot be read', (tester) async {
      // Offering a join to someone who may already be in would be a guess.
      wire();
      when(() => households.getForUser(_me)).thenThrow(StateError('offline'));
      await pump(tester, _group());
      expect(find.text(sv.householdJoinTitle), findsNothing);
      expect(find.text(sv.householdJoinedTitle), findsNothing);
    });
  });

  testWidgets('the control: a member of a marked group is offered the join', (
    tester,
  ) async {
    wire();
    await pump(tester, _group());
    expect(find.text(sv.householdJoinTitle), findsOneWidget);
  });

  testWidgets('joining asks first, and cancelling joins nothing', (
    tester,
  ) async {
    wire();
    await pump(tester, _group());

    await tester.tap(find.widgetWithText(TextButton, sv.householdJoinAction));
    await tester.pumpAndSettle();
    expect(find.text(sv.householdJoinConfirmBody), findsOneWidget);

    await tester.tap(find.text(sv.commonCancel));
    await tester.pumpAndSettle();

    verifyNever(
      () => households.joinGroupHousehold(
        ownerId: any(named: 'ownerId'),
        groupId: any(named: 'groupId'),
      ),
    );
    expect(find.text(sv.householdJoinTitle), findsOneWidget);
  });

  testWidgets('confirming joins this group\'s household and shows the joined '
      'state', (tester) async {
    wire();
    await pump(tester, _group());

    await tester.tap(find.widgetWithText(TextButton, sv.householdJoinAction));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.text(sv.householdJoinAction),
      ),
    );
    await tester.pumpAndSettle();

    verify(
      () => households.joinGroupHousehold(ownerId: _owner, groupId: _groupId),
    ).called(1);
    expect(find.text(sv.householdJoinedTitle), findsOneWidget);
  });

  group('own weeks stay (hushållet del 5a-ii)', () {
    Future<void> openConfirm(WidgetTester tester) async {
      await tester.tap(find.widgetWithText(TextButton, sv.householdJoinAction));
      await tester.pumpAndSettle();
    }

    testWidgets('with the household week on, the confirmation says the own '
        'weeks are kept, between the body and the pantry sentence', (
      tester,
    ) async {
      wire(week: true, list: true);
      await pump(tester, _group());
      await openConfirm(tester);

      final text = tester.widget<Text>(
        find
            .descendant(
              of: find.byType(Dialog),
              matching: find.textContaining(sv.householdJoinConfirmBody),
            )
            .first,
      );
      final message = text.data!;
      final body = message.indexOf(sv.householdJoinConfirmBody);
      final own = message.indexOf(sv.householdJoinOwnWeeksSentence);
      final pantry = message.indexOf(sv.householdJoinPantrySentence);
      expect(own, greaterThan(body));
      expect(pantry, greaterThan(own));
    });

    testWidgets('with the household week off the sentence is not shown', (
      tester,
    ) async {
      wire();
      await pump(tester, _group());
      await openConfirm(tester);

      expect(find.text(sv.householdJoinConfirmBody), findsOneWidget);
      expect(
        find.textContaining(sv.householdJoinOwnWeeksSentence),
        findsNothing,
      );
    });
  });

  group('the shared pantry', () {
    const sentence =
        'Dina skafferivaror läggs ihop med hushållets, och det går inte att '
        'ångra.';

    Future<void> confirmJoin(WidgetTester tester) async {
      await tester.tap(find.widgetWithText(TextButton, sv.householdJoinAction));
      await tester.pumpAndSettle();
    }

    Future<void> accept(WidgetTester tester) async {
      await tester.tap(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.text(sv.householdJoinAction),
        ),
      );
      await tester.pumpAndSettle();
    }

    for (final (week, list) in [(false, false), (true, false), (false, true)]) {
      testWidgets('no sentence and no merge with week=$week list=$list', (
        tester,
      ) async {
        wire(week: week, list: list);
        await pump(tester, _group());
        await confirmJoin(tester);
        expect(find.textContaining(sentence), findsNothing);
        await accept(tester);
        verifyNever(() => pantryMerge.merge(any()));
      });
    }

    testWidgets('with both flags on the dialog says so and the merge runs '
        'after the join', (tester) async {
      wire(week: true, list: true);
      await pump(tester, _group());
      await confirmJoin(tester);
      expect(find.textContaining(sentence), findsOneWidget);
      await accept(tester);

      verify(() => pantryMerge.merge(_me)).called(1);
      expect(find.text(sv.householdJoinedTitle), findsOneWidget);
    });

    testWidgets('a full household pantry says so', (tester) async {
      wire(week: true, list: true);
      when(
        () => pantryMerge.merge(any()),
      ).thenThrow(const HouseholdPantryTooLargeException());
      await pump(tester, _group());
      await confirmJoin(tester);
      await accept(tester);

      expect(find.text(sv.householdJoinedTitle), findsOneWidget);
      expect(
        find.textContaining('Hushållets skafferi är fullt.'),
        findsOneWidget,
      );
    });

    testWidgets('with the meal boxes on the sentence names them too', (
      tester,
    ) async {
      wire(week: true, list: true, boxes: true);
      await pump(tester, _group());
      await confirmJoin(tester);
      expect(
        find.textContaining(
          'Dina skafferivaror och matlådor läggs ihop med hushållets, och det '
          'går inte att ångra.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining(sentence), findsNothing);
    });

    testWidgets('a full household fridge says so after the join', (
      tester,
    ) async {
      wire(week: true, list: true, boxes: true);
      when(
        () => pantryMerge.merge(any()),
      ).thenThrow(const HouseholdMealBoxesTooLargeException());
      await pump(tester, _group());
      await confirmJoin(tester);
      await accept(tester);

      expect(find.text(sv.householdJoinedTitle), findsOneWidget);
      expect(
        find.textContaining('Hushållets kyl och frys är full.'),
        findsOneWidget,
      );
    });

    testWidgets('another merge failure is silent', (tester) async {
      wire(week: true, list: true);
      when(() => pantryMerge.merge(any())).thenThrow(StateError('offline'));
      await pump(tester, _group());
      await confirmJoin(tester);
      await accept(tester);

      expect(find.text(sv.householdJoinedTitle), findsOneWidget);
      expect(find.textContaining(sv.householdJoinFailed), findsNothing);
      expect(find.textContaining('fullt'), findsNothing);
    });
  });

  testWidgets('a failed join says so and stays unjoined', (tester) async {
    wire();
    when(
      () => households.joinGroupHousehold(
        ownerId: any(named: 'ownerId'),
        groupId: any(named: 'groupId'),
      ),
    ).thenThrow(StateError('refused'));
    await pump(tester, _group());

    await tester.tap(find.widgetWithText(TextButton, sv.householdJoinAction));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.text(sv.householdJoinAction),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(sv.householdJoinedTitle), findsNothing);
    expect(find.textContaining(sv.householdJoinFailed), findsOneWidget);
  });

  testWidgets('already joined: points to Settings, where sharing is chosen', (
    tester,
  ) async {
    wire(mine: [_household(sourceGroupId: _groupId)]);
    await pump(tester, _group());

    expect(find.text(sv.householdJoinedTitle), findsOneWidget);
    expect(find.text(sv.householdJoinTitle), findsNothing);

    await tester.tap(find.text(sv.householdOpenSettings));
    await tester.pumpAndSettle();
    expect(pushed, [Routes.settingsFamily]);
    expect(pushedArguments, [_group().name]);
  });

  testWidgets('a household linked to another group is not this one', (
    tester,
  ) async {
    wire(mine: [_household(sourceGroupId: 'another-group')]);
    await pump(tester, _group());
    expect(find.text(sv.householdJoinTitle), findsOneWidget);
  });

  testWidgets('a forged link does not count as joined', (tester) async {
    // Created by someone other than the group's owner while naming the
    // owner's group: `isLinkedToGroup` is false, so the join is still offered.
    wire(
      mine: [_household(sourceGroupId: _groupId, createdBy: _me)],
    );
    await pump(tester, _group());
    expect(find.text(sv.householdJoinTitle), findsOneWidget);
  });

  // BUT-2561: the week menu keeps the household answer for the session, so a
  // join that did not drop it would leave the new member planning alone.
  group('the household week scope after a join', () {
    late List<String> resolved;
    late HouseholdWeekScope scope;

    Future<void> wireScope() async {
      resolved = [];
      scope = HouseholdWeekScope(
        enabled: () => true,
        resolve: (uid) async {
          resolved.add(uid);
          return null;
        },
      );
      GetIt.instance.registerSingleton<HouseholdWeekScope>(scope);
      // The answer the week menu already holds: "no household week".
      await scope.householdIdFor(_me);
      expect(resolved, [_me]);
    }

    Future<void> confirmJoin(WidgetTester tester) async {
      await tester.tap(find.widgetWithText(TextButton, sv.householdJoinAction));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.text(sv.householdJoinAction),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('a successful join makes the scope ask again', (tester) async {
      wire();
      await wireScope();
      await pump(tester, _group());

      await confirmJoin(tester);
      await scope.householdIdFor(_me);

      expect(resolved, [_me, _me]);
    });

    // BUT-2840: a phone that remembered "no household" would keep showing the
    // person's own pantry offline.
    testWidgets('the pantry is asked again too, with the shared list off', (
      tester,
    ) async {
      wire();
      var asked = 0;
      final pantry = HouseholdPantryScope(
        weekEnabled: () => true,
        listEnabled: () => false,
        standing: (_) async {
          asked++;
          return null;
        },
      );
      GetIt.instance.registerSingleton<HouseholdPantryScope>(pantry);
      await pantry.standingFor(_me);
      await pump(tester, _group());

      await confirmJoin(tester);
      await pantry.standingFor(_me);

      expect(asked, 2);
    });

    testWidgets('a failed join keeps the scope\'s answer', (tester) async {
      wire();
      when(
        () => households.joinGroupHousehold(
          ownerId: any(named: 'ownerId'),
          groupId: any(named: 'groupId'),
        ),
      ).thenThrow(StateError('refused'));
      await wireScope();
      await pump(tester, _group());

      await confirmJoin(tester);
      await scope.householdIdFor(_me);

      expect(resolved, [_me]);
    });
  });

  testWidgets('the group page header carries the row', (tester) async {
    wire();
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScrollView: true,
        child: Builder(
          builder: (context) => GroupDetailHeader.build(context, _group()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(sv.householdJoinTitle), findsOneWidget);
  });
}
