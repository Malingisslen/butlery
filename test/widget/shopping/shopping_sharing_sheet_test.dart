/// The sharing sheet ("Delning · N medlemmar") replaced two dialogs, so this file
/// holds what both used to pin: a refused membership change is worded by the
/// reason the service parked (BUT-1749, BUT-1726), the declared base tracks what
/// the user is looking at (BUT-1777), invitations send and never seat anyone
/// (BUT-2089), and a member whose name did not resolve never renders blank
/// (BUT-1705).
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/social_request.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/unified/operations/collaborative_shopping_operations.dart';
import 'package:butlery/services/unified/operations/list_invitation_operations.dart';
import 'package:butlery/services/unified/shopping_failure_message.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';
import 'package:butlery/viewmodels/unified_shopping_viewmodel.dart';
import 'package:butlery/views/unified_shopping/widgets/shopping_dialogs.dart';
import 'package:butlery/widgets/common/avatar_circle.dart';
import 'package:butlery/widgets/common/input/butlery_checkbox.dart';
import 'package:butlery/widgets/shopping/shopping_sharing_sheet.dart';

import '../../helpers/user_profile_factory.dart';
import '../../infrastructure/helpers/widget_test_app.dart';
import '../../infrastructure/mocks/production_mocks.dart';

const _ownerId = 'owner-uid';
const _memberId = 'bob';
const _friendId = 'cecilia';

class _RefusingCollaborativeOps extends Fake
    implements CollaborativeShoppingOperations {
  _RefusingCollaborativeOps({
    this.permissionChangeSucceeds = false,
    this.throws = false,
  });

  final bool throws;
  final bool permissionChangeSucceeds;

  /// The base each permission change declared, in order.
  final List<UnifiedShoppingList> declaredBases = [];

  @override
  Future<bool> removeMember({
    required String listId,
    required String userId,
  }) async {
    if (throws) throw Exception('firestore exploded');
    return false;
  }

  @override
  Future<bool> updateMemberPermission({
    required String listId,
    required String userId,
    required SharedListPermission permission,
    required UnifiedShoppingList viewedBase,
  }) async {
    declaredBases.add(viewedBase);
    if (throws) throw Exception('firestore exploded');
    return permissionChangeSucceeds;
  }
}

/// Mirrors the real service's reason slot: parked by the failed mutation and
/// self-clearing on read (BUT-1696).
class _RefusingShoppingService extends Fake implements UnifiedShoppingService {
  _RefusingShoppingService({
    String? reason,
    bool permissionChangeSucceeds = false,
    bool throws = false,
  }) : _reason = reason,
       _ops = _RefusingCollaborativeOps(
         permissionChangeSucceeds: permissionChangeSucceeds,
         throws: throws,
       );

  final _RefusingCollaborativeOps _ops;
  String? _reason;

  @override
  _RefusingCollaborativeOps get collaborative => _ops;

  @override
  String? consumeMutationError() {
    final parked = _reason;
    _reason = null;
    return parked;
  }
}

class _FakeInvitations extends Fake implements ListInvitationOperations {
  _FakeInvitations({
    this.summary = const ListInviteSummary(),
    this.throws = false,
    this.revokeOutcome = ListInvitationOutcome.revoked,
  });

  ListInviteSummary summary;
  final bool throws;
  final ListInvitationOutcome revokeOutcome;
  final pending = StreamController<List<SocialRequest>>.broadcast();
  final List<({String listId, List<String> userIds, String permission})>
  invites = [];
  final List<String> revoked = [];

  @override
  String? get currentUserId => _ownerId;

  @override
  Stream<List<SocialRequest>> pendingSentForList(String listId) =>
      pending.stream;

  @override
  Future<ListInviteSummary> invite({
    required String listId,
    required List<String> userIds,
    String permission = 'edit',
  }) async {
    invites.add((
      listId: listId,
      userIds: List.of(userIds),
      permission: permission,
    ));
    if (throws) throw Exception('callable exploded');
    return summary;
  }

  @override
  Future<ListInvitationOutcome> revokeListInvitation(String id) async {
    revoked.add(id);
    return revokeOutcome;
  }
}

SocialRequest _pendingInvite(
  String id, {
  required String to,
  String from = _ownerId,
}) => SocialRequest(
  id: id,
  type: SocialRequestType.listInvitation,
  fromUserId: from,
  toUserId: to,
  listId: 'list-1',
  listName: 'Familjehandling',
  permission: 'edit',
);

/// [ownerSeated] false is the LEGACY shape: `memberPermissions` never carried
/// its own owner.
UnifiedShoppingList _sharedList({
  bool ownerSeated = true,
  bool personal = false,
}) => UnifiedShoppingList(
  id: 'list-1',
  name: 'Familjehandling',
  ownerId: _ownerId,
  ownerDisplayName: 'Malin',
  type: personal ? ListType.personal : ListType.collaborative,
  memberPermissions: personal
      ? const {}
      : {
          if (ownerSeated) _ownerId: SharedListPermission.admin,
          _memberId: SharedListPermission.edit,
          'dora': SharedListPermission.view,
        },
);

class _PersonalListViewModel extends Fake implements UnifiedShoppingViewModel {
  @override
  UnifiedShoppingList? get activeList => _sharedList(personal: true);
}

void main() {
  late AppLocalizations l10n;
  late _RefusingShoppingService service;
  late _FakeInvitations fakeInvitations;

  final staleReason = shoppingFailureMessage(
    StaleAccessControlBaseException(
      'base drifted',
      resource: 'collaborative_list:list-1',
      driftedFields: const ['memberPermissions'],
    ),
    shared: true,
  );

  setUpAll(() {
    production.ServiceLocator.initialize(DIContainer());
  });

  void register<T extends Object>(T instance) {
    if (GetIt.instance.isRegistered<T>()) GetIt.instance.unregister<T>();
    GetIt.instance.registerSingleton<T>(instance);
  }

  tearDown(() {
    for (final unregister in [
      () => GetIt.instance.unregister<UnifiedShoppingService>(),
      () => GetIt.instance.unregister<PermissionService>(),
    ]) {
      try {
        unregister();
      } catch (_) {}
    }
  });

  Future<void> pumpSheet(
    WidgetTester tester, {
    String? parkedReason,
    bool permissionChangeSucceeds = false,
    bool ownerSeated = true,
    bool throws = false,
    String viewer = _ownerId,
    _FakeInvitations? invitations,
    Map<String, String> names = const {
      _ownerId: 'Malin',
      _memberId: 'Bob',
      'dora': 'Dora',
      _friendId: 'Cecilia',
      'david': 'David',
    },
    List<String> friendNames = const ['Cecilia'],
  }) async {
    fakeInvitations = invitations ?? _FakeInvitations();
    service = _RefusingShoppingService(
      reason: parkedReason,
      permissionChangeSucceeds: permissionChangeSucceeds,
      throws: throws,
    );
    register<UnifiedShoppingService>(service);
    register<PermissionService>(
      FakePermissionService()..setPermissionState(currentUserId: viewer),
    );

    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final friends = <UserProfile>[
      for (final name in friendNames)
        testUserProfile(
          uid: name == 'Cecilia' ? _friendId : name.toLowerCase(),
          displayName: name,
        ),
    ];

    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) {
            l10n = context.l10n;
            return ShoppingSharingSheet(
              list: _sharedList(ownerSeated: ownerSeated),
              userDisplayNames: names,
              availableFriends: friends,
              invitations: fakeInvitations,
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openBob(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('sharing-member-$_memberId')));
    await tester.pumpAndSettle();
  }

  Future<void> changeBobTo(WidgetTester tester, String key) async {
    await openBob(tester);
    await tester.tap(find.byKey(ValueKey('member-permission-$key')));
    await tester.pumpAndSettle();
  }

  Future<void> removeBob(WidgetTester tester) async {
    await openBob(tester);
    await tester.tap(find.byKey(const ValueKey('member-permission-remove')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.commonRemove));
    await tester.pumpAndSettle();
  }

  Future<void> openInvite(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('sharing-invite')));
    await tester.pumpAndSettle();
  }

  Future<void> inviteCecilia(WidgetTester tester) async {
    await openInvite(tester);
    await tester.tap(find.byType(ButleryCheckboxTile));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.listInviteButtonCount(1)));
    await tester.pumpAndSettle();
  }

  group('the member list', () {
    testWidgets('names the count, the owner and who you are', (tester) async {
      await pumpSheet(tester);

      expect(find.text(l10n.shoppingSharingSheetTitle(3)), findsOneWidget);
      expect(find.text('Malin'), findsOneWidget);
      expect(find.text(l10n.shoppingPermissionOwner), findsOneWidget);
      expect(find.text(l10n.commonYou), findsOneWidget);
      expect(find.text(l10n.shoppingPermissionEdit), findsOneWidget);
      expect(find.text(l10n.shoppingPermissionView), findsOneWidget);
    });

    testWidgets('a member whose name did not resolve renders the neutral '
        'label, never a blank row', (tester) async {
      await pumpSheet(
        tester,
        names: const {_ownerId: 'Malin', _memberId: '', 'dora': 'Dora'},
      );

      expect(find.text(l10n.shoppingUnknownUser), findsOneWidget);
    });

    testWidgets('a name of only spaces renders the neutral label too', (
      tester,
    ) async {
      await pumpSheet(
        tester,
        names: const {_ownerId: 'Malin', _memberId: '   ', 'dora': 'Dora'},
      );

      expect(find.text(l10n.shoppingUnknownUser), findsOneWidget);
    });

    testWidgets('an unresolved member gets a blank avatar, not the initial of '
        'the neutral label', (tester) async {
      await pumpSheet(
        tester,
        names: const {_ownerId: 'Malin', _memberId: '', 'dora': 'Dora'},
      );

      final avatarFinder = find.descendant(
        of: find.byKey(const ValueKey('sharing-member-$_memberId')),
        matching: find.byType(AvatarCircle),
      );
      final avatar = tester.widget<AvatarCircle>(avatarFinder);
      expect(avatar.displayName, isEmpty);
      expect(
        find.descendant(of: avatarFinder, matching: find.byType(Text)),
        findsNothing,
      );
    });

    testWidgets('someone who is not on the list at all cannot leave it', (
      tester,
    ) async {
      await pumpSheet(tester, viewer: 'stranger');

      expect(find.byKey(const ValueKey('sharing-leave')), findsNothing);
    });

    testWidgets(
      'a viewer who cannot manage opens no member and cannot invite',
      (
        tester,
      ) async {
        await pumpSheet(tester, viewer: 'dora');

        await tester.tap(
          find.byKey(const ValueKey('sharing-member-$_memberId')),
          warnIfMissed: false,
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('member-permission-admin')),
          findsNothing,
        );
        expect(find.byKey(const ValueKey('sharing-invite')), findsNothing);
        expect(find.byKey(const ValueKey('sharing-leave')), findsOneWidget);
      },
    );

    testWidgets('the owner cannot leave their own list', (tester) async {
      await pumpSheet(tester);

      expect(find.byKey(const ValueKey('sharing-leave')), findsNothing);
      expect(find.byKey(const ValueKey('sharing-invite')), findsOneWidget);
    });
  });

  group('a personal list', () {
    testWidgets('opened from the menu names its owner and offers no invite', (
      tester,
    ) async {
      register<UnifiedShoppingService>(_RefusingShoppingService());
      register<PermissionService>(
        FakePermissionService()..setPermissionState(currentUserId: _ownerId),
      );
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () => ShoppingDialogs.showSharingStatus(
                context,
                _PersonalListViewModel(),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('Malin'), findsOneWidget);
      expect(find.text('Okänd användare'), findsNothing);
      expect(find.byKey(const ValueKey('sharing-invite')), findsNothing);
      expect(find.byKey(const ValueKey('sharing-leave')), findsNothing);
    });
  });

  group('a refused change is worded as a stale copy, not a denial', () {
    testWidgets('changing a permission', (tester) async {
      await pumpSheet(tester, parkedReason: staleReason);
      await changeBobTo(tester, 'admin');

      expect(find.text(staleReason), findsOneWidget);
      expect(find.text(l10n.shoppingCouldNotUpdatePermission), findsNothing);
      // The refusal is not reported as a success: Bob still reads "Redigera".
      expect(find.text(l10n.shoppingPermissionEdit), findsOneWidget);
    });

    testWidgets('removing a member', (tester) async {
      await pumpSheet(tester, parkedReason: staleReason);
      await removeBob(tester);

      expect(find.text(staleReason), findsOneWidget);
      expect(find.text(l10n.shoppingCouldNotRemoveMember), findsNothing);
      expect(find.text('Bob'), findsOneWidget);
    });
  });

  group('the generic line is the fallback, not the answer', () {
    testWidgets('changing a permission with no parked reason', (tester) async {
      await pumpSheet(tester);
      await changeBobTo(tester, 'admin');

      expect(find.text(l10n.shoppingCouldNotUpdatePermission), findsOneWidget);
      expect(find.text(staleReason), findsNothing);
    });

    testWidgets('removing a member with no parked reason', (tester) async {
      await pumpSheet(tester);
      await removeBob(tester);

      expect(find.text(l10n.shoppingCouldNotRemoveMember), findsOneWidget);
      expect(find.text(staleReason), findsNothing);
    });
  });

  group('the declared base tracks what the user is looking at', () {
    testWidgets('the first change declares the persisted copy, not the seated '
        'owner', (tester) async {
      await pumpSheet(tester, ownerSeated: false);
      await changeBobTo(tester, 'admin');

      final declared = service.collaborative.declaredBases.single;
      expect(declared.memberPermissions.keys, isNot(contains(_ownerId)));
      expect(
        declared.memberPermissions,
        _sharedList(ownerSeated: false).memberPermissions,
      );
      // The seat did happen, so the absence is about the base, not the fixture.
      expect(find.text(l10n.shoppingPermissionOwner), findsOneWidget);
    });

    testWidgets('a second change declares the base the sheet already moved', (
      tester,
    ) async {
      await pumpSheet(tester, permissionChangeSucceeds: true);
      await changeBobTo(tester, 'admin');
      await changeBobTo(tester, 'edit');

      final bases = service.collaborative.declaredBases;
      expect(bases, hasLength(2));
      expect(
        bases.first.memberPermissions[_memberId],
        SharedListPermission.edit,
      );
      expect(
        bases.last.memberPermissions[_memberId],
        SharedListPermission.admin,
      );
    });

    testWidgets('picking the role a member already has writes nothing', (
      tester,
    ) async {
      await pumpSheet(tester, permissionChangeSucceeds: true);
      await changeBobTo(tester, 'edit');

      expect(service.collaborative.declaredBases, isEmpty);
    });
  });

  group('a thrown change names what failed, never the exception', () {
    testWidgets('changing a permission', (tester) async {
      await pumpSheet(tester, throws: true);
      await changeBobTo(tester, 'admin');

      expect(find.text(l10n.shoppingCouldNotUpdatePermission), findsOneWidget);
      expect(find.textContaining('firestore exploded'), findsNothing);
    });

    testWidgets('removing a member', (tester) async {
      await pumpSheet(tester, throws: true);
      await removeBob(tester);

      expect(find.text(l10n.shoppingCouldNotRemoveMember), findsOneWidget);
      expect(find.textContaining('firestore exploded'), findsNothing);
    });
  });

  group('inviting a friend', () {
    testWidgets('sends an invitation at the picked level and seats nobody', (
      tester,
    ) async {
      await pumpSheet(
        tester,
        invitations: _FakeInvitations(
          summary: const ListInviteSummary(invited: [_friendId]),
        ),
      );
      await openInvite(tester);
      await tester.tap(find.byType(ButleryCheckboxTile));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.shoppingPermissionView).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.listInviteButtonCount(1)));
      await tester.pumpAndSettle();

      final sent = fakeInvitations.invites.single;
      expect(sent.listId, 'list-1');
      expect(sent.userIds, [_friendId]);
      expect(sent.permission, 'view');
      expect(find.text(l10n.listInviteSentOne('Cecilia')), findsOneWidget);
      expect(service.collaborative.declaredBases, isEmpty);
    });

    testWidgets('invites as edit unless the picker says otherwise', (
      tester,
    ) async {
      await pumpSheet(
        tester,
        invitations: _FakeInvitations(
          summary: const ListInviteSummary(invited: [_friendId]),
        ),
      );
      await inviteCecilia(tester);

      expect(fakeInvitations.invites.single.permission, 'edit');
    });

    testWidgets('a friend who could not be invited is named in ONE line', (
      tester,
    ) async {
      await pumpSheet(
        tester,
        invitations: _FakeInvitations(
          summary: const ListInviteSummary(notInvited: [_friendId]),
        ),
      );
      await inviteCecilia(tester);

      expect(find.text(l10n.listInviteNotInvited('Cecilia')), findsOneWidget);
      expect(find.text(l10n.listInviteSentOne('Cecilia')), findsNothing);
    });

    testWidgets('a friend who is already a member is not offered', (
      tester,
    ) async {
      await pumpSheet(tester, friendNames: const ['Cecilia', 'Bob']);
      await openInvite(tester);

      expect(
        find.widgetWithText(ButleryCheckboxTile, 'Cecilia'),
        findsOneWidget,
      );
      expect(find.widgetWithText(ButleryCheckboxTile, 'Bob'), findsNothing);
    });

    testWidgets('a call that never went through says so and keeps the '
        'selection', (tester) async {
      await pumpSheet(
        tester,
        invitations: _FakeInvitations(
          summary: const ListInviteSummary(
            notInvited: [_friendId],
            outcome: ListInvitationOutcome.failed,
          ),
        ),
      );
      await inviteCecilia(tester);

      expect(find.text(l10n.listInviteFailed), findsOneWidget);
      expect(find.text(l10n.listInviteButtonCount(1)), findsOneWidget);
    });

    testWidgets('several invitations are reported with a count', (
      tester,
    ) async {
      await pumpSheet(
        tester,
        friendNames: const ['Cecilia', 'Erik'],
        invitations: _FakeInvitations(
          summary: const ListInviteSummary(invited: [_friendId, 'erik']),
        ),
      );
      await openInvite(tester);
      for (final tile in find.byType(ButleryCheckboxTile).evaluate().toList()) {
        await tester.tap(find.byWidget(tile.widget));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text(l10n.listInviteButtonCount(2)));
      await tester.pumpAndSettle();

      expect(find.text(l10n.listInviteSentMany(2)), findsOneWidget);
    });

    testWidgets('offline says the network is the problem', (tester) async {
      await pumpSheet(
        tester,
        invitations: _FakeInvitations(
          summary: const ListInviteSummary(
            notInvited: [_friendId],
            outcome: ListInvitationOutcome.offline,
          ),
        ),
      );
      await inviteCecilia(tester);

      expect(find.text(l10n.errorNetwork), findsOneWidget);
    });

    testWidgets('a thrown call names what failed, never the exception', (
      tester,
    ) async {
      await pumpSheet(tester, invitations: _FakeInvitations(throws: true));
      await inviteCecilia(tester);

      expect(find.text(l10n.listInviteFailed), findsOneWidget);
      expect(find.textContaining('callable exploded'), findsNothing);
    });
  });

  group('pending invitations', () {
    testWidgets('are listed and can be taken back by the sender only', (
      tester,
    ) async {
      await pumpSheet(tester);
      await openInvite(tester);
      expect(find.text(l10n.listInvitePendingHeading), findsNothing);

      fakeInvitations.pending.add([
        _pendingInvite('mine', to: _friendId),
        _pendingInvite('theirs', to: 'david', from: 'another-admin'),
      ]);
      await tester.pumpAndSettle();

      expect(find.text(l10n.listInvitePendingHeading), findsOneWidget);
      expect(find.text(l10n.listInviteStatusPending), findsNWidgets(2));
      expect(find.text(l10n.listInviteRevoke), findsOneWidget);

      await tester.tap(find.text(l10n.listInviteRevoke));
      await tester.pumpAndSettle();

      expect(fakeInvitations.revoked, ['mine']);
      expect(find.text(l10n.listInviteRevoked), findsOneWidget);
    });

    testWidgets('a failed take-back says so', (tester) async {
      await pumpSheet(
        tester,
        invitations: _FakeInvitations(
          revokeOutcome: ListInvitationOutcome.failed,
        ),
      );
      await openInvite(tester);
      fakeInvitations.pending.add([_pendingInvite('inv-1', to: _friendId)]);
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.listInviteRevoke));
      await tester.pumpAndSettle();

      expect(find.text(l10n.listInviteRevokeFailed), findsOneWidget);
      expect(find.text(l10n.listInviteRevoked), findsNothing);
    });

    testWidgets('a take-back without a connection blames the network', (
      tester,
    ) async {
      await pumpSheet(
        tester,
        invitations: _FakeInvitations(
          revokeOutcome: ListInvitationOutcome.offline,
        ),
      );
      await openInvite(tester);
      fakeInvitations.pending.add([_pendingInvite('inv-1', to: _friendId)]);
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.listInviteRevoke));
      await tester.pumpAndSettle();

      expect(find.text(l10n.errorNetwork), findsOneWidget);
      expect(find.text(l10n.listInviteRevoked), findsNothing);
    });

    testWidgets('a friend with a pending invitation is not selectable', (
      tester,
    ) async {
      await pumpSheet(tester);
      await openInvite(tester);
      fakeInvitations.pending.add([_pendingInvite('inv-1', to: _friendId)]);
      await tester.pumpAndSettle();

      expect(find.text(l10n.listInviteAlreadyInvited), findsOneWidget);
      final tile = tester.widget<ButleryCheckboxTile>(
        find.byType(ButleryCheckboxTile),
      );
      expect(tile.onChanged, isNull);
    });
  });
}
