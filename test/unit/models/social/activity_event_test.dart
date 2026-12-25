/// Tests for the ActivityEventType enum extension (BUT-407).
///
/// Focus: new types (`addedIngredient`, `startedCooking`) serialize
/// via `.name`, deserialize round-trip, and an event of an unknown type is
/// nothing at all rather than "cooked" (BUT-2525).
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:butlery/models/social/activity_event.dart';

void main() {
  group('ActivityEventType extension (BUT-407)', () {
    test('new types are present in .values', () {
      expect(
        ActivityEventType.values,
        contains(ActivityEventType.addedIngredient),
      );
      expect(
        ActivityEventType.values,
        contains(ActivityEventType.startedCooking),
      );
      // Existing types still there — no breaking removals.
      expect(ActivityEventType.values, contains(ActivityEventType.cooked));
      expect(ActivityEventType.values, contains(ActivityEventType.shared));
    });

    test('new types round-trip through .name / tryParse', () {
      for (final type in [
        ActivityEventType.addedIngredient,
        ActivityEventType.startedCooking,
        ActivityEventType.published,
      ]) {
        expect(
          ActivityEventType.tryParse(type.name),
          equals(type),
          reason: 'round-trip for ${type.name}',
        );
      }
    });

    test('published has the name the server writes and looks up', () {
      // PUBLISHED_TYPE in functions/src/recipes/published-activity.ts, both the
      // row's type and the key in activityFeedEventTypes.
      expect(ActivityEventType.published.name, 'published');
    });

    test('an unknown or missing type gives no event', () {
      for (final type in ['someFutureType', '', 'Published', null, 7]) {
        expect(
          ActivityEvent.tryFromMap('e', {
            'actorId': 'a',
            'type': type,
            'recipeId': 'r',
            'recipeTitle': 'Soppa',
          }),
          isNull,
          reason: '$type',
        );
      }
    });

    test(
      'ActivityEvent with a new type round-trips via toFirestore/fromMap',
      () {
        final event = ActivityEvent.create(
          actorId: 'alice',
          actorDisplayName: 'Alice',
          type: ActivityEventType.startedCooking,
          recipeId: 'recipe-1',
          recipeTitle: 'Köttbullar',
          extraData: {'groupId': 'g-1'},
        );

        final map = event.toFirestore();
        expect(
          map['type'],
          equals('startedCooking'),
          reason: 'serialises via .name — matches existing wire format',
        );

        final restored = ActivityEvent.tryFromMap(event.id, map)!;
        expect(restored.type, equals(ActivityEventType.startedCooking));
        expect(restored.actorId, equals('alice'));
        expect(restored.recipeTitle, equals('Köttbullar'));
        expect(restored.extraData['groupId'], equals('g-1'));
      },
    );

    test(
      'ActivityEvent with startedCooking / addedIngredient survive round-trip',
      () {
        for (final type in [
          ActivityEventType.startedCooking,
          ActivityEventType.addedIngredient,
        ]) {
          final event = ActivityEvent.create(
            actorId: 'u',
            actorDisplayName: 'U',
            type: type,
            recipeId: 'r',
            recipeTitle: 'T',
          );
          final restored = ActivityEvent.tryFromMap(
            event.id,
            event.toFirestore(),
          )!;
          expect(
            restored.type,
            equals(type),
            reason: 'round-trip for ${type.name}',
          );
        }
      },
    );
  });

  group('ActivityEvent.photoUrls getter (BUT-949)', () {
    ActivityEvent withExtra(Map<String, dynamic> extraData) => ActivityEvent(
      id: 'e1',
      actorId: 'a',
      actorDisplayName: 'A',
      type: ActivityEventType.cooked,
      recipeId: 'r',
      recipeTitle: 'T',
      extraData: extraData,
    );

    test('returns the album list as-is, filtering empty/blank entries', () {
      // feed_tab.dart gates the whole carousel on photoUrls.isNotEmpty, so a
      // blank entry slipping through would render a broken empty page.
      final event = withExtra({
        'photoUrls': ['a.jpg', '', '  ', 'b.jpg'],
      });

      expect(event.photoUrls, equals(['a.jpg', 'b.jpg']));
    });

    test(
      'falls back to the legacy singular photoUrl as a one-element list',
      () {
        // Events written before albums existed only carry the singular cover —
        // the carousel must still render that one photo.
        final event = withExtra({'photoUrl': 'cover.jpg'});

        expect(event.photoUrls, equals(['cover.jpg']));
      },
    );

    test('returns const [] when neither photoUrls nor photoUrl is present', () {
      // A no-photo event (e.g. a share) must report an empty album so the
      // feed suppresses the carousel entirely.
      expect(withExtra(const {}).photoUrls, isEmpty);
    });

    test('falls back to the cover when photoUrls is present but all-blank', () {
      // A corrupt/empty list must not shadow a valid legacy cover.
      final event = withExtra({
        'photoUrls': ['', '  '],
        'photoUrl': 'cover.jpg',
      });

      expect(event.photoUrls, equals(['cover.jpg']));
    });
  });

  group('ActivityEvent.recipeImageUrl getter', () {
    ActivityEvent withExtra(Map<String, dynamic> extraData) => ActivityEvent(
      id: 'e1',
      actorId: 'a',
      actorDisplayName: 'A',
      type: ActivityEventType.shared,
      recipeId: 'r',
      recipeTitle: 'T',
      extraData: extraData,
    );

    test('returns the stored recipe image url', () {
      expect(
        withExtra({'recipeImageUrl': 'https://x.invalid/r.jpg'}).recipeImageUrl,
        'https://x.invalid/r.jpg',
      );
    });

    test('is null when absent, empty or blank', () {
      expect(withExtra(const {}).recipeImageUrl, isNull);
      expect(withExtra({'recipeImageUrl': ''}).recipeImageUrl, isNull);
      expect(withExtra({'recipeImageUrl': '  '}).recipeImageUrl, isNull);
    });
  });

  group('a published row (BUT-2525)', () {
    ActivityEvent row(Object? extraData) => ActivityEvent.tryFromMap('p', {
      'actorId': 'anna',
      'actorDisplayName': 'Anna',
      'type': 'published',
      'recipeId': 'r2',
      'recipeTitle': 'Paj',
      'extraData': extraData,
      'createdAt': Timestamp.fromDate(DateTime.utc(2026, 12, 25)),
    })!;

    test('lists its recipes newest first', () {
      final at = DateTime.utc(2026, 12, 25, 9);
      final recipes = row({
        'recipes': [
          {
            'id': 'r1',
            'title': 'Soppa',
            'imageUrl': 'https://x/1.jpg',
            'publishedAt': Timestamp.fromDate(at),
          },
          {'id': 'r2', 'title': 'Paj', 'imageUrl': null},
        ],
      }).publishedRecipes;

      expect(recipes.map((r) => r.id), ['r2', 'r1']);
      expect(recipes.first.imageUrl, isNull);
      expect(recipes.last.imageUrl, 'https://x/1.jpg');
      expect(recipes.last.publishedAt!.isAtSameMomentAs(at), isTrue);
    });

    test('leaves out entries it cannot read and keeps the rest', () {
      final recipes = row({
        'recipes': [
          'text',
          null,
          {'id': 7, 'title': 'Fel id'},
          {'id': '', 'title': 'Tomt id'},
          {'id': 'utan-titel'},
          {'id': 'r1', 'title': 'Soppa', 'imageUrl': 3, 'publishedAt': 'x'},
        ],
      }).publishedRecipes;

      expect(recipes.single.id, 'r1');
      expect(recipes.single.imageUrl, isNull);
    });

    test('names its newest recipe when the list cannot be read', () {
      for (final extraData in [
        null,
        'text',
        <String, dynamic>{},
        {'recipes': 'text'},
        {'recipes': <Object>[]},
      ]) {
        final recipes = row(extraData).publishedRecipes;
        expect(recipes.single.id, 'r2', reason: '$extraData');
        expect(recipes.single.title, 'Paj');
      }
    });
  });
}
