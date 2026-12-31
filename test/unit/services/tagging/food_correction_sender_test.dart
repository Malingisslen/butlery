/// BUT-2483: what leaves the phone when someone corrects something about a
/// food, and when nothing does.
library;

import 'package:clock/clock.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/tagging/food_correction_sender.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart';
import 'package:butlery/services/tagging/tagging_service.dart';

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/helpers/registry_snapshot.dart';
import '../../../infrastructure/mocks/production_mocks.dart'
    show FakePermissionService;

class _Functions extends Mock implements FirebaseFunctions {}

class _Callable extends Mock implements HttpsCallable {}

class _Answer extends Fake
    implements HttpsCallableResult<Map<dynamic, dynamic>> {
  _Answer(this.data);
  @override
  final Map<dynamic, dynamic> data;
}

UserProfile _profile({
  String uid = 'uid-malin',
  bool share = true,
  bool minor = false,
  bool settingsRead = true,
  int? birthYear,
}) => UserProfile(
  uid: uid,
  displayName: 'Malin',
  email: 'm@example.com',
  joinedAt: DateTime(2024),
  lastActiveAt: DateTime(2024),
  shareFoodCorrections: share,
  settingsMerged: settingsRead,
  isMinor: minor,
  birthYear: birthYear,
);

TagResult _result({
  Map<String, TriState> allergens = const {},
  Map<String, TriState> diets = const {},
}) => TagResult(
  tags: const {},
  allergenStatus: allergens,
  dietaryStatus: diets,
  coverage: 1,
  generatedAt: DateTime(2026, 1, 1),
  generatorVersion: 'test',
);

Recipe _recipe(List<String> rows, {TagResult? tagResult}) =>
    RecipeFactory.build(
      id: 'r1',
      title: 'Farmors hemliga gryta',
      ingredients: rows,
    ).copyWith(tagResult: tagResult);

const _none = TagOverrides();
TagOverrides _allergen(String key, TriState to) =>
    TagOverrides(allergenOverrides: {key: to});

void main() {
  late _Functions functions;
  late _Callable callable;
  late List<Object?> sent;
  late Object? serverAnswer;
  late UserProfile? profile;
  late bool guest;
  late bool enabled;
  late bool online;

  /// What the tagger says of each line on its own; a line not here is null.
  late Map<String, TagResult> lineResults;
  late Future<TagResult?> Function(Recipe) judge;
  late FoodCorrectionSender sender;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    functions = _Functions();
    callable = _Callable();
    sent = [];
    serverAnswer = true;
    profile = _profile();
    guest = false;
    online = true;
    lineResults = {};
    enabled = true;
    judge = (recipe) async => lineResults[recipe.core.ingredients.single];
    when(() => functions.httpsCallable(any())).thenReturn(callable);
    when(
      () => callable.call<Map<dynamic, dynamic>>(any()),
    ).thenAnswer((call) async {
      sent.add(call.positionalArguments.single);
      return _Answer({'counted': serverAnswer});
    });
    sender = FoodCorrectionSender(
      functions: () => functions,
      profile: () => profile,
      isGuest: () => guest,
      isOnline: () => online,
      isEnabled: () => enabled,
      judge: (recipe) => judge(recipe),
    );
  });

  final contains = _result(allergens: {'gluten': TriState.contains});
  final free = _result(allergens: {'gluten': TriState.free});

  /// One gluten row among two, so a "free" correction has one line behind it.
  Recipe oneGlutenRow() {
    lineResults = {'2 dl vetemjöl': contains, '1 gul lök': free};
    return _recipe(['2 dl vetemjöl', '1 gul lök'], tagResult: contains);
  }

  Future<void> correct(
    Recipe recipe,
    TagOverrides after, {
    TagOverrides before = _none,
  }) => sender.tagsCorrected(recipe, before: before, after: after);

  Future<void> correctGluten() =>
      correct(oneGlutenRow(), _allergen('gluten', TriState.free));

  test('the closed channel makes no call and keeps no sent marker', () async {
    enabled = false;
    await sender.ingredientSaid('zhoug', 'koriander');
    await correctGluten();
    verifyNever(() => functions.httpsCallable(any()));
    expect(sent, isEmpty);
    enabled = true;
    await sender.ingredientSaid('zhoug', 'koriander');
    expect(sent, hasLength(1));
  });

  group('what is sent', () {
    test('an ingredient answer', () async {
      await sender.ingredientSaid('zhoug', 'koriander');

      expect(sent, [
        {'name': 'zhoug', 'kind': 'ingredient', 'target': 'koriander'},
      ]);
      verify(
        () => functions.httpsCallable(FoodCorrectionSender.callableName),
      ).called(1);
    });

    test('a picked food', () async {
      await sender.foodPicked('kyckling', 1234);

      expect(sent, [
        {'name': 'kyckling', 'kind': 'food', 'target': '1234'},
      ]);
    });

    test('a picked food whose name is the whole row goes without its amount, '
        'or not at all', () async {
      await sender.foodPicked('2 dl kycklingfond', 1234);
      await sender.foodPicked('ring 070 123 45 67, tack', 1234);

      expect(sent, [
        {'name': 'kycklingfond', 'kind': 'food', 'target': '1234'},
      ]);
    });

    test('the same food in capitals counts as sent', () async {
      await sender.foodPicked('kyckling', 1234);
      await sender.foodPicked('Kyckling', 1234);

      expect(sent, hasLength(1));
    });

    test(
      'an allergen correction: the name without its amount, no more',
      () async {
        await correctGluten();

        expect(sent, [
          {
            'name': 'vetemjöl',
            'kind': 'allergen',
            'target': 'gluten',
            'direction': 'contains->free',
          },
        ]);
      },
    );

    test('a diet correction', () async {
      final not = _result(diets: {'vegansk': TriState.contains});
      final yes = _result(diets: {'vegansk': TriState.free});
      lineResults = {'2 dl grädde': not, '1 gul lök': yes};

      await correct(
        _recipe(['2 dl grädde', '1 gul lök'], tagResult: not),
        const TagOverrides(dietaryOverrides: {'vegansk': TriState.free}),
      );

      expect(sent, [
        {
          'name': 'grädde',
          'kind': 'diet',
          'target': 'vegansk',
          'direction': 'contains->free',
        },
      ]);
    });
  });

  group('nothing is sent', () {
    final blocks = <String, void Function()>{
      'with the setting off': () => profile = _profile(share: false),
      'for a minor': () => profile = _profile(minor: true),
      'for an account that is not adult': () =>
          profile = _profile(birthYear: clock.now().year - 15),
      'for a guest': () => guest = true,
      'offline': () => online = false,
      'with no profile': () => profile = null,
      'before the stored setting is read': () =>
          profile = _profile(settingsRead: false),
    };
    for (final MapEntry(key: when_, value: block) in blocks.entries) {
      test('$when_, for any of the three kinds', () async {
        block();

        await sender.ingredientSaid('zhoug', 'koriander');
        await sender.foodPicked('kyckling', 1234);
        await correctGluten();
        expect(sent, isEmpty);

        // The same three go once the reason is gone.
        profile = _profile();
        guest = false;
        online = true;
        await sender.ingredientSaid('zhoug', 'koriander');
        await sender.foodPicked('kyckling', 1234);
        await correctGluten();
        expect(sent, hasLength(3));
      });
    }

    test('after the setting is turned off while lines are judged', () async {
      final recipe = oneGlutenRow();
      var turnOff = true;
      judge = (r) async {
        if (turnOff) profile = _profile(share: false);
        return lineResults[r.core.ingredients.single];
      };

      await correct(recipe, _allergen('gluten', TriState.free));
      expect(sent, isEmpty);

      turnOff = false;
      profile = _profile();
      await correct(recipe, _allergen('gluten', TriState.free));
      expect(sent, hasLength(1));
    });
  });

  test('an account that signs in while lines are judged sends nothing of the '
      'one before', () async {
    final recipe = oneGlutenRow();
    judge = (r) async {
      profile = _profile(uid: 'uid-other');
      return lineResults[r.core.ingredients.single];
    };

    await correct(recipe, _allergen('gluten', TriState.free));

    expect(sent, isEmpty);
  });

  group('it never throws', () {
    test('when the server refuses, and it is tried again later', () async {
      when(
        () => callable.call<Map<dynamic, dynamic>>(any()),
      ).thenThrow(
        FirebaseFunctionsException(code: 'internal', message: 'no'),
      );
      await expectLater(sender.ingredientSaid('zhoug', 'koriander'), completes);
      await expectLater(sender.foodPicked('kyckling', 1), completes);
      await expectLater(correctGluten(), completes);
      // Control: each of the three did reach the server.
      verify(() => callable.call<Map<dynamic, dynamic>>(any())).called(3);

      when(
        () => callable.call<Map<dynamic, dynamic>>(any()),
      ).thenAnswer((call) async {
        sent.add(call.positionalArguments.single);
        return _Answer({'counted': true});
      });
      await sender.ingredientSaid('zhoug', 'koriander');
      expect(sent, hasLength(1));
    });

    test('when the tagger throws', () async {
      final recipe = oneGlutenRow();
      var asked = 0;
      judge = (_) async {
        asked++;
        throw StateError('no registry');
      };

      await expectLater(
        correct(recipe, _allergen('gluten', TriState.free)),
        completes,
      );

      expect(asked, 1);
      expect(sent, isEmpty);
    });
  });

  group('once per account', () {
    test('the same correction goes once; another one still goes', () async {
      await sender.ingredientSaid('zhoug', 'koriander');
      await sender.ingredientSaid('zhoug', 'koriander');
      expect(sent, hasLength(1));

      await sender.ingredientSaid('zhoug', 'persilja');
      expect(sent, hasLength(2));
    });

    test('again when the server did not count it', () async {
      serverAnswer = false;
      await sender.ingredientSaid('zhoug', 'koriander');
      serverAnswer = true;
      await sender.ingredientSaid('zhoug', 'koriander');
      await sender.ingredientSaid('zhoug', 'koriander');

      expect(sent, hasLength(2));
    });

    test('and once more for another account', () async {
      await sender.ingredientSaid('zhoug', 'koriander');
      profile = _profile(uid: 'uid-other');
      await sender.ingredientSaid('zhoug', 'koriander');

      expect(sent, hasLength(2));
    });
  });

  group('which line is behind the verdict', () {
    test('two lines that both give it: nothing', () async {
      lineResults = {'2 dl vetemjöl': contains, '1 dl rågmjöl': contains};

      await correct(
        _recipe(['2 dl vetemjöl', '1 dl rågmjöl'], tagResult: contains),
        _allergen('gluten', TriState.free),
      );

      expect(sent, isEmpty);

      // Control: with one line behind the verdict the same correction goes.
      lineResults = {'2 dl vetemjöl': contains, '1 gul lök': free};
      await correct(
        _recipe(['2 dl vetemjöl', '1 gul lök'], tagResult: contains),
        _allergen('gluten', TriState.free),
      );
      expect(sent, hasLength(1));
    });

    test('no line that gives it: nothing', () async {
      lineResults = {'2 dl ris': free, '1 gul lök': free};

      await correct(
        _recipe(['2 dl ris', '1 gul lök'], tagResult: contains),
        _allergen('gluten', TriState.free),
      );

      expect(sent, isEmpty);

      // Control: with one line behind the verdict the same correction goes.
      lineResults = {'2 dl vetemjöl': contains, '1 gul lök': free};
      await correct(
        _recipe(['2 dl vetemjöl', '1 gul lök'], tagResult: contains),
        _allergen('gluten', TriState.free),
      );
      expect(sent, hasLength(1));
    });

    test('a line that cannot be judged: nothing', () async {
      final recipe = oneGlutenRow();
      lineResults.remove('1 gul lök');

      await correct(recipe, _allergen('gluten', TriState.free));

      expect(sent, isEmpty);

      // Control: with one line behind the verdict the same correction goes.
      lineResults = {'2 dl vetemjöl': contains, '1 gul lök': free};
      await correct(
        _recipe(['2 dl vetemjöl', '1 gul lök'], tagResult: contains),
        _allergen('gluten', TriState.free),
      );
      expect(sent, hasLength(1));
    });

    test('a line that is not one plain name: nothing', () async {
      const row = '2 dl vetemjöl eller dinkelmjöl';
      lineResults = {row: contains, '1 gul lök': free};

      await correct(
        _recipe([row, '1 gul lök'], tagResult: contains),
        _allergen('gluten', TriState.free),
      );

      expect(sent, isEmpty);

      // Control: with one line behind the verdict the same correction goes.
      lineResults = {'2 dl vetemjöl': contains, '1 gul lök': free};
      await correct(
        _recipe(['2 dl vetemjöl', '1 gul lök'], tagResult: contains),
        _allergen('gluten', TriState.free),
      );
      expect(sent, hasLength(1));
    });

    test('more than sixty lines are not read', () async {
      var asked = 0;
      judge = (r) async {
        asked++;
        return r.core.ingredients.single == 'vetemjöl' ? contains : free;
      };
      List<String> rows(int n) => [
        'vetemjöl',
        for (var i = 1; i < n; i++) 'lök',
      ];

      await correct(
        _recipe(rows(61), tagResult: contains),
        _allergen('gluten', TriState.free),
      );
      expect(asked, 0);
      expect(sent, isEmpty);

      await correct(
        _recipe(rows(60), tagResult: contains),
        _allergen('gluten', TriState.free),
      );
      expect(sent, hasLength(1));
    });
  });

  group('not a correction of what the app said', () {
    test('a removed correction', () async {
      final recipe = oneGlutenRow();

      await correct(
        recipe,
        _none,
        before: _allergen('gluten', TriState.free),
      );
      expect(sent, isEmpty);

      await correct(recipe, _allergen('gluten', TriState.free));
      expect(sent, hasLength(1));
    });

    test('one that was already there', () async {
      final recipe = oneGlutenRow();
      final same = _allergen('gluten', TriState.free);

      await correct(recipe, same, before: same);
      expect(sent, isEmpty);

      await correct(recipe, same);
      expect(sent, hasLength(1));
    });

    test('one that says what the app says', () async {
      final recipe = oneGlutenRow();

      await correct(recipe, _allergen('gluten', TriState.contains));
      expect(sent, isEmpty);

      await correct(recipe, _allergen('gluten', TriState.free));
      expect(sent, hasLength(1));
    });

    test('a recipe the app never tagged', () async {
      oneGlutenRow();

      await correct(
        _recipe(['2 dl vetemjöl', '1 gul lök']),
        _allergen('gluten', TriState.free),
      );

      expect(sent, isEmpty);

      // Control: with one line behind the verdict the same correction goes.
      lineResults = {'2 dl vetemjöl': contains, '1 gul lök': free};
      await correct(
        _recipe(['2 dl vetemjöl', '1 gul lök'], tagResult: contains),
        _allergen('gluten', TriState.free),
      );
      expect(sent, hasLength(1));
    });
  });

  test('halal, kosher and AIP corrections stay on the phone', () async {
    const private = ['halalanpassad', 'kosheranpassad', 'aip-vänlig'];
    final not = _result(
      diets: {
        for (final d in [...private, 'vegansk']) d: TriState.contains,
      },
    );
    final yes = _result(
      diets: {
        for (final d in [...private, 'vegansk']) d: TriState.free,
      },
    );
    lineResults = {'200 g fläsk': not, '1 gul lök': yes};

    await correct(
      _recipe(['200 g fläsk', '1 gul lök'], tagResult: not),
      TagOverrides(
        dietaryOverrides: {
          for (final d in [...private, 'vegansk']) d: TriState.free,
        },
      ),
    );

    expect([for (final c in sent) (c! as Map)['target']], ['vegansk']);
  });

  group('with the real tagger', () {
    late TaggingService tagging;

    setUpAll(() async {
      tagging = TaggingService(
        lookupService: IngredientLookupService(
          ingredientRepository: await registrySnapshot(),
          userIngredientRepository: NoUserIngredients(),
        ),
        permissionService: FakePermissionService(),
        tagGenerator: TagGenerator(firebaseConfig: null),
      );
    });

    Future<Recipe> tagged(List<String> rows, {Recipe? from}) async {
      final recipe = from ?? _recipe(rows);
      return recipe.copyWith(
        tagResult: await tagging.generatePhase1Preview(recipe),
      );
    }

    setUp(() => judge = tagging.generatePhase1Preview);

    test('the one row with gluten in a chicken stew', () async {
      final recipe = await tagged([
        '600 g kycklingfilé',
        '1 gul lök',
        '2 msk vetemjöl',
        '2 dl vispgrädde',
        '1 krm salt',
      ]);
      expect(recipe.tagResult!.getAllergenStatus('gluten'), TriState.contains);

      await correct(recipe, _allergen('gluten', TriState.free));

      expect(sent, [
        {
          'name': 'vetemjöl',
          'kind': 'allergen',
          'target': 'gluten',
          'direction': 'contains->free',
        },
      ]);
    });

    test('two rows with gluten: nothing', () async {
      final recipe = await tagged([
        '400 g spaghetti',
        '2 msk vetemjöl',
        '1 gul lök',
      ]);
      expect(recipe.tagResult!.getAllergenStatus('gluten'), TriState.contains);
      // Control: each of the two rows alone does give the verdict.
      for (final row in ['400 g spaghetti', '2 msk vetemjöl']) {
        final alone = await tagged([row]);
        expect(
          alone.tagResult!.getAllergenStatus('gluten'),
          TriState.contains,
          reason: row,
        );
      }

      await correct(recipe, _allergen('gluten', TriState.free));

      expect(sent, isEmpty);

      // Control: without the second gluten row the same correction goes.
      await correct(
        await tagged(['400 g spaghetti', '1 gul lök']),
        _allergen('gluten', TriState.free),
      );
      expect(sent, hasLength(1));
    });

    test('the one unknown row someone says holds milk', () async {
      final recipe = await tagged(['2 dl ris', '1 gul lök', '2 msk zhoug']);
      expect(recipe.tagResult!.getAllergenStatus('mjölk'), TriState.unknown);

      await correct(recipe, _allergen('mjölk', TriState.contains));

      expect(sent, [
        {
          'name': 'zhoug',
          'kind': 'allergen',
          'target': 'mjölk',
          'direction': 'unknown->contains',
        },
      ]);
    });

    // A missing baked-in part makes every verdict unknown, so no line of the
    // recipe explains it.
    test('a dish with a missing part blames no line', () async {
      // Control: the same row in a whole dish is behind its "free".
      await correct(
        await tagged(['2 dl ris']),
        _allergen('gluten', TriState.contains),
      );
      expect(sent, hasLength(1));
      sent.clear();

      final dish = _recipe(['2 dl ris']);
      dish.core.embeddedParts = const [
        EmbeddedPart(
          heading: 'Pajdeg',
          sourceTitle: 'Pajdeg',
          status: EmbeddedPartStatus.missing,
        ),
      ];
      final recipe = await tagged(const [], from: dish);
      expect(recipe.tagResult!.getAllergenStatus('gluten'), TriState.unknown);

      await correct(recipe, _allergen('gluten', TriState.free));

      expect(sent, isEmpty);
    });
  });
}
