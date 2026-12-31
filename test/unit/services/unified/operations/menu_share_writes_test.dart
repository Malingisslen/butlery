// "Dela veckan": the share row must be one every reader of a shared menu can
// read (the `SharedMenu` shape, dishes in `menuSnapshot`), carry the dishes'
// places in the week, and reach each recipient's inbox through a member row.

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/week_template_entry.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/shared_menu.dart';
import 'package:butlery/repositories/firebase/menu_share_writes.dart';
import 'package:butlery/services/unified/operations/social_menu_operations.dart';

import '../../../../infrastructure/builders/recipe_builder.dart';
import '../../../../infrastructure/builders/user_builder.dart';
import '../../../../infrastructure/mocks/production_mocks.dart';
import '../../../../test_support/fake_field_value_platform.dart';

class _FailingFirestore extends Mock implements FirebaseFirestore {}

class _FailingBatch extends Mock implements WriteBatch {}

WeekTemplateEntry _place(DayOfWeek day, MealSlot slot, String id) =>
    WeekTemplateEntry(day: day, slot: slot, recipeId: id, recipeTitle: 'T');

void main() {
  setUpAll(installFakeFieldValuePlatform);

  final lasagne = RecipeBuilder()
      .withId('lasagne')
      .withTitle('Lasagne')
      .build();
  final soppa = RecipeBuilder().withId('soppa').withTitle('Soppa').build();
  final menu = {
    'Middag': [lasagne],
    'Lunch': [soppa],
  };

  Map<String, dynamic> row({List<WeekTemplateEntry> weekEntries = const []}) =>
      menuShareRow(
        sharerId: 'sharer',
        sharerName: 'Anna',
        sharerAvatarUrl: null,
        title: 'Vecka 51',
        message: 'Smaklig måltid',
        menu: menu,
        recipientIds: const ['friend-1'],
        weekEntries: weekEntries,
      );

  // `sharedAt` is the server's; a read sees a Timestamp there.
  SharedMenu read(Map<String, dynamic> data) => SharedMenu.fromMap('s1', {
    ...data,
    'sharedAt': Timestamp.fromDate(DateTime(2026, 12, 12)),
  });

  group('menuShareRow', () {
    test('is read by SharedMenu with its dishes, title and message, and '
        'carries no second copy of the dishes', () {
      final data = row();

      expect(data.containsKey('menu'), isFalse);
      expect(data['contentType'], 'menu');
      expect(data['sharedToUserIds'], ['friend-1']);
      expect(data['totalRecipes'], 2);
      final shared = read(data);
      expect(shared.menuTitle, 'Vecka 51');
      expect(shared.shareMessage, 'Smaklig måltid');
      expect(
        shared.menuSnapshot.map(
          (k, v) => MapEntry(k, [for (final r in v) r.title]),
        ),
        {
          'Middag': ['Lasagne'],
          'Lunch': ['Soppa'],
        },
      );
      expect(data.containsKey('templateEntries'), isFalse);
    });

    test('keeps the places of shared dishes only, without titles', () {
      final data = row(
        weekEntries: [
          _place(DayOfWeek.mon, MealSlot.middag, 'lasagne'),
          _place(DayOfWeek.tue, MealSlot.lunch, 'soppa'),
          _place(DayOfWeek.wed, MealSlot.middag, 'not-in-the-menu'),
        ],
      );

      final shared = read(data);
      expect(shared.isWeekTemplate, isFalse);
      expect(shared.templateEntries, const [
        WeekTemplateEntry(
          day: DayOfWeek.mon,
          slot: MealSlot.middag,
          recipeId: 'lasagne',
          recipeTitle: '',
        ),
        WeekTemplateEntry(
          day: DayOfWeek.tue,
          slot: MealSlot.lunch,
          recipeId: 'soppa',
          recipeTitle: '',
        ),
      ]);
    });
  });

  group('menuShareDishes', () {
    test('reads menuSnapshot, and the old menu field on an older share', () {
      expect(
        menuShareDishes('s1', read(row()).toFirestore()).keys,
        containsAll(['Middag', 'Lunch']),
      );

      final legacy = menuShareDishes('s0', {
        'menu': {
          'Middag': [lasagne.toJson()],
        },
      });
      expect(legacy['Middag']!.single.title, 'Lasagne');
      expect(legacy['Middag']!.single.isMenuDish, isTrue);
    });
  });

  group('SocialMenuOperations.shareMenuWithFriends', () {
    late FakeFirebaseFirestore firestore;
    late SocialMenuOperations ops;

    setUp(() {
      firestore = FakeFirebaseFirestore();
      final friends = MockUnifiedFriendsService()
        ..setFriendsState(
          friends: [
            UserBuilder().withId('friend-1').withName('Erik').build(),
            UserBuilder().withId('friend-2').withName('Sara').build(),
          ],
        );
      final users = MockUserService();
      when(() => users.profileDisplayName).thenReturn('Anna');
      when(() => users.profileAvatarUrl).thenReturn(null);
      ops = SocialMenuOperations(
        filterShareRecipients: (ids) async => ids,
        firestore: firestore,
        friendsService: friends,
        permissionService: FakePermissionService()
          ..setPermissionState(
            currentUserId: 'sharer',
            userDisplayName: 'Anna',
          ),
        userService: users,
      );
    });

    test('puts the share in each recipient\'s inbox with its week', () async {
      final ok = await ops.shareMenuWithFriends(
        menu: menu,
        friendUserIds: ['friend-1', 'friend-2'],
        customTitle: 'Vecka 51',
        weekEntries: [_place(DayOfWeek.fri, MealSlot.middag, 'lasagne')],
      );

      expect(ok, isTrue);
      final share =
          (await firestore.collection('shared_content').get()).docs.single;
      final members = await share.reference.collection('members').get();
      expect(members.docs.map((d) => d.id).toSet(), {'friend-1', 'friend-2'});
      for (final m in members.docs) {
        expect(m.data()['userId'], m.id);
        expect(m.data()['addedBy'], 'sharer');
        expect(m.data()['role'], 'viewer');
        expect(m.data()['addedAt'], isA<int>());
      }
      final inbox = await firestore
          .collectionGroup('members')
          .where('userId', isEqualTo: 'friend-1')
          .get();
      expect(inbox.docs.single.reference.parent.parent!.id, share.id);
      expect(
        SharedMenu.fromFirestore(share.data(), share.id).templateEntries.single,
        const WeekTemplateEntry(
          day: DayOfWeek.fri,
          slot: MealSlot.middag,
          recipeId: 'lasagne',
          recipeTitle: '',
        ),
      );
    });
  });

  test('shareMenuWithFriends returns false and leaves no share when the '
      'member rows cannot be written', () async {
    final store = FakeFirebaseFirestore();
    final failing = _FailingFirestore();
    final batch = _FailingBatch();
    when(() => failing.collection(any())).thenAnswer(
      (i) => store.collection(i.positionalArguments.single as String),
    );
    // The share document goes in the first batch, the member rows in the
    // second; only the second may fail.
    final batches = <WriteBatch>[store.batch(), batch];
    when(failing.batch).thenAnswer((_) => batches.removeAt(0));
    when(() => batch.commit()).thenThrow(
      FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied'),
    );
    final friends = MockUnifiedFriendsService()
      ..setFriendsState(
        friends: [UserBuilder().withId('friend-1').withName('Erik').build()],
      );
    final users = MockUserService();
    when(() => users.profileDisplayName).thenReturn('Anna');
    when(() => users.profileAvatarUrl).thenReturn(null);
    final ops = SocialMenuOperations(
      filterShareRecipients: (ids) async => ids,
      firestore: failing,
      friendsService: friends,
      permissionService: FakePermissionService()
        ..setPermissionState(currentUserId: 'sharer', userDisplayName: 'Anna'),
      userService: users,
    );

    final ok = await ops.shareMenuWithFriends(
      menu: menu,
      friendUserIds: ['friend-1'],
      customTitle: 'Vecka 51',
    );

    expect(batches, isEmpty, reason: 'the second batch was reached');
    expect(ok, isFalse);
    expect((await store.collection('shared_content').get()).docs, isEmpty);
  });

  test('legacy menus skip invalid day keys and invalid dish lists', () {
    expect(
      menuShareDishes('old', {
        'menu': <Object, dynamic>{1: [], 'bad': 'not a list', 'ok': []},
      }).keys,
      ['ok'],
    );
  });

  group('addMenuShareMembersOrWithdraw', () {
    test(
      'a completed batch reports success and keeps its recipients',
      () async {
        final store = FakeFirebaseFirestore();
        final share = store.collection('shared_content').doc('s1');
        await share.set({'title': 'Week'});
        expect(
          await addMenuShareMembersOrWithdraw(
            store,
            share,
            sharerId: 'owner',
            recipientIds: ['friend'],
          ),
          isTrue,
        );
        expect(
          (await share.collection('members').doc('friend').get()).exists,
          isTrue,
        );
      },
    );
    test(
      'withdraws the share when the member rows cannot be written',
      () async {
        final store = FakeFirebaseFirestore();
        final share = store.collection('shared_content').doc('s1');
        await share.set({'title': 'Vecka 51'});
        final failing = _FailingFirestore();
        final batch = _FailingBatch();
        when(failing.batch).thenReturn(batch);
        when(() => batch.commit()).thenThrow(
          FirebaseException(
            plugin: 'cloud_firestore',
            code: 'permission-denied',
          ),
        );

        final ok = await addMenuShareMembersOrWithdraw(
          failing,
          share,
          sharerId: 'sharer',
          recipientIds: const ['friend-1'],
        );

        expect(ok, isFalse);
        expect((await share.get()).exists, isFalse);
      },
    );
  });
}
