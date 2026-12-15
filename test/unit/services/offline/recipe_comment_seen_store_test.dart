import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/models/recipe_comment.dart';
import 'package:butlery/services/offline/recipe_comment_seen_store.dart';
import 'package:butlery/widgets/recipe/recipe_waiting_count.dart';

RecipeComment _comment(
  String author,
  DateTime at, {
  bool deleted = false,
}) => RecipeComment(
  id: '$author-${at.millisecondsSinceEpoch}',
  recipeId: 'r1',
  authorId: author,
  authorDisplayName: author,
  text: 'text',
  createdAt: at,
  isDeleted: deleted,
);

void main() {
  const store = RecipeCommentSeenStore();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('RecipeCommentSeenStore', () {
    test('has no marker before anything is stored', () async {
      expect(await store.lastSeen('u1', 'r1'), isNull);
    });

    test('keeps a marker per account and recipe', () async {
      final t = DateTime.fromMillisecondsSinceEpoch(1700000000000);
      await store.markSeen('u1', 'r1', t);
      expect(await store.lastSeen('u1', 'r1'), t);
      expect(await store.lastSeen('u1', 'r2'), isNull);
      expect(await store.lastSeen('u2', 'r1'), isNull);
    });

    test('clearAll removes every account', () async {
      final t = DateTime.fromMillisecondsSinceEpoch(1700000000000);
      await store.markSeen('u1', 'r1', t);
      await store.markSeen('u2', 'r1', t);
      await RecipeCommentSeenStore.clearAll();
      expect(await store.lastSeen('u1', 'r1'), isNull);
      expect(await store.lastSeen('u2', 'r1'), isNull);
    });

    test('a corrupt value reads as no marker and does not throw', () async {
      SharedPreferences.setMockInitialValues({
        '${RecipeCommentSeenStore.keyPrefix}u1': 'not json',
      });
      expect(await store.lastSeen('u1', 'r1'), isNull);
    });

    test('the stored map is bounded', () async {
      for (var i = 0; i < RecipeCommentSeenStore.maxEntries + 5; i++) {
        await store.markSeen(
          'u1',
          'r$i',
          DateTime.fromMillisecondsSinceEpoch(1000 + i),
        );
      }
      expect(await store.lastSeen('u1', 'r0'), isNull);
      expect(
        await store.lastSeen('u1', 'r${RecipeCommentSeenStore.maxEntries + 4}'),
        isNotNull,
      );
    });
  });

  group('RecipeWaitingCount', () {
    final seen = DateTime.utc(2026, 12, 1);
    final after = DateTime.utc(2026, 12, 2);
    final before = DateTime.utc(2026, 11, 30);

    int count({
      int suggestions = 0,
      bool share = false,
      List<RecipeComment> comments = const [],
      DateTime? lastSeen,
    }) => RecipeWaitingCount.of(
      suggestions: suggestions,
      shareRequestPending: share,
      comments: comments,
      ownUserId: 'me',
      lastSeen: lastSeen,
    );

    test('is zero when nothing waits', () {
      expect(count(lastSeen: seen), 0);
    });

    test('adds suggestions, an open share request and unread comments', () {
      expect(
        count(
          suggestions: 2,
          share: true,
          comments: [_comment('other', after)],
          lastSeen: seen,
        ),
        4,
      );
    });

    test('does not count own, older or deleted comments', () {
      expect(
        count(
          comments: [
            _comment('me', after),
            _comment('other', before),
            _comment('other', after, deleted: true),
          ],
          lastSeen: seen,
        ),
        0,
      );
    });

    test('counts no comment without a marker', () {
      expect(count(comments: [_comment('other', after)]), 0);
    });
  });
}
