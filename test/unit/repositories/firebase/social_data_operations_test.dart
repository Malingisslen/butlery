import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/core/extensions/iterable_extensions.dart';
import 'package:butlery/models/social/content_report.dart';
import 'package:butlery/models/social/content_type.dart';
import 'package:butlery/repositories/firebase/modules/comment_reactions_module.dart';
import 'package:butlery/repositories/firebase/modules/moderation_module.dart';
import 'package:butlery/repositories/firebase/modules/typing_module.dart';
import 'package:butlery/repositories/firebase/report_takedowns.dart';
import 'package:butlery/repositories/firestore_repository.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../test_support/fake_field_value_platform.dart';

void main() {
  setUpAll(installFakeFieldValuePlatform);
  late FakeFirebaseFirestore db;
  late FirestoreRepository store;

  setUp(() {
    db = FakeFirebaseFirestore();
    store = FirestoreRepository(firestore: db);
  });

  test(
    'a reaction toggles just the current member and skips an invalid map',
    () async {
      final module = CommentReactionsModule(store);
      final comment = db
          .collection(FirestoreCollections.recipeComments)
          .doc('c');
      expect(await module.read('c'), isEmpty);
      await comment.set({'reactions': 'invalid'});
      expect(await module.read('c'), isEmpty);
      await comment.set({
        'reactions': {
          'like': ['a'],
          'thanks': ['b'],
        },
      });
      await module.toggle('c', 'b', 'like');
      expect((await module.read('c'))['like'], unorderedEquals(['a', 'b']));
      await module.toggle('c', 'b', 'like');
      expect(await module.read('c'), {
        'like': ['a'],
        'thanks': ['b'],
      });
    },
  );

  test(
    'moderation checks the named user and clears an action only on request',
    () async {
      final module = ModerationModule(store);
      final users = db.collection(FirestoreCollections.users);
      await users.doc('a').set({'isMinor': true});
      await users.doc('b').set({'isMinor': false});
      expect(await module.isMinor('a'), isTrue);
      expect(await module.isMinor('b'), isFalse);
      expect(await module.isMinor('missing'), isFalse);
      final row = db.collection(FirestoreCollections.reports).doc('r');
      await row.set({
        'status': 'new',
        'moderatorAction': 'hold',
        'reporterId': 'a',
      });
      await module.setStatus('r', 'in_review');
      expect((await row.get()).data()?['moderatorAction'], 'hold');
      await module.setStatus(
        'r',
        'closed',
        motivation: 'checked',
        removeAction: true,
      );
      expect((await row.get()).data(), {
        'status': 'closed',
        'reporterId': 'a',
        'motivation': 'checked',
      });
    },
  );

  test('typing is scoped to participants across a query boundary', () async {
    final module = TypingModule(store);
    final ids = List.generate(kFirestoreWhereInLimit + 1, (i) => 'p$i');
    for (final id in [...ids, 'outside']) {
      await module.setTyping(id, 'room', true);
    }
    expect(await module.watchParticipants(const []).first, isEmpty);
    expect((await module.watchParticipants(['p0']).first).keys, ['p0']);
    final page = await module.watchParticipants([...ids, 'p0']).first;
    expect(page.keys, unorderedEquals(ids));
    await module.setTyping('p0', 'other', true);
    await module.setTyping('p0', 'room', false);
    final after = await module.watchParticipants(['p0']).first;
    expect((after['p0']!['typingIn'] as Map).keys, ['other']);
    await module.delete('p0');
    expect(await module.watchParticipants(['p0']).first, isEmpty);
  });

  ContentReport report(
    ContentType type, {
    ReportStatus status = ReportStatus.newReport,
    String? dishId,
    String? owner = 'owner',
  }) => ContentReport(
    id: 'r',
    reporterId: 'author',
    contentType: type,
    contentId: 'item',
    contentOwnerId: owner,
    reason: 'other',
    createdAt: DateTime.utc(2026),
    status: status,
    dishId: dishId,
  );

  test(
    'a closed report is refused and a non-profile cannot hide its owner',
    () async {
      final actions = ReportTakedowns(store);
      expect(
        actions.refusesClosed(
          report(ContentType.profile, status: ReportStatus.closed),
        ),
        isTrue,
      );
      expect(actions.refusesClosed(report(ContentType.profile)), isFalse);
      expect(await actions.hideProfile(report(ContentType.recipe)), isFalse);
      expect(
        await actions.hideProfile(report(ContentType.profile, owner: null)),
        isFalse,
      );
      expect(await actions.removeContent(report(ContentType.profile)), isFalse);
      expect(
        await actions.removeContent(report(ContentType.recipe, owner: '')),
        isFalse,
      );
    },
  );

  test(
    'recipe takedown removes the owner copy and trash but leaves other users alone',
    () async {
      final reports = db.collection(FirestoreCollections.reports);
      await reports.doc('r').set({'status': 'new'});
      final users = db.collection(FirestoreCollections.users);
      final live = users
          .doc('owner')
          .collection(FirestoreCollections.userRecipes)
          .doc('item');
      final trash = users
          .doc('owner')
          .collection(FirestoreCollections.userTrash)
          .doc('item');
      final unrelated = users
          .doc('other')
          .collection(FirestoreCollections.userRecipes)
          .doc('item');
      for (final ref in [live, trash, unrelated]) {
        await ref.set({'title': 'Soup'});
      }
      expect(
        await ReportTakedowns(store).removeContent(report(ContentType.recipe)),
        isTrue,
      );
      expect((await live.get()).exists, isFalse);
      expect((await trash.get()).exists, isFalse);
      expect((await unrelated.get()).exists, isTrue);
      expect(
        (await reports.doc('r').get()).data()?['moderatorAction'],
        'content_removed',
      );
    },
  );

  test(
    'a menu takedown removes only the named dish and records no second removal',
    () async {
      final row = db.collection(FirestoreCollections.reports).doc('r');
      final menu = db
          .collection(FirestoreCollections.sharedContent)
          .doc('item');
      await row.set({'status': 'new'});
      await menu.set({
        'menuSnapshot': {
          'day': [
            {'id': 'one'},
            {'id': 'two'},
          ],
        },
      });
      final actions = ReportTakedowns(store);
      final complaint = report(ContentType.menuDish, dishId: 'one');
      expect(await actions.removeContent(complaint), isTrue);
      expect((await menu.get()).data()?['menuSnapshot'], {
        'day': [
          {'id': 'two'},
        ],
      });
      expect((await row.get()).data()?['moderatorAction'], 'content_removed');
      expect(await actions.removeContent(complaint), isFalse);
    },
  );

  test(
    'hiding a profile updates the owner and records the decision together',
    () async {
      final row = db.collection(FirestoreCollections.reports).doc('r');
      final profiles = db.collection(FirestoreCollections.publicProfiles);
      final owner = profiles.doc('owner');
      await row.set({'status': 'new'});
      await owner.set({'isHidden': false});
      await profiles.doc('author').set({'isHidden': false});
      final actions = ReportTakedowns(store);
      expect(await actions.hideProfile(report(ContentType.profile)), isTrue);
      final hidden = (await owner.get()).data()!;
      expect(hidden['isHidden'], isTrue);
      expect(hidden['hiddenAt'], isNotNull);
      expect((await row.get()).data()?['moderatorAction'], 'profile_hidden');
      expect((await profiles.doc('author').get()).data()?['isHidden'], isFalse);
    },
  );

  test('an absent dish id or malformed menu never records success', () async {
    final actions = ReportTakedowns(store);
    final row = db.collection(FirestoreCollections.reports).doc('r');
    final menu = db.collection(FirestoreCollections.sharedContent).doc('item');
    await row.set({'status': 'new'});
    for (final id in <String?>[null, '']) {
      expect(
        await actions.removeContent(report(ContentType.menuDish, dishId: id)),
        isFalse,
      );
    }
    final complaint = report(ContentType.menuDish, dishId: 'one');
    expect(await actions.removeContent(complaint), isFalse);
    await menu.set({'menuSnapshot': 'invalid'});
    expect(await actions.removeContent(complaint), isFalse);
    expect((await menu.get()).data(), {'menuSnapshot': 'invalid'});
    expect((await row.get()).data(), {'status': 'new'});
  });
}
