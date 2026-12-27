/// The three-way merge of a household week (BUT-2561 del 2b): my edit laid on
/// top of a save someone else made first, dish by dish and meal by meal, the
/// later save winning where both changed the same thing, and every comparison
/// blind to who changed what.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/household_week_merge.dart';

import 'household_week_merge_fixtures.dart';

const _me = mergeMe;
const _them = mergeThem;
const _by = stampBy;
const _dish = mergeDish;
const _week = mergeWeek;
const _show = showDish;
const _boxOf = mergeBoxOf;

const _mon = DayOfWeek.mon;
const _tue = DayOfWeek.tue;
const _wed = DayOfWeek.wed;
const _thu = DayOfWeek.thu;
const _lunch = MealSlot.lunch;
const _middag = MealSlot.middag;
const _ovrigt = MealSlot.ovrigt;

final _base = _week([
  _dish('d-mon', _mon, _middag, 'pasta', changed: _by(_them, -60)),
  _dish('d-tue', _tue, _middag, 'soppa', changed: _by(_me, -50)),
  _dish('d-wed', _wed, _lunch, 'sallad'),
]);

/// [_base] as the next revision, with its dishes replaced by [entries].
WeeklyMenuPlan _edit(
  List<WeeklyMenuPlanEntry> entries, {
  String rev = 'rev-x',
  Map<DayOfWeek, Map<MealSlot, List<String>>>? presence,
  Map<DayOfWeek, Map<MealSlot, List<String>>>? away,
  Map<DayOfWeek, Map<MealSlot, int>>? counts,
  Map<BoxSlot, Lunchbox>? boxes,
  WeeklyMenuPlan? from,
}) {
  final b = from ?? _base;
  return _week(
    entries,
    rev: rev,
    baseRev: b.revId,
    presence: presence ?? b.presenceBySlot,
    away: away ?? b.awayBySlot,
    counts: counts ?? b.eaterCounts,
    boxes: boxes ?? b.lunchboxes,
  );
}

/// The base's dish [id], or [replacement] in its place.
List<WeeklyMenuPlanEntry> _baseWith({
  Map<String, WeeklyMenuPlanEntry?> replace = const {},
  List<WeeklyMenuPlanEntry> add = const [],
}) => [
  for (final e in _base.entries)
    if (replace.containsKey(e.id)) ?replace[e.id] else e,
  ...add,
];

List<String> _dishes(WeeklyMenuPlan plan) =>
    [for (final e in plan.entries) _show(e)]..sort();

Lunchbox _leftovers(DayOfWeek from, {int portions = 1}) => Lunchbox(
  source: LunchboxSource.leftovers,
  fromDay: from,
  portions: portions,
);

WeekMergeResult _merge(
  WeeklyMenuPlan? base,
  WeeklyMenuPlan mine,
  WeeklyMenuPlan theirs, {
  bool Function(String)? suitsLunchbox,
}) => HouseholdWeekMerge.merge(
  base: base,
  mine: mine,
  theirs: theirs,
  suitsLunchbox: suitsLunchbox,
);

void main() {
  group('the table', () {
    test('only I changed something: mine', () {
      final mine = _edit(
        _baseWith(add: [_dish('n1', _thu, _middag, 'tacos')]),
        rev: 'rev-mine',
      );
      final theirs = _edit(_base.entries, rev: 'rev-theirs');
      final r = _merge(_base, mine, theirs);
      expect(_dishes(r.plan), _dishes(mine));
      expect(r.outcome, HouseholdMergeOutcome.merged);
      expect(r.overridden, isEmpty);
    });

    test('only they changed something: theirs', () {
      final theirs = _edit(
        _baseWith(replace: {'d-tue': null}),
        rev: 'rev-theirs',
      );
      final r = _merge(_base, _edit(_base.entries), theirs);
      expect(_dishes(r.plan), _dishes(theirs));
      expect(r.outcome, HouseholdMergeOutcome.merged);
    });

    test('different dishes: both edits are in the week', () {
      final mine = _edit(
        _baseWith(replace: {'d-mon': _dish('d-mon', _mon, _middag, 'gryta')}),
      );
      final theirs = _edit(
        _baseWith(replace: {'d-tue': _dish('d-tue', _tue, _middag, 'paj')}),
        rev: 'rev-theirs',
      );
      final r = _merge(_base, mine, theirs);
      expect(_dishes(r.plan), [
        'd-mon:mon/middag/gryta',
        'd-tue:tue/middag/paj',
        'd-wed:wed/lunch/sallad',
      ]);
      expect(r.outcome, HouseholdMergeOutcome.merged);
    });

    test('the same dish: the later save, mine, wins (Malin 8 Dec)', () {
      final mine = _edit(
        _baseWith(replace: {'d-mon': _dish('d-mon', _mon, _middag, 'gryta')}),
      );
      final theirsDish = _dish('d-mon', _mon, _middag, 'lasagne');
      final theirs = _edit(
        _baseWith(replace: {'d-mon': theirsDish}),
        rev: 'rev-theirs',
      );
      final r = _merge(_base, mine, theirs);
      expect(_dishes(r.plan), contains('d-mon:mon/middag/gryta'));
      expect(_dishes(r.plan), isNot(contains('d-mon:mon/middag/lasagne')));
      expect(r.outcome, HouseholdMergeOutcome.sameDish);
      expect(r.overridden.map(_show), ['d-mon:mon/middag/lasagne']);
    });

    group('a choice on a dish', () {
      const margarin = EntryVariant(
        ingredientIndex: 0,
        lineHash: '0123456789abcdef',
        chosen: 'margarin',
        reasonKey: 'mjölk',
        auto: true,
      );
      WeeklyMenuPlanEntry monWith(List<EntryVariant> variants) =>
          _base.entries.first.copyWith(variants: variants);

      test('a change only to the choices is a change to the dish', () {
        expect(
          HouseholdWeekMerge.sameEntry(_base.entries.first, monWith(const [])),
          isTrue,
        );
        expect(
          HouseholdWeekMerge.sameEntry(
            _base.entries.first,
            monWith(const [margarin]),
          ),
          isFalse,
        );
      });

      test('the side that changed the choice keeps it', () {
        final mine = _edit(
          _baseWith(
            replace: {
              'd-mon': monWith(const [margarin]),
            },
          ),
        );
        final theirs = _edit(
          _baseWith(
            replace: {'d-tue': _dish('d-tue', _tue, _middag, 'paj')},
          ),
          rev: 'rev-theirs',
        );
        final r = _merge(_base, mine, theirs);
        final mon = r.plan.entries.firstWhere((e) => e.id == 'd-mon');
        expect(mon.variants, [margarin]);
        expect(_dishes(r.plan), contains('d-tue:tue/middag/paj'));
        expect(r.outcome, HouseholdMergeOutcome.merged);
      });

      test('their choice stands when only they changed it', () {
        final theirs = _edit(
          _baseWith(
            replace: {
              'd-mon': monWith(const [margarin]),
            },
          ),
          rev: 'rev-theirs',
        );
        final r = _merge(_base, _edit(_base.entries), theirs);
        expect(
          r.plan.entries.firstWhere((e) => e.id == 'd-mon').variants,
          [margarin],
        );
      });
    });

    test('the same change by both is not a clash', () {
      final change = _dish('d-mon', _mon, _middag, 'gryta');
      final r = _merge(
        _base,
        _edit(_baseWith(replace: {'d-mon': change})),
        _edit(_baseWith(replace: {'d-mon': change}), rev: 'rev-theirs'),
      );
      expect(_dishes(r.plan), contains('d-mon:mon/middag/gryta'));
      expect(r.outcome, HouseholdMergeOutcome.merged);
    });

    test('two new dishes at the same middag are one dish: mine', () {
      final mine = _edit(
        _baseWith(add: [_dish('n-mine', _thu, _middag, 'tacos')]),
      );
      final theirs = _edit(
        _baseWith(add: [_dish('n-theirs', _thu, _middag, 'pizza')]),
        rev: 'rev-theirs',
      );
      final r = _merge(_base, mine, theirs);
      expect(_dishes(r.plan), contains('n-mine:thu/middag/tacos'));
      expect(_dishes(r.plan), isNot(contains('n-theirs:thu/middag/pizza')));
      expect(r.outcome, HouseholdMergeOutcome.sameDish);
      expect(r.overridden.map(_show), ['n-theirs:thu/middag/pizza']);
    });

    test('two new dishes at the same övrigt both stay', () {
      final r = _merge(
        _base,
        _edit(_baseWith(add: [_dish('n-mine', _thu, _ovrigt, 'bullar')])),
        _edit(
          _baseWith(add: [_dish('n-theirs', _thu, _ovrigt, 'kaka')]),
          rev: 'rev-theirs',
        ),
      );
      expect(
        _dishes(r.plan),
        containsAll(['n-mine:thu/ovrigt/bullar', 'n-theirs:thu/ovrigt/kaka']),
      );
      expect(r.outcome, HouseholdMergeOutcome.merged);
    });

    test('presence: different meals both stay, the same meal is mine', () {
      final mine = _edit(
        _base.entries,
        presence: {
          _mon: {
            _lunch: ['a'],
          },
          _tue: {
            _middag: ['a', 'b'],
          },
        },
        away: {
          _mon: {
            _lunch: ['b'],
          },
        },
      );
      final theirs = _edit(
        _base.entries,
        rev: 'rev-theirs',
        presence: {
          _wed: {
            _lunch: ['b'],
          },
          _tue: {
            _middag: ['b'],
          },
        },
        counts: {
          _wed: {_lunch: 4},
        },
      );
      final r = _merge(_base, mine, theirs);
      expect(r.plan.presentMemberIdsFor(_mon, _lunch), ['a']);
      expect(r.plan.presentMemberIdsFor(_wed, _lunch), ['b']);
      expect(r.plan.presentMemberIdsFor(_tue, _middag), ['a', 'b']);
      expect(r.plan.awayBySlot[_mon]?[_lunch], ['b']);
      expect(r.plan.eaterCountFor(_wed, _lunch), 4);
      expect(r.outcome, HouseholdMergeOutcome.sameDish);
    });

    test('a box I put at a lunch replaces the dish they put there', () {
      final base = _week([]);
      final mine = _edit(
        const [],
        from: base,
        boxes: {BoxSlots.lunch(_thu): _boxOf('gryta')},
      );
      final theirs = _edit(
        [_dish('n-theirs', _thu, _lunch, 'pizza')],
        from: base,
        rev: 'rev-theirs',
      );
      final r = _merge(base, mine, theirs);
      expect(r.plan.boxAt(_thu, _lunch)?.recipeId, 'gryta');
      expect(r.plan.entries, isEmpty);
      expect(r.outcome, HouseholdMergeOutcome.sameDish);
    });

    test('a dish I put at a lunch replaces the box they put there', () {
      final base = _week([]);
      final mine = _edit([_dish('n-mine', _thu, _lunch, 'pizza')], from: base);
      final theirs = _edit(
        const [],
        from: base,
        rev: 'rev-theirs',
        boxes: {BoxSlots.lunch(_thu): _boxOf('gryta')},
      );
      final r = _merge(base, mine, theirs);
      expect(_dishes(r.plan), ['n-mine:thu/lunch/pizza']);
      expect(r.plan.boxAt(_thu, _lunch), isNull);
      expect(r.outcome, HouseholdMergeOutcome.sameDish);
    });

    test('removed by them, moved by me: my move stands', () {
      final mine = _edit(
        _baseWith(replace: {'d-tue': _dish('d-tue', _thu, _middag, 'soppa')}),
      );
      final theirs = _edit(
        _baseWith(replace: {'d-tue': null}),
        rev: 'rev-theirs',
      );
      final r = _merge(_base, mine, theirs);
      expect(_dishes(r.plan), contains('d-tue:thu/middag/soppa'));
      expect(r.outcome, HouseholdMergeOutcome.sameDish);
    });

    test('removed by me, swapped by them: my removal stands', () {
      final mine = _edit(_baseWith(replace: {'d-tue': null}));
      final theirs = _edit(
        _baseWith(replace: {'d-tue': _dish('d-tue', _tue, _middag, 'paj')}),
        rev: 'rev-theirs',
      );
      final r = _merge(_base, mine, theirs);
      expect(r.plan.entries.map((e) => e.id), isNot(contains('d-tue')));
      expect(r.outcome, HouseholdMergeOutcome.sameDish);
      expect(r.overridden.map(_show), ['d-tue:tue/middag/paj']);
    });

    test('a difference in stamps alone is no change on either side', () {
      final restamped = [
        for (final e in _base.entries) e.withChanged(_by(_me, 5)),
      ];
      final theirs = _edit(
        _baseWith(replace: {'d-tue': _dish('d-tue', _tue, _middag, 'paj')}),
        rev: 'rev-theirs',
      );
      final r = _merge(_base, _edit(restamped), theirs);
      expect(_dishes(r.plan), _dishes(theirs));
      expect(r.outcome, HouseholdMergeOutcome.merged);
      expect(
        r.plan.entries.firstWhere((e) => e.id == 'd-mon').changed,
        _by(_them, -60),
        reason: 'an untouched dish keeps the stamp theirs carries, not mine',
      );

      final theirsRestamped = _edit(
        [for (final e in _base.entries) e.withChanged(_by(_them, 7))],
        rev: 'rev-theirs-2',
      );
      final mine = _edit(
        _baseWith(replace: {'d-mon': _dish('d-mon', _mon, _middag, 'gryta')}),
      );
      final again = _merge(_base, mine, theirsRestamped);
      expect(again.outcome, HouseholdMergeOutcome.merged);
      expect(_dishes(again.plan), contains('d-mon:mon/middag/gryta'));
    });

    test('theirs scrubbed by the server: untouched dishes keep no stamp', () {
      // The erasure cascade rewrites the week through the Admin SDK: the
      // stamps go, a new revId is minted, nothing else changes.
      final scrubbed = _edit(
        [for (final e in _base.entries) e.withChanged(null)],
        rev: 'rev-scrubbed',
      );
      final mine = _edit(
        _baseWith(replace: {'d-tue': _dish('d-tue', _tue, _middag, 'paj')}),
      );
      final r = _merge(_base, mine, scrubbed);
      expect(r.outcome, HouseholdMergeOutcome.merged);
      final byId = {for (final e in r.plan.entries) e.id: e};
      expect(byId['d-mon']!.changed, isNull);
      expect(byId['d-wed']!.changed, isNull);
      expect(byId['d-tue']!.recipeId, 'paj');
    });

    test('theirs saved by an app from del 1, with no stamps at all', () {
      final theirs = WeeklyMenuPlan.fromMap(
        'hh1_2026-W50',
        {
          ..._edit(
            _baseWith(add: [_dish('n-old', _thu, _middag, 'korv')]),
            rev: 'rev-old-app',
          ).toFirestore(),
          'entries': [
            for (final e in [
              ..._base.entries,
              _dish('n-old', _thu, _middag, 'korv'),
            ])
              e.toMap(),
          ],
        }..remove('lastChangedBy'),
      );
      final mine = _edit(
        _baseWith(replace: {'d-wed': _dish('d-wed', _wed, _lunch, 'wrap')}),
      );
      final r = _merge(_base, mine, theirs);
      expect(
        _dishes(r.plan),
        containsAll(['n-old:thu/middag/korv', 'd-wed:wed/lunch/wrap']),
      );
      expect(r.outcome, HouseholdMergeOutcome.merged);
    });

    test('entries that are not maps never reach the merge', () {
      // `safeObjectList` drops them when the week is read, so a stored
      // non-map entry is lost on the next save as it was before del 2.
      final raw = _edit(_base.entries, rev: 'rev-theirs').toFirestore();
      final theirs = WeeklyMenuPlan.fromMap('hh1_2026-W50', {
        ...raw,
        'entries': [
          ...(raw['entries'] as List),
          'not a map',
          42,
          null,
          ['a', 'list'],
          {'id': 7, 'day': [], 'slot': null},
        ],
      });
      final mine = _edit(
        _baseWith(add: [_dish('n1', _thu, _middag, 'tacos')]),
      );
      final r = _merge(_base, mine, theirs);
      expect(_dishes(r.plan), contains('n1:thu/middag/tacos'));
      for (final id in ['d-mon', 'd-tue', 'd-wed']) {
        expect(r.plan.entries.map((e) => e.id), contains(id));
      }
    });

    test('the merge is theirs as a revision, so the save builds on it', () {
      final theirs = _week(
        _base.entries,
        rev: 'rev-theirs',
        baseRev: _base.revId,
        contributors: const [_me, _them, 'user-third'],
      );
      final r = _merge(
        _base,
        _edit(_baseWith(add: [_dish('n1', _thu, _middag, 'tacos')])),
        theirs,
      );
      expect(r.plan.revId, 'rev-theirs');
      expect(r.plan.nextRevision().baseRevId, 'rev-theirs');
      expect(r.plan.contributorUserIds, contains('user-third'));
      expect(r.plan.createdAt, theirs.createdAt);
    });

    test('the boxes follow their middag again on the merged week', () {
      // They moved Monday's middag to Tuesday and their box followed; I
      // changed the box's portions. Mine wins the box, so without a second
      // follow it would point at a Monday with no middag.
      final base = _week(
        [_dish('m1', _mon, _middag, 'gryta')],
        boxes: {BoxSlots.lunch(_thu): _leftovers(_mon)},
      );
      final theirs = _edit(
        [_dish('m1', _tue, _middag, 'gryta')],
        from: base,
        rev: 'rev-theirs',
        boxes: {BoxSlots.lunch(_thu): _leftovers(_tue)},
      );
      final mine = _edit(
        base.entries,
        from: base,
        boxes: {BoxSlots.lunch(_thu): _leftovers(_mon, portions: 3)},
      );
      final unfollowed = _merge(base, mine, theirs);
      expect(unfollowed.plan.boxAt(_thu, _lunch)?.fromDay, _mon);
      final followed = _merge(base, mine, theirs, suitsLunchbox: (_) => true);
      final box = followed.plan.boxAt(_thu, _lunch)!;
      expect(box.fromDay, _tue);
      expect(box.portions, 3);
    });

    group('the base is not known', () {
      test('theirs stands and my dishes not in it are listed', () {
        final mine = _edit(
          _baseWith(
            replace: {'d-mon': _dish('d-mon', _mon, _middag, 'gryta')},
            add: [_dish('n1', _thu, _middag, 'tacos')],
          ),
        );
        final theirs = _edit(_base.entries, rev: 'rev-theirs');
        final r = _merge(null, mine, theirs);
        expect(_dishes(r.plan), _dishes(theirs));
        expect(r.outcome, HouseholdMergeOutcome.lost);
        expect(r.lost.map(_show), [
          'd-mon:mon/middag/gryta',
          'n1:thu/middag/tacos',
        ]);
      });

      test('the same recipe at the same meal counts as in it', () {
        final mine = _edit([_dish('mine-id', _mon, _middag, 'pasta')]);
        final theirs = _edit([
          _dish('their-id', _mon, _middag, 'pasta'),
        ], rev: 'rev-theirs');
        final r = _merge(null, mine, theirs);
        expect(r.lost, isEmpty);
        expect(r.outcome, HouseholdMergeOutcome.merged);
      });
    });
  });

  // BUT-2488: the stored week holds eight; a ninth left out unseen would show
  // a swapped dish as the written one.
  test('two people\'s swaps past the week\'s room: mine go back and are said '
      'to be lost', () {
    List<EntryVariant> swaps(int from, int count) => [
      for (var i = from; i < from + count; i++)
        EntryVariant(
          kind: EntryVariantKind.swap,
          ingredientIndex: i,
          lineHash: 'h$i',
          chosen: 'vara $i',
        ),
    ];
    WeeklyMenuPlan swapped(String id, List<EntryVariant> variants) => _edit([
      for (final e in _base.entries)
        e.id == id ? e.copyWith(variants: variants) : e,
    ], rev: 'rev-$id');
    final r = _merge(
      _base,
      swapped('d-mon', swaps(0, 6)),
      swapped('d-tue', swaps(4, 5)),
    );
    final byId = {for (final e in r.plan.entries) e.id: e};
    expect(byId['d-mon']!.variants, isEmpty);
    expect(byId['d-tue']!.variants, swaps(4, 5));
    expect(r.outcome, HouseholdMergeOutcome.lost);
    expect(r.lost.map((e) => e.id), ['d-mon']);

    final fits = _merge(
      _base,
      swapped('d-mon', swaps(0, 5)),
      swapped('d-tue', swaps(4, 5)),
    );
    expect(
      fits.plan.entries.expand((e) => e.variants),
      hasLength(kMaxHouseholdWeekVariants),
    );
    expect(fits.lost, isEmpty);
  });

  test(
    'a person\'s own week has room for more swaps than a household week',
    () {
      List<EntryVariant> swaps(int count) => [
        for (var i = 0; i < count; i++)
          EntryVariant(
            kind: EntryVariantKind.swap,
            ingredientIndex: i,
            lineHash: 'h$i',
            chosen: 'vara $i',
          ),
      ];
      WeeklyMenuPlan own(String swapped, int count) => WeeklyMenuPlan(
        id: 'own',
        userId: _me,
        weekStartDate: _base.weekStartDate,
        entries: [
          for (final e in _base.entries)
            e.id == swapped ? e.copyWith(variants: swaps(count)) : e,
        ],
        createdAt: _base.createdAt,
        updatedAt: _base.updatedAt,
      );
      const theirs = kMaxWeekVariants - kMaxHouseholdWeekVariants + 3;
      final r = _merge(
        own('', 0),
        own('d-mon', kMaxWeekVariants - theirs),
        own('d-tue', theirs),
      );
      expect(
        r.plan.entries.expand((e) => e.variants),
        hasLength(kMaxWeekVariants),
      );
      expect(r.lost, isEmpty);
    },
  );

  test('past the room, my dish never stays without its swaps', () {
    List<EntryVariant> swaps(int from, int count) => [
      for (var i = from; i < from + count; i++)
        EntryVariant(
          kind: EntryVariantKind.swap,
          ingredientIndex: i,
          lineHash: 'h$i',
          chosen: 'vara $i',
        ),
    ];
    final theirs = _edit([
      for (final e in _base.entries)
        e.id == 'd-tue' ? e.copyWith(variants: swaps(4, 5)) : e,
    ], rev: 'rev-theirs');

    final added = _merge(
      _base,
      _edit([
        ..._base.entries,
        _dish(
          'd-new',
          DayOfWeek.values.last,
          _middag,
          'paj',
        ).copyWith(variants: swaps(0, 6)),
      ]),
      theirs,
    );
    expect(added.plan.entries.map((e) => e.id), isNot(contains('d-new')));
    expect(added.lost.map((e) => e.id), ['d-new']);

    final before = _base.entries.firstWhere((e) => e.id == 'd-mon');
    final replaced = _merge(
      _base,
      _edit(
        _baseWith(
          replace: {
            'd-mon': _dish(
              'd-mon',
              _mon,
              _middag,
              'paj',
            ).copyWith(variants: swaps(0, 6)),
          },
        ),
      ),
      theirs,
    );
    final monday = replaced.plan.entries.firstWhere((e) => e.id == 'd-mon');
    expect(monday.recipeId, before.recipeId);
    expect(monday.variants, before.variants);
    expect(replaced.lost.map((e) => e.id), ['d-mon']);
  });

  group('two members change the same party (BUT-2546, H-122)', () {
    const sat = DayOfWeek.sat;
    const sun = DayOfWeek.sun;
    final base = _week(
      [
        _dish('main', sat, _middag, 'stek'),
        _dish('cake', sat, _ovrigt, 'tarta').withCourse(PartyCourse.dessert),
      ],
    ).copyWith(parties: {sat: const {}});

    WeeklyMenuPlan edit({
      WeekParties? parties,
      List<WeeklyMenuPlanEntry>? entries,
    }) => _edit(
      entries ?? base.entries,
      from: base,
    ).copyWith(parties: parties ?? base.parties);

    test('both needs hold', () {
      final r = _merge(
        base,
        edit(
          parties: {
            sat: {'nötter'},
          },
        ),
        edit(
          parties: {
            sat: {'gluten'},
          },
        ),
      );

      expect(r.plan.parties, {
        sat: {'nötter', 'gluten'},
      });
    });

    test('a need only one added holds, whoever saved last', () {
      final needs = edit(
        parties: {
          sat: {'nötter'},
        },
      );

      expect(_merge(base, needs, edit()).plan.parties, needs.parties);
      expect(_merge(base, edit(), needs).plan.parties, needs.parties);
    });

    test('a removed party goes when the other left it alone, and stays when '
        'the other changed it', () {
      final removed = base.withoutParty(sat);
      final gone = _merge(base, removed, edit());
      expect(gone.plan.parties, isEmpty);
      expect(gone.plan.entries.map((e) => e.id), ['main']);

      final kept = _merge(
        base,
        removed,
        edit(
          parties: {
            sat: {'ägg'},
          },
        ),
      );
      expect(kept.plan.parties, {
        sat: {'ägg'},
      });
    });

    test('a need added to a party the other moved goes with it, and stays on '
        'the old day too', () {
      final moved = edit(
        entries: [
          for (final e in base.entries) e.copyWith(day: sun),
        ],
        parties: {sun: const {}},
      );
      final added = edit(
        parties: {
          sat: {'nötter'},
        },
      );

      for (final r in [
        _merge(base, moved, added),
        _merge(base, added, moved),
      ]) {
        expect(r.plan.storedNeedsOn(sun), {'nötter'});
        expect(r.plan.storedNeedsOn(sat), {'nötter'});
      }
    });

    test('a need added while the other gave the party its main dish from '
        'another evening stays on the party\'s day', () {
      final noMain = _week([
        _dish('mon', _mon, _middag, 'paj'),
        ...base.partyExtrasOn(sat),
      ]).copyWith(parties: base.parties);
      final given =
          _edit([
                _dish('mon', sat, _middag, 'paj'),
                ...base.partyExtrasOn(sat),
              ], from: noMain)
              .copyWith(parties: base.parties)
              .withPartiesTraded(
                _mon,
                sat,
              );
      final added = _edit(noMain.entries, from: noMain).copyWith(
        parties: {
          sat: {'nötter'},
        },
      );

      for (final r in [
        _merge(noMain, given, added),
        _merge(noMain, added, given),
      ]) {
        expect(r.plan.parties, {
          sat: {'nötter'},
        });
        expect(r.plan.entryAt(sat, _middag)?.id, 'mon');
        expect(r.plan.partyExtrasOn(sat), hasLength(1));
      }
    });

    test('without a shared start my guests\' needs are not dropped', () {
      final mine =
          edit(
            parties: {
              sat: {'nötter'},
            },
          ).copyWith(
            eaterCounts: {
              sat: {_middag: 9},
            },
          );

      final r = _merge(null, mine, _week([_dish('x', _mon, _middag, 'paj')]));

      expect(r.plan.parties, {
        sat: {'nötter'},
      });
      expect(r.plan.eaterCountFor(sat, _middag), 9);
    });

    test('without a shared start a party their box took the evening of is '
        'reported lost', () {
      final mine = edit(entries: const [], parties: {sat: const {}});
      final r = _merge(
        null,
        mine,
        _edit(
          const [],
          from: base,
          boxes: {(day: sat, slot: _middag): _leftovers(_mon)},
        ).copyWith(parties: const {}),
      );

      expect(r.plan.isPartyOn(sat), isFalse);
      expect(r.outcome, HouseholdMergeOutcome.lost);
      expect(r.lost, isEmpty);
    });

    test('a party\'s middag never ends up as a box', () {
      final boxed = _edit(
        base.entries,
        from: base,
        boxes: {(day: sun, slot: _middag): _leftovers(_mon)},
      );
      final party = edit(parties: {sat: const {}, sun: const {}});

      final r = _merge(base, party, boxed);

      expect(r.plan.lunchboxes, isEmpty);
    });

    test('a changed need or part is a changed week', () {
      expect(HouseholdWeekMerge.sameContent(base, edit()), isTrue);
      expect(
        HouseholdWeekMerge.sameContent(
          base,
          edit(
            parties: {
              sat: {'soja'},
            },
          ),
        ),
        isFalse,
      );
      expect(
        HouseholdWeekMerge.sameEntry(
          base.entries.last,
          base.entries.last.withCourse(PartyCourse.side),
        ),
        isFalse,
      );
    });
  });
}
