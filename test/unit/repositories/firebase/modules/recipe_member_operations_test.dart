/// BUT-2682: a change of who a recipe is shared with, applied to the list the
/// server holds.
///
/// fake_cloud_firestore runs a transaction body straight through, so these
/// check what is decided and written, not how concurrent writes interleave.
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/models/permissions/resource_permission.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/firebase/modules/recipe_member_operations.dart';

import '../../../../test_support/base_unit_test.dart';

const _viewer = ResourcePermission.viewer;
const _editor = ResourcePermission.editor;
const _direct = [RecipeSocialData.directGrant];

RecipeSocialData _social(
  Map<String, ResourcePermission>? members, {
  Map<String, List<String>>? grants,
  List<String>? groups,
}) => RecipeSocialData(
  ownerId: 'owner',
  memberPermissions: members,
  grants: grants,
  categoryIds: groups,
);

RecipeSocialData _apply(
  RecipeSocialData server, {
  required RecipeSocialData from,
  required RecipeSocialData to,
}) => RecipeMemberOperations.applyTo(server, from: from, to: to);

void main() {
  setUpAll(() async {
    await BaseUnitTest.setupUnit();
  });

  group('applyTo', () {
    test('an unchanged copy changes nothing the server has since', () {
      // The copy still shows anna as a viewer and has never heard of bo.
      final copy = _social({'anna': _viewer});
      final server = _social(
        {'anna': _editor, 'bo': _viewer},
        grants: {'anna': _direct, 'bo': _direct},
        groups: ['g1'],
      );

      final result = _apply(server, from: copy, to: copy);

      expect(result.memberPermissions, {'anna': _editor, 'bo': _viewer});
      expect(result.grants, {'anna': _direct, 'bo': _direct});
      expect(result.categoryIds, ['g1']);
    });

    test('takes off who the user removed and nobody else', () {
      final result = _apply(
        _social(
          {'anna': _viewer, 'bo': _viewer},
          grants: {'anna': _direct, 'bo': _direct},
        ),
        from: _social({'anna': _viewer}, grants: {'anna': _direct}),
        to: _social({}, grants: {}),
      );

      expect(result.memberPermissions, {'bo': _viewer});
      expect(result.grants, {'bo': _direct});
    });

    test('a grant the user did not touch stays, also one with no member', () {
      final result = _apply(
        _social(
          {'anna': _viewer},
          grants: {'anna': _direct, 'elsewhere': _direct},
        ),
        from: _social({'anna': _viewer}),
        to: _social({'anna': _editor}),
      );

      expect(result.memberPermissions, {'anna': _editor});
      expect(result.grants, {'anna': _direct, 'elsewhere': _direct});
    });

    test('someone another device removed stays off when the user changes '
        'their permission', () {
      final result = _apply(
        _social({'bo': _viewer}),
        from: _social({'blocked': _viewer, 'bo': _viewer}),
        to: _social({'blocked': _editor, 'bo': _editor}),
      );

      expect(result.memberPermissions, {'bo': _editor});
    });

    test('an added member gets the wider of the two permissions', () {
      final result = _apply(
        _social({'anna': _editor, 'bo': _viewer}),
        from: _social({}),
        to: _social({'anna': _viewer, 'bo': _editor, 'cia': _viewer}),
      );

      expect(result.memberPermissions, {
        'anna': _editor,
        'bo': _editor,
        'cia': _viewer,
      });
    });

    test('taking a group off removes those who had only the group, but never '
        'the owner', () {
      const g1 = ['group:g1'];
      final result = _apply(
        _social(
          {'owner': _editor, 'late': _viewer, 'both': _viewer},
          grants: {
            'owner': g1,
            'late': g1,
            'both': [..._direct, ...g1],
          },
          groups: ['g1', 'g2'],
        ),
        from: _social({}, groups: ['g1']),
        to: _social({}, groups: []),
      );

      expect(result.memberPermissions?.keys, ['owner', 'both']);
      expect(result.grants?['both'], _direct);
      expect(result.grants?.containsKey('late'), isFalse);
      expect(result.categoryIds, ['g2']);
    });

    test('adding a group records it beside the reason already there', () {
      final result = _apply(
        _social({'anna': _viewer}, grants: {'anna': _direct}),
        from: _social({'anna': _viewer}, grants: {'anna': _direct}),
        to: _social(
          {'anna': _viewer},
          grants: {
            'anna': [..._direct, 'group:g1'],
          },
          groups: ['g1'],
        ),
      );

      expect(result.grants?['anna'], [..._direct, 'group:g1']);
      expect(result.categoryIds, ['g1']);
    });

    test('lists the server never had are not invented', () {
      final result = _apply(_social(null), from: _social({}), to: _social({}));

      expect(result.memberPermissions, isNull);
      expect(result.grants, isNull);
      expect(result.categoryIds, isNull);
    });

    test('removing the last one leaves empty lists, not the old ones', () {
      final shared = _social(
        {'anna': _viewer},
        grants: {'anna': _direct},
        groups: ['g1'],
      );

      final result = _apply(
        shared,
        from: shared,
        to: _social({}, grants: {}, groups: []),
      );

      expect(result.memberPermissions, isEmpty);
      expect(result.grants, isEmpty);
      expect(result.categoryIds, isEmpty);
    });
  });

  group('change', () {
    late FakeFirebaseFirestore fake;
    late RecipeMemberOperations operations;
    late List<String> capChecked;
    Object? ownerRefusal;

    setUp(() {
      fake = FakeFirebaseFirestore();
      capChecked = [];
      ownerRefusal = null;
      operations = RecipeMemberOperations(
        firestore: fake,
        checkOwner: (existing) async {
          final refusal = ownerRefusal;
          if (refusal != null) throw refusal;
        },
        checkCap: (id, data) {
          capChecked.add(id);
          if ((data?.memberPermissions?.length ?? 0) > 2) {
            throw StateError('cap');
          }
        },
      );
    });

    DocumentReference<Map<String, dynamic>> ref() =>
        fake.collection('recipes').doc('r1');

    Future<Map<String, dynamic>> stored() async => (await ref().get()).data()!;

    Future<void> seed({
      RecipeType type = RecipeType.personal,
      RecipeSocialData? social,
    }) => ref().set({
      ...Recipe(
        core: RecipeCore(
          id: 'r1',
          title: 'Gryta',
          description: '',
          mealType: 'Middag',
          ingredients: const ['linser'],
          instructions: const ['Koka'],
          createdAt: DateTime(2026, 10, 8),
          updatedAt: DateTime(2026, 10, 8),
          createdBy: 'owner',
        ),
        type: type,
        socialData: social,
      ).toFirestore(),
      'rev': 4,
    });

    test('shares a recipe not shared before without touching its content or '
        'revision', () async {
      await seed();
      final before = await stored();

      final result = await operations.change(
        ref(),
        from: null,
        to: _social({'anna': _viewer}, grants: {'anna': _direct}),
      );

      final after = await stored();
      expect(result.type, RecipeType.collaborative);
      expect(result.rev, 4);
      expect(result.socialData?.memberPermissions, {'anna': _viewer});
      expect(after['type'], RecipeType.collaborative.index);
      expect(after['socialData']['memberPermissions'], {'anna': _viewer.index});
      expect(after['core'], before['core']);
      expect(after['rev'], 4);
      expect(capChecked, ['r1']);
    });

    test(
      'applies the difference to the shared list the server holds',
      () async {
        await seed(
          type: RecipeType.collaborative,
          social: _social({'bo': _viewer}),
        );

        final result = await operations.change(
          ref(),
          from: _social({'blocked': _viewer}),
          to: _social({'blocked': _viewer, 'cia': _editor}),
        );

        expect(result.socialData?.memberPermissions, {
          'bo': _viewer,
          'cia': _editor,
        });
      },
    );

    test('refuses a recipe no longer shared and writes nothing', () async {
      await seed();
      final before = await stored();

      await expectLater(
        operations.change(
          ref(),
          from: _social({}),
          to: _social({'anna': _viewer}),
        ),
        throwsStateError,
      );
      expect(await stored(), before);
    });

    test('writes nothing when the owner check or the cap refuses', () async {
      await seed();
      final before = await stored();

      await expectLater(
        operations.change(
          ref(),
          from: null,
          to: _social({'a': _viewer, 'b': _viewer, 'c': _viewer}),
        ),
        throwsStateError,
      );
      ownerRefusal = const FormatException('not the owner');
      await expectLater(
        operations.change(ref(), from: null, to: _social({'a': _viewer})),
        throwsFormatException,
      );

      expect(await stored(), before);
    });

    test('a recipe that is gone is reported as not found', () async {
      await expectLater(
        operations.change(ref(), from: null, to: _social({'anna': _viewer})),
        throwsA(isA<ResourceNotFoundException>()),
      );
      expect((await ref().get()).exists, isFalse);
    });
  });
}
