// Den smarta rutan del 1 (2026-12-04): allergy words in the week's wish must
// reach every dish. One test per finding, so none can come back.
import 'dart:math';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../infrastructure/factories/recipe_factory.dart';
import '../../test_support/base_unit_test.dart';

Recipe _dish(
  String id, {
  TriState? nuts,
  TriState? gluten,
  Set<String> tags = const {},
  Map<String, TriState> diet = const {},
  bool untagged = false,
}) {
  final base = RecipeFactory.build(id: id, title: id, mealType: 'middag');
  if (untagged) return base;
  final tagResult = TagResult(
    tags: tags,
    allergenStatus: {'nötter': ?nuts, 'gluten': ?gluten},
    dietaryStatus: diet,
    coverage: 1.0,
    generatedAt: DateTime(2026),
    generatorVersion: kTagGeneratorVersion,
  );
  return Recipe(
    core: base.core.copyWith(tagResult: tagResult),
    type: base.type,
  );
}

List<Recipe> _all(Map<String, List<Recipe>> menu) => [
  for (final dishes in menu.values) ...dishes,
];

void main() {
  setUpAll(() async {
    await BaseUnitTest.setupUnit();
  });

  // A Monday, so "the rest of the week" is all seven days.
  final monday = DateTime(2026, 11, 30, 12);

  MenuService service({Set<int>? dinnerDays}) => MenuService(
    lexiconProvider: const CodeLexiconProvider(),
    random: Random(7),
    usualDinnerDays: dinnerDays == null ? null : () => dinnerDays,
  );

  final safe = [
    for (var i = 0; i < 8; i++) _dish('safe$i', nuts: TriState.free),
  ];
  final nutty = [
    for (var i = 0; i < 8; i++) _dish('nut$i', nuts: TriState.contains),
  ];

  group('"nötfritt" after a comma covers the whole week', () {
    for (final prompt in [
      '5 middagar, nötfritt',
      '5 middagar, nötfria',
      '5 middagar nötfritt',
      '5 middagar, nötallergi',
      '5 middagar, allergisk mot nötter',
    ]) {
      test(prompt, () async {
        final menu = await withClock(
          Clock.fixed(monday),
          () => service().generateMenuFromPrompt(prompt, [...safe, ...nutty]),
        );
        final dishes = _all(menu);
        expect(dishes, hasLength(5), reason: 'five dishes, not six');
        expect(dishes.map((r) => r.id), everyElement(startsWith('safe')));
      });
    }
  });

  group('a wish without a count gets the usual week with the change', () {
    test('"utan nötter" alone makes one middag per day left', () async {
      final menu = await withClock(
        Clock.fixed(monday),
        () => service().generateMenuFromPrompt('utan nötter', [
          ...safe,
          ...nutty,
        ]),
      );
      final dishes = _all(menu);
      expect(dishes, hasLength(7));
      expect(dishes.map((r) => r.id), everyElement(startsWith('safe')));
    });

    test('"nötfritt" alone follows the usual middag days', () async {
      final menu = await withClock(
        Clock.fixed(monday),
        () => service(
          dinnerDays: {1, 2, 3, 4, 5},
        ).generateMenuFromPrompt('nötfritt', [...safe, ...nutty]),
      );
      expect(_all(menu), hasLength(5));
      expect(_all(menu).map((r) => r.id), everyElement(startsWith('safe')));
    });

    test('a shared menu fills every day left, not this user\'s usual '
        'week', () async {
      final menu = await withClock(
        Clock.fixed(monday),
        () => service(dinnerDays: {1, 2, 3, 4, 5})
            .generateMenuFromPromptWithoutRules('utan nötter', [
              ...safe,
              ...nutty,
            ]),
      );
      expect(_all(menu), hasLength(7));
      expect(_all(menu).map((r) => r.id), everyElement(startsWith('safe')));
    });

    test('the chips read the same dishes as generation', () async {
      final parsed = await withClock(
        Clock.fixed(monday),
        () => service().parsePrompt('utan nötter'),
      );
      expect(parsed!.slotRequests.single.totalCount, 7);
    });

    test('a wish with nothing understood still makes no menu', () async {
      final menu = await withClock(
        Clock.fixed(monday),
        () => service().generateMenuFromPrompt('mormor kommer', safe),
      );
      expect(menu, isEmpty);
    });
  });

  group('a time limit with no dishes named reaches the usual week', () {
    Recipe timed(String id, int minutes, TriState nuts) {
      final dish = _dish(id, nuts: nuts);
      return Recipe(
        core: dish.core.copyWith(timeMinutes: minutes),
        type: dish.type,
      );
    }

    final pool = [
      for (var i = 0; i < 8; i++) timed('quick-safe$i', 15, TriState.free),
      for (var i = 0; i < 8; i++) timed('slow-safe$i', 60, TriState.free),
      for (var i = 0; i < 8; i++) timed('quick-nut$i', 15, TriState.contains),
    ];

    test('"nötfritt, max 20 min" makes the week quick and nut-free', () async {
      final menu = await withClock(
        Clock.fixed(monday),
        () => service().generateMenuFromPrompt('nötfritt, max 20 min', pool),
      );
      final ids = _all(menu).map((r) => r.id);
      expect(ids, hasLength(7));
      expect(ids, everyElement(startsWith('quick-safe')));
    });

    test('"under 30 minuter" alone makes the usual week, all quick', () async {
      final parsed = await withClock(
        Clock.fixed(monday),
        () => service().parsePrompt('under 30 minuter'),
      );
      expect(parsed!.weekMaxTimeMinutes, 30);
      final menu = await withClock(
        Clock.fixed(monday),
        () => service().generateMenuFromPrompt('under 30 minuter', pool),
      );
      expect(_all(menu), hasLength(7));
      expect(_all(menu).map((r) => r.core.timeMinutes), everyElement(15));
    });
  });

  test('"5 middagar, max 20 min" keeps the time limit', () async {
    final parsed = await service().parsePrompt('5 middagar, max 20 min');
    final subs = parsed!.slotRequests.single.subRequests;
    expect(subs.map((c) => c.maxTimeMinutes), everyElement(20));
    expect(parsed.slotRequests.single.totalCount, 5);
  });

  test('a soft allergy wish never falls back to dishes with nuts', () async {
    const wish = '3 middagar varav helst nötfria';
    final parsed = await service().parsePrompt(wish);
    final sub = parsed!.slotRequests.single.subRequests.single;
    expect(sub.isSoft, isTrue, reason: 'premise: the soft fallback runs');
    expect(sub.allergenFree, {'nötter'});
    final menu = await service().generateMenuFromPrompt(wish, nutty);
    expect(_all(menu), isEmpty);
  });

  group('a soft wish that falls back keeps the allergen out', () {
    // One nut-free dish, and it is not Italian: the soft wish finds nothing
    // and falls back. Three are asked for, so a fallback that let nuts in
    // would have to take a nutty dish.
    final safeThai = [
      _dish('safe-thai', nuts: TriState.free, tags: {'thailändsk'}),
    ];
    final nuttyItalian = [
      for (var i = 0; i < 3; i++)
        _dish('nut-it$i', nuts: TriState.contains, tags: {'italiensk'}),
    ];

    test('"helst nötfria italienska" falls back to nut-free dishes', () async {
      const wish = '3 middagar varav helst nötfria italienska';
      final s = service();
      final sub = (await s.parsePrompt(
        wish,
      ))!.slotRequests.single.subRequests.first;
      expect(sub.isSoft, isTrue, reason: 'premise: soft');
      expect(sub.allergenFree, {'nötter'}, reason: 'premise: nut-free');
      expect(sub.requiredCuisines, isNotEmpty, reason: 'premise: Italian');

      final menu = await s.generateMenuFromPrompt(wish, [
        ...safeThai,
        ...nuttyItalian,
      ]);
      expect(s.lastSoftFallbackCount, 1, reason: 'premise: fallback ran');
      expect(_all(menu).map((r) => r.id), ['safe-thai']);
    });

    test('a soft cuisine wish under a week-wide "utan nötter" falls back to '
        'nut-free dishes', () async {
      const wish = '3 middagar varav helst italienska, utan nötter';
      final s = service();
      final parsed = (await s.parsePrompt(wish))!;
      expect(parsed.globalAllergenAvoid, {'nötter'}, reason: 'premise');
      expect(
        parsed.slotRequests.single.subRequests.any((c) => c.isSoft),
        isTrue,
        reason: 'premise: soft',
      );

      final menu = await s.generateMenuFromPrompt(wish, [
        ...safeThai,
        ...nuttyItalian,
      ]);
      expect(s.lastSoftFallbackCount, 1, reason: 'premise: fallback ran');
      expect(_all(menu).map((r) => r.id), ['safe-thai']);
    });

    test(
      'an unlabelled dish is no fallback for a soft nut-free wish',
      () async {
        // The week-wide exception for unlabelled dishes (Malin 2026-12-04)
        // does not reach a per-dish demand, soft or not.
        const wish = '3 middagar varav helst nötfria italienska';
        final s = service();
        final menu = await s.generateMenuFromPrompt(wish, [
          for (var i = 0; i < 3; i++) _dish('plain$i', untagged: true),
          ...nuttyItalian,
        ]);
        expect(_all(menu), isEmpty);
      },
    );
  });

  test('a swap for variety keeps a nut-free dish nut-free', () async {
    // Three nut-free Italian dishes break the two-per-cuisine balance; the
    // only other dish has nuts and must not be swapped in.
    final italian = [
      for (var i = 0; i < 3; i++)
        _dish('safe-it$i', nuts: TriState.free, tags: {'italiensk'}),
    ];
    final menu = await service().generateMenuFromPrompt('3 nötfria middagar', [
      ...italian,
      _dish('nut-thai', nuts: TriState.contains, tags: {'thailändsk'}),
    ]);
    expect(_all(menu).map((r) => r.id), everyElement(startsWith('safe')));
  });

  test('a swap for variety keeps a vegetarian dish vegetarian', () async {
    const wish = '3 vegetariska middagar';
    final parsed = await service().parsePrompt(wish);
    final keys = parsed!.slotRequests.single.subRequests.single.dietaryFree;
    expect(keys, isNotEmpty, reason: 'premise: the wish asks for a diet');
    final italian = [
      for (var i = 0; i < 3; i++)
        _dish(
          'safe-it$i',
          tags: {'italiensk'},
          diet: {for (final k in keys) k: TriState.free},
        ),
    ];
    final menu = await service().generateMenuFromPrompt(wish, [
      ...italian,
      _dish(
        'meat-thai',
        tags: {'thailändsk'},
        diet: {for (final k in keys) k: TriState.contains},
      ),
    ]);
    expect(_all(menu), hasLength(3));
    expect(_all(menu).map((r) => r.id), everyElement(startsWith('safe')));
  });

  // BUT-2674: the wish found no pesto in a dish with pesto when it was said
  // as "peston".
  for (final (word, row) in const [
    ('peston', '1 burk pesto'),
    ('tofun', '200 g tofu'),
    ('grädden', '2 dl vispgrädde'),
  ]) {
    test('"utan $word" leaves "$row" out of the week', () async {
      Recipe made(String id, String ingredient) => _dish(
        id,
        untagged: true,
      ).copyWith(ingredients: [ingredient]);

      final menu = await service().generateMenuFromPrompt(
        '5 middagar utan $word',
        [
          for (var i = 0; i < 5; i++) made('with$i', row),
          for (var i = 0; i < 5; i++) made('plain$i', '1 paprika'),
        ],
      );

      expect(_all(menu), hasLength(5));
      expect(_all(menu).map((r) => r.id), everyElement(startsWith('plain')));
    });
  }

  test(
    'BUT-2794 (Malin 2026-12-29, supersedes 2026-12-04): an unlabelled dish '
    'is held back for both week-wide "utan nötter" and per-dish "5 nötfria '
    'middagar"',
    () async {
      final unlabelled = [
        for (var i = 0; i < 5; i++) _dish('plain$i', untagged: true),
      ];
      final week = await service().generateMenuFromPrompt(
        '5 middagar utan nötter',
        unlabelled,
      );
      expect(_all(week), isEmpty);
      final perDish = await service().generateMenuFromPrompt(
        '5 nötfria middagar',
        unlabelled,
      );
      expect(_all(perDish), isEmpty);
    },
  );

  // "Billigt" is only a wish, so nothing else keeps an unlabelled dish off
  // the day.
  group('"veganskt, billigt på fredag" with an unlabelled dish', () {
    const wish = 'veganskt, billigt på fredag';
    final unlabelled = [
      for (var i = 0; i < 5; i++) _dish('plain$i', untagged: true),
    ];

    test(
      'leaves the day without a dish rather than give it that one',
      () async {
        expect(
          (await service().parsePrompt(wish))!.dayPins.single.weekdayIndex,
          DateTime.friday,
          reason: 'premise: the wish pins a day',
        );
        expect(
          _all(await service().generateMenuFromPrompt(wish, unlabelled)),
          isEmpty,
        );
      },
    );

    test('takes the dish known to be vegan', () async {
      final menu = await service().generateMenuFromPrompt(wish, [
        ...unlabelled,
        _dish('vegan', diet: {'vegansk': TriState.free}),
      ]);
      expect(_all(menu).map((r) => r.id), ['vegan']);
    });
  });
}
