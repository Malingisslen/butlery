import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tag_result_choice.dart';
import 'package:butlery/models/tagging/tagger_version.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;

void main() {
  final early = DateTime.utc(2026, 12, 1);
  final late = DateTime.utc(2026, 12, 20);
  const newer = '99.0.0';

  TagResult tagged(
    String? version, {
    DateTime? at,
    TriState milk = TriState.contains,
  }) => TagResult(
    tags: const {'pasta'},
    allergenStatus: {'mjölk': milk},
    dietaryStatus: const {},
    coverage: 1,
    generatedAt: early,
    generatorVersion: version,
    ingredientsAt: at,
  );

  group('compareTaggerVersions', () {
    test('reads the parts as numbers', () {
      expect(compareTaggerVersions('2.4.10', '2.4.9'), greaterThan(0));
      expect(compareTaggerVersions('2.4', '2.4.0'), 0);
      expect(compareTaggerVersions('2.4.24', '3.0.0'), lessThan(0));
    });
  });

  group('needsRetagging and isFromNewerTagger', () {
    final rows = <(String?, bool, bool)>[
      (kTagGeneratorVersion, false, false),
      (newer, false, true),
      ('1.0.0', true, false),
      ('stale-properties@$newer', true, true),
      ('stale-properties@$kTagGeneratorVersion', true, false),
      ('stale-properties', true, false),
      ('stale-ingredient', true, false),
      ('outdated', true, false),
      ('failed', true, false),
      ('pending', true, false),
      ('empty', true, false),
      ('lookup_timeout', true, false),
      ('$kTagGeneratorVersion-phase1', true, false),
      ('$newer-phase1', true, true),
      ('all_unknown@$kTagGeneratorVersion', true, false),
      ('', true, false),
      (null, true, false),
    ];
    for (final (version, retag, isNewer) in rows) {
      test('"$version"', () {
        final result = tagged(version);
        expect(result.needsRetagging, retag);
        expect(result.isFromNewerTagger, isNewer);
      });
    }
  });

  test('cores that differ only in baked-in parts are not the same food', () {
    Map<String, dynamic> core([List<Object>? parts]) => {
      'ingredients': ['2 dl mjöl'],
      'embeddedParts': ?parts,
    };
    final part = {
      'title': 'Sås',
      'ingredients': ['1 dl grädde'],
    };

    expect(isSameFood(core([part]), core([part])), isTrue);
    expect(isSameFood(core([part]), core()), isFalse);
    expect(
      isSameFood(
        core([part]),
        core([
          {
            ...part,
            'ingredients': ['1 dl mjölk'],
          },
        ]),
      ),
      isFalse,
    );
  });

  group('keptTagResult', () {
    final fresh = tagged(kTagGeneratorVersion, at: late, milk: TriState.free);

    test('takes the new one over an older tagger, a mark and nothing', () {
      for (final stored in [
        null,
        tagged('1.0.0'),
        tagged('failed'),
        tagged(kTagGeneratorVersion, at: early),
        tagged('stale-properties', at: early),
      ]) {
        expect(
          keptTagResult(stored: stored, fresh: fresh, sameRows: true),
          same(fresh),
          reason: '${stored?.generatorVersion}',
        );
      }
    });

    test('keeps a newer tagger\'s, marked or not (BUT-2709)', () {
      for (final version in [newer, 'stale-properties@$newer']) {
        final stored = tagged(version, at: early);
        expect(
          keptTagResult(stored: stored, fresh: fresh, sameRows: true),
          same(stored),
        );
      }
    });

    test('keeps one built on newer ingredients (BUT-2710)', () {
      final stored = tagged(kTagGeneratorVersion, at: late);
      for (final at in [null, early]) {
        expect(
          keptTagResult(
            stored: stored,
            fresh: tagged(kTagGeneratorVersion, at: at, milk: TriState.free),
            sameRows: true,
          ),
          same(stored),
        );
      }
    });

    test('keeps an answer when the lookup did not reach one', () {
      final stored = tagged('1.0.0');
      for (final version in ['failed', 'lookup_timeout', 'lookup_error']) {
        expect(
          keptTagResult(
            stored: stored,
            fresh: tagged(version, milk: TriState.unknown),
            sameRows: true,
          ),
          same(stored),
        );
      }
    });

    test('changed rows get the new one, failed too', () {
      final failed = TagResult.failed();
      final stored = tagged(newer, at: early);
      expect(
        keptTagResult(stored: stored, fresh: fresh, sameRows: false),
        same(fresh),
      );
      expect(
        keptTagResult(stored: stored, fresh: failed, sameRows: false),
        same(failed),
      );
    });

    test('changed rows tagged from ingredients older than the mark keep the '
        'mark, so nothing reads as free', () {
      final stored = tagged(
        kTagGeneratorVersion,
        at: early,
      ).marked(staleAt: late);
      final kept = keptTagResult(
        stored: stored,
        fresh: tagged(kTagGeneratorVersion, at: early, milk: TriState.free),
        sameRows: false,
      );
      expect(kept.needsRetagging, isTrue);
      expect(kept.staleAt, late);
      expect(kept.generatorVersion, 'stale-properties@$kTagGeneratorVersion');
      expect(
        keptTagResult(stored: stored, fresh: fresh, sameRows: false),
        same(fresh),
      );

      // The first try over the new rows failed, and the next one is as old.
      final failed = keptTagResult(
        stored: stored,
        fresh: TagResult.failed(),
        sameRows: false,
      );
      expect(failed.hasFailed, isTrue);
      expect(
        keptTagResult(
          stored: failed,
          fresh: tagged(kTagGeneratorVersion, at: early, milk: TriState.free),
          sameRows: true,
        ).needsRetagging,
        isTrue,
      );
    });

    test('a browser keeps whole milliseconds and a phone microseconds, and '
        'neither counts as older than the other', () {
      final phone = late.add(const Duration(microseconds: 400));
      expect(tagged(newer, at: late).isBuiltBefore(phone), isFalse);
    });
  });

  test('both times survive Firestore and JSON', () {
    final marked = tagged(newer, at: early).marked(staleAt: late);
    for (final read in [
      TagResult.fromFirestore(marked.toFirestore()),
      TagResult.fromJson(marked.toJson()),
    ]) {
      expect(read.ingredientsAt!.isAtSameMomentAs(early), isTrue);
      expect(read.staleAt!.isAtSameMomentAs(late), isTrue);
      expect(read.generatorVersion, 'stale-properties@$newer');
      expect(read, marked);
    }
  });

  test('the device keeps the times with their zone', () {
    final json = tagged(
      newer,
      at: early.toLocal(),
    ).marked(staleAt: late.toLocal()).toJson();
    expect(json['ingredientsAt'], endsWith('Z'));
    expect(json['staleAt'], endsWith('Z'));
  });
}
