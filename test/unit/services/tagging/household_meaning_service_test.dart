/// BUT-2483: whose answers count and when, what saving one does, and that
/// one account's answers never count for another on the same phone. The lookup
/// and the tagger are the real ones over the committed registry snapshot.
library;

import 'dart:async';

import 'package:butlery/models/household.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/household_tag_result.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/repositories/firebase/firebase_ingredient_repository.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/household_meaning_repository.dart';
import 'package:butlery/repositories/interfaces/ingredient_repository.dart';
import 'package:butlery/services/family/own_households.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/correction_trust.dart';
import 'package:butlery/services/tagging/household_answers.dart';
import 'package:butlery/services/tagging/household_meaning_service.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart';
import 'package:butlery/services/tagging/tagging_pipeline_runner.dart';
import 'package:butlery/services/tagging/tagging_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/helpers/registry_snapshot.dart';
import '../../../infrastructure/mocks/production_mocks.dart'
    show FakePermissionService;
import '../../../test_support/base_unit_test.dart';

class _FakeRepository implements HouseholdMeaningRepository {
  final streams = <String, StreamController<List<Household>>>{};
  final writes = <(String, String, String?)>[];
  List<Household> onServer = const [];
  Object? refusal;
  void Function()? onServerRead;

  @override
  Stream<HouseholdsSnapshot> watchForUser(String userId) =>
      (streams[userId] = StreamController<List<Household>>()).stream.map(
        (households) => (households: households, fromCache: false),
      );

  @override
  Future<List<Household>> readForUserFromServer(String userId) async {
    if (refusal case final refusal?) throw refusal;
    onServerRead?.call();
    return onServer;
  }

  @override
  Future<void> setMeaning({
    required String householdId,
    required String key,
    required String? ingredientId,
  }) async {
    if (refusal case final refusal?) throw refusal;
    writes.add((householdId, key, ingredientId));
  }
}

/// The snapshot, with rows a test changes or takes away.
class _Registry extends Fake implements IngredientRepository {
  _Registry(this._snapshot);
  final FirebaseIngredientRepository _snapshot;
  final changed = <String, IngredientData?>{};
  bool empty = false;
  Object? failure;

  /// Awaited before each read, for a test that changes something meanwhile.
  Future<void> Function()? onRead;

  @override
  Future<IngredientData?> getById(String id) async {
    await onRead?.call();
    if (failure case final failure?) throw failure;
    return _row(id);
  }

  Future<IngredientData?> _row(String id) async => empty
      ? null
      : changed.containsKey(id)
      ? changed[id]
      : _snapshot.getById(id);

  @override
  Future<int> count() async => empty ? 0 : _snapshot.count();
}

/// Retags at once with the real pipeline; the real one waits a second between
/// every ten recipes.
class _Tagging extends Fake implements TaggingService {
  _Tagging(this._tag);
  final Future<Recipe> Function(Recipe recipe) _tag;
  final asked = <List<String>>[];

  @override
  Future<int> retagUserRecipes({
    required String userId,
    required Future<List<Recipe>> Function() getRecipes,
    required Future<void> Function(Recipe) saveRecipe,
    void Function(int current, int total)? onProgress,
    bool forceRetag = false,
    Future<Recipe?> Function(Recipe)? current,
  }) async {
    final recipes = await getRecipes();
    asked.add([for (final r in recipes) r.id]);
    for (final r in recipes) {
      await saveRecipe(await _tag(r));
    }
    return recipes.length;
  }
}

Household _home(
  Map<String, String> answers, {
  String id = 'home',
  List<String> members = const ['malin'],
}) => Household(
  id: id,
  name: id,
  members: [
    for (final m in members)
      HouseholdMember(
        userId: m,
        permission: SharedListPermission.admin,
        addedAt: DateTime.utc(2026),
      ),
  ],
  createdBy: members.first,
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
  ingredientMeanings: answers,
);

Recipe _recipe(String id, List<String> rows) =>
    RecipeFactory.build(id: id, ingredients: rows);

Matcher _fails(HouseholdMeaningFailure reason) => throwsA(
  isA<HouseholdMeaningException>().having((e) => e.reason, 'reason', reason),
);

void main() {
  late FirebaseIngredientRepository snapshot;
  late IngredientLookupService lookup;
  late _FakeRepository repository;
  late _Registry registry;
  late _Tagging tagging;
  TaggingService? realTagging;
  late StreamController<String?> account;
  late String? uid;
  late String? homeId;
  late List<Recipe> own;
  late List<Recipe> saved;
  void Function()? onSaved;
  late List<String> created;
  late List<(String, String)> answered;
  late OwnHouseholds ownHouseholds;
  late HouseholdMeaningService service;

  setUpAll(() async {
    snapshot = await registrySnapshot();
    lookup = IngredientLookupService(
      ingredientRepository: snapshot,
      userIngredientRepository: NoUserIngredients(),
    );
  });

  Future<Recipe> tag(Recipe r) async {
    final run = await TaggingPipelineRunner(
      lookupService: lookup,
      generator: TagGenerator(firebaseConfig: null),
      householdMeanings: service.meaningsForTagging,
    ).run(recipe: r, ingredients: r.core.ingredients);
    return r.copyWith(tagResult: run.tagResult);
  }

  setUp(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
    TestServiceLocator.registerMock<AuthRepository>(
      MockFactory.createAuthRepository(isAuthenticated: true, userId: 'malin'),
    );
    repository = _FakeRepository();
    registry = _Registry(snapshot);
    account = StreamController<String?>.broadcast();
    uid = 'malin';
    homeId = null;
    own = [];
    saved = [];
    onSaved = null;
    created = [];
    answered = [];
    tagging = _Tagging(tag);
    realTagging = null;
    ownHouseholds = OwnHouseholds(
      repository: repository,
      homeHouseholdFor: (_) => homeId,
      currentUserId: () => uid,
      accountChanges: account.stream,
    );
    service = HouseholdMeaningService(
      repository: repository,
      ingredients: registry,
      households: ownHouseholds,
      ensureHousehold: (userId) async {
        created.add(userId);
        return 'new-home';
      },
      lookup: () => lookup,
      tagging: () => realTagging ?? tagging,
      ownRecipes: () => own,
      saveRecipe: (r) async {
        saved.add(r);
        own = [for (final o in own) o.id == r.id ? r : o];
        onSaved?.call();
        return true;
      },
      onAnswered: (name, ingredientId) async =>
          answered.add((name, ingredientId)),
    );
    await service.initialize();
  });

  tearDown(() async {
    await service.dispose();
    ownHouseholds.dispose();
    HouseholdAnswers.readAs(null);
    await account.close();
    await TestServiceLocator.reset();
  });

  Future<void> settle() async {
    for (var i = 0; i < 5; i++) {
      await pumpEventQueue();
      await service.retaggingDone;
    }
  }

  Future<void> households(List<Household> list, {String user = 'malin'}) async {
    repository.streams[user]!.add(list);
    await settle();
  }

  TriState milk(Recipe r) => AllergenVerdict.forAllergen(r, 'mjölk').effective;

  group('whose answers count', () {
    test('the household in use, once read', () async {
      expect(service.currentStamp('zhoug'), isNull);
      await households([
        _home({'zhoug': 'koriander'}),
      ]);
      expect(service.currentStamp('zhoug'), startsWith('koriander#'));
      expect((await service.meaningsForTagging())['zhoug']!.id, 'koriander');
    });

    test('nobody after sign-out, and not the next account', () async {
      await households([
        _home({'zhoug': 'koriander'}),
      ]);
      final r = await tag(_recipe('r', ['1 dl zhoug']));
      expect(milk(r), TriState.free);

      // Before the event has arrived too.
      uid = null;
      expect(service.currentStamp('zhoug'), isNull);
      expect(milk(r), TriState.unknown);

      uid = 'johan';
      account.add('johan');
      await pumpEventQueue();
      expect(milk(r), TriState.unknown);
      repository.streams['malin']!.add([
        _home({'zhoug': 'koriander'}),
      ]);
      await settle();
      expect(service.currentStamp('zhoug'), isNull);

      await households([
        _home({'zhoug': 'peanuts'}, id: 'other', members: ['johan']),
      ], user: 'johan');
      expect(service.currentStamp('zhoug'), startsWith('peanuts#'));
      expect(milk(r), TriState.unknown);
    });

    test('the chosen home, and the other one after a switch', () async {
      homeId = 'b';
      await households([
        _home({'zhoug': 'koriander'}, id: 'a'),
        _home({'zhoug': 'persilja'}, id: 'b'),
      ]);
      expect(service.currentStamp('zhoug'), startsWith('persilja#'));
      homeId = 'a';
      ownHouseholds.homeHouseholdChanged();
      await settle();
      expect(service.currentStamp('zhoug'), startsWith('koriander#'));
    });

    test('not an ingredient that is gone or deleted', () async {
      await households([
        _home({'zhoug': 'koriander', 'mirepoix': 'onion'}),
      ]);
      registry.changed['koriander'] = null;
      expect((await service.meaningsForTagging()).keys, ['mirepoix']);
      expect(service.currentStamp('zhoug'), isNull);
      registry.changed['onion'] = (await snapshot.getById(
        'onion',
      ))!.copyWith(status: 'deleted');
      expect(await service.meaningsForTagging(), isEmpty);
    });

    for (final (how, breakIt) in <(String, void Function())>[
      ('throws', () => registry.failure = StateError('offline')),
      ('reads as empty', () => registry.empty = true),
    ]) {
      test('not an answer that is gone while the registry $how', () async {
        await households([
          _home({'zhoug': 'koriander', 'mirepoix': 'onion'}),
        ]);
        own = [
          await tag(_recipe('r', ['1 dl zhoug'])),
          await tag(_recipe('m', ['1 dl mirepoix'])),
        ];
        final [zhoug, mirepoix] = own;
        expect(milk(zhoug), TriState.free);

        breakIt();
        for (final answers in [
          {'zhoug': 'peanuts', 'mirepoix': 'onion'},
          {'mirepoix': 'onion'},
        ]) {
          await households([_home(answers)]);
          expect(service.currentStamp('zhoug'), isNull);
          expect(milk(zhoug), TriState.unknown);
          // Nothing said this one was wrong.
          expect(milk(mirepoix), TriState.free);
          expect((await service.meaningsForTagging()).keys, ['mirepoix']);
        }
      });
    }

    test(
      'not the home before, when the registry fails after a switch',
      () async {
        homeId = 'a';
        await households([
          _home({'zhoug': 'koriander'}, id: 'a'),
          _home({'zhoug': 'cream'}, id: 'b'),
        ]);
        final r = await tag(_recipe('r', ['1 dl zhoug']));
        expect(milk(r), TriState.free);
        registry.failure = StateError('offline');
        homeId = 'b';
        ownHouseholds.homeHouseholdChanged();
        expect(milk(r), TriState.unknown);
        await settle();
        expect(milk(r), TriState.unknown);
      },
    );

    test('a read of the registry that an answer changed during', () async {
      await households([_home({})]);
      final gate = Completer<void>();
      registry.onRead = () => gate.future;
      repository.streams['malin']!.add([
        _home({'zhoug': 'koriander'}),
      ]);
      await pumpEventQueue();
      repository.streams['malin']!.add([_home({})]);
      await pumpEventQueue();
      gate.complete();
      final seen = <String?>[];
      void listener() => seen.add(service.currentStamp('zhoug'));
      CorrectionTrust.changes.addListener(listener);
      addTearDown(() => CorrectionTrust.changes.removeListener(listener));
      await settle();
      expect(seen.nonNulls, isEmpty);
      expect(service.currentStamp('zhoug'), isNull);
    });

    test('a stopped read counts nothing', () async {
      await households([
        _home({'zhoug': 'koriander'}),
      ]);
      repository.streams['malin']!.addError(StateError('refused'));
      await settle();
      expect(service.currentStamp('zhoug'), isNull);
    });

    test('no answers: tagging does not wait for the registry', () async {
      await households([_home({})]);
      final gate = Completer<void>();
      registry.onRead = () => gate.future;
      // A lookup for an answer that is then taken away is left hanging.
      repository.streams['malin']!.add([
        _home({'zhoug': 'koriander'}),
      ]);
      await pumpEventQueue();
      repository.streams['malin']!.add([_home({})]);
      await pumpEventQueue();

      Map<String, IngredientData>? given;
      final asked = service.meaningsForTagging().then((m) => given = m);
      await pumpEventQueue();
      expect(given, isEmpty);

      gate.complete();
      await asked;
      await settle();
    });

    test('a new home before the first read does not count as read', () async {
      final stored = (await tag(_recipe('r', ['1 dl zhoug']))).tagResult!;
      final r = _recipe('r', ['1 dl zhoug']).copyWith(
        tagResult: stored.copyWith(
          household: const HouseholdTagResult(
            answers: {'zhoug': 'koriander#1'},
            coverage: 1,
            allergenStatus: {},
            dietaryStatus: {},
          ),
        ),
      );
      final unread = OwnHouseholds(
        repository: repository,
        homeHouseholdFor: (_) => homeId,
        currentUserId: () => uid,
        accountChanges: const Stream.empty(),
      );
      addTearDown(unread.dispose);
      final fresh = HouseholdMeaningService(
        repository: repository,
        ingredients: registry,
        households: unread,
        ensureHousehold: (_) async => 'new-home',
        lookup: () => lookup,
        tagging: () => tagging,
        ownRecipes: () => own,
        saveRecipe: (_) async => true,
      );
      await fresh.initialize();
      addTearDown(fresh.dispose);

      unread.homeHouseholdChanged();
      await pumpEventQueue();

      expect(await fresh.answersDiffer(r), isFalse);
    });

    test('a change is announced to the views', () async {
      var told = 0;
      void listener() => told++;
      CorrectionTrust.changes.addListener(listener);
      addTearDown(() => CorrectionTrust.changes.removeListener(listener));
      await households([
        _home({'zhoug': 'koriander'}),
      ]);
      expect(told, greaterThan(0));
    });
  });

  group('the retagging check', () {
    test(
      'is not given before the answers, or the registry, are read',
      () async {
        expect(await service.answerCheck(), isNull);
        registry.empty = true;
        await households([
          _home({'zhoug': 'koriander'}),
        ]);
        expect(await service.answerCheck(), isNull);
        registry.empty = false;
        await service.meaningsForTagging();
        expect(await service.answerCheck(), isNotNull);
      },
    );

    test('says yes until the recipe is tagged with the answers', () async {
      final before = await tag(_recipe('r', ['1 dl zhoug']));
      await households([
        _home({'zhoug': 'koriander'}),
      ]);
      final check = (await service.answerCheck())!;
      expect(before.tagResult!.isAllUnknownToCurrentTagger, isTrue);
      expect(await check(before), isTrue);
      final after = await tag(before);
      expect(await check(after), isFalse);
      expect(await check(await tag(_recipe('k', ['1 lök']))), isFalse);
      expect(await check(await tag(_recipe('m', ['1 dl mirepoix']))), isFalse);

      await households([_home({})]);
      expect(await check(after), isTrue);
      expect(await check(await tag(after)), isFalse);
    });
  });

  group('nothing to compare is not a difference', () {
    test('a recipe that was never tagged is not retagged', () async {
      await households([_home({})]);
      own = [
        _recipe('untagged', ['1 dl zhoug']),
      ];
      expect(
        await service.saveAnswer(rawLine: 'zhoug', ingredientId: 'koriander'),
        0,
      );
      expect(tagging.asked, isEmpty);
      expect(await service.answersDiffer(own.single), isFalse);
    });

    test('nobody signed in', () async {
      await households([_home({})]);
      final r = await tag(_recipe('r', ['1 dl zhoug']));
      await households([
        _home({'zhoug': 'koriander'}),
      ]);
      expect(await service.answersDiffer(r), isTrue);
      uid = null;
      expect(await service.answersDiffer(r), isFalse);
    });

    test('a recipe tagged with every name known is not parsed', () async {
      final tags = (await tag(_recipe('r', ['1 dl zhoug']))).tagResult!;
      final r = _recipe('r', [
        '1 dl zhoug',
      ]).copyWith(tagResult: tags.copyWith(unknownIngredients: const []));
      await households([
        _home({'zhoug': 'koriander'}),
      ]);
      expect(await service.answersDiffer(r), isFalse);
    });
  });

  group('lineState', () {
    test(
      'a line without a match, a partial match, and one that is known',
      () async {
        await households([
          _home({'zhoug': 'koriander'}),
        ]);
        final open = await service.lineState('2 msk zhoug');
        expect(open.canAnswer, isTrue);
        expect(open.name, 'zhoug');
        expect(open.holds, isEmpty);
        expect(open.current!.id, 'koriander');

        final partial = await service.lineState('100 g geisha choklad');
        expect(partial.canAnswer, isTrue);
        expect(partial.holds, isNotEmpty);
        expect(partial.current, isNull);

        for (final row in [
          '1 lök',
          '1 dl zhoug eller pesto',
          'glutenfri zhoug',
        ]) {
          expect(
            (await service.lineState(row)).canAnswer,
            isFalse,
            reason: row,
          );
        }
      },
    );
  });

  group('who is told of an answer (BUT-2483)', () {
    test('a stored answer, with the name and no amount', () async {
      await households([_home({})]);

      await service.saveAnswer(
        rawLine: '2 msk zhoug',
        ingredientId: 'koriander',
      );

      expect(answered, [('zhoug', 'koriander')]);
    });

    test('not an answer that was not stored', () async {
      await households([_home({})]);
      repository.refusal = const HouseholdMeaningException(
        HouseholdMeaningFailure.offline,
      );

      await expectLater(
        service.saveAnswer(rawLine: '2 msk zhoug', ingredientId: 'koriander'),
        _fails(HouseholdMeaningFailure.offline),
      );
      expect(answered, isEmpty);

      repository.refusal = null;
      await service.saveAnswer(
        rawLine: '2 msk zhoug',
        ingredientId: 'koriander',
      );
      expect(answered, hasLength(1));
    });

    test('not an answer taken away', () async {
      await households([
        _home({'zhoug': 'koriander'}),
      ]);

      await service.removeAnswer('2 msk zhoug');

      expect(repository.writes, [('home', 'zhoug', null)]);
      expect(answered, isEmpty);
    });
  });

  group('saveAnswer', () {
    test('stores it and retags the own recipes with that line', () async {
      await households([_home({})]);
      own = [
        await tag(_recipe('with', ['1 dl zhoug'])),
        await tag(_recipe('without', ['1 lök'])),
        await tag(_recipe('longer name', ['1 dl stark zhoug'])),
      ];
      final n = await service.saveAnswer(
        rawLine: '2 msk zhoug',
        ingredientId: 'koriander',
      );
      expect(n, 1);
      expect(repository.writes, [('home', 'zhoug', 'koriander')]);
      expect(tagging.asked, [
        ['with'],
      ]);
      expect(milk(own.first), TriState.free);

      // The server's own echo changes nothing more.
      await households([
        _home({'zhoug': 'koriander'}),
      ]);
      expect(tagging.asked, hasLength(1));
    });

    test('and taking it away puts the doubt back', () async {
      await households([
        _home({'zhoug': 'koriander'}),
      ]);
      own = [
        await tag(_recipe('with', ['1 dl zhoug'])),
      ];
      expect(await service.removeAnswer('1 dl zhoug'), 1);
      expect(repository.writes, [('home', 'zhoug', null)]);
      expect(own.single.tagResult!.household, isNull);
      expect(milk(own.single), TriState.unknown);
    });

    test('leaves a recipe a newer app tagged to that app', () async {
      await households([_home({})]);
      final here = await tag(_recipe('here', ['1 dl zhoug']));
      own = [
        here,
        _recipe('newer', ['1 dl zhoug']).copyWith(
          tagResult: here.tagResult!.copyWith(generatorVersion: '99.0.0'),
        ),
      ];

      expect(
        await service.saveAnswer(rawLine: 'zhoug', ingredientId: 'koriander'),
        1,
      );
      expect(saved.map((r) => r.id), ['here']);
    });

    test('retags at most a hundred', () async {
      await households([_home({})]);
      final tags = (await tag(_recipe('r', ['1 dl zhoug']))).tagResult;
      own = [
        for (var i = 0; i < HouseholdMeaningService.maxRetags + 5; i++)
          _recipe('r$i', ['1 dl zhoug']).copyWith(tagResult: tags),
      ];
      expect(
        await service.saveAnswer(rawLine: 'zhoug', ingredientId: 'koriander'),
        HouseholdMeaningService.maxRetags,
      );
    });

    // BUT-2701: a save replaces the whole recipe.
    test('a recipe edited or deleted while the retagging runs is not written '
        'back as it was', () async {
      await households([_home({})]);
      final tags = (await tag(_recipe('r', ['1 dl zhoug']))).tagResult;
      own = [
        for (var i = 0; i < 12; i++)
          _recipe('r$i', ['1 dl zhoug']).copyWith(tagResult: tags),
      ];
      realTagging = TaggingService(
        lookupService: lookup,
        permissionService: FakePermissionService(),
        householdMeanings: service.meaningsForTagging,
      );
      onSaved = () {
        // The first round of ten is done; the last two wait for the next.
        if (saved.length != 10) return;
        own = [
          for (final r in own)
            if (r.id == 'r10')
              r.copyWith(title: 'Nytt namn')
            else if (r.id != 'r11')
              r,
        ];
      };

      final n = await service.saveAnswer(
        rawLine: 'zhoug',
        ingredientId: 'koriander',
      );

      expect(saved.map((r) => r.id), isNot(contains('r11')));
      expect(saved.last.id, 'r10');
      expect(saved.last.title, 'Nytt namn');
      expect(own, hasLength(11));
      expect(own.map(milk).toSet(), {TriState.free});
      expect(n, 11);
    });

    test('says why it was not stored, and changes nothing', () async {
      await households([_home({})]);
      own = [
        await tag(_recipe('with', ['1 dl zhoug'])),
      ];
      for (final reason in [
        HouseholdMeaningFailure.offline,
        HouseholdMeaningFailure.refused,
        HouseholdMeaningFailure.full,
      ]) {
        repository.refusal = HouseholdMeaningException(reason);
        await expectLater(
          service.saveAnswer(rawLine: 'zhoug', ingredientId: 'koriander'),
          _fails(reason),
        );
      }
      repository.refusal = StateError('x');
      await expectLater(
        service.saveAnswer(rawLine: 'zhoug', ingredientId: 'koriander'),
        _fails(HouseholdMeaningFailure.unknown),
      );
      expect(service.currentStamp('zhoug'), isNull);
      expect(tagging.asked, isEmpty);
    });

    test('refuses a line or an ingredient that cannot be used', () async {
      await households([_home({})]);
      for (final row in ['1 lök', 'zhoug och salt', 'mjölkfri zhoug']) {
        await expectLater(
          service.saveAnswer(rawLine: row, ingredientId: 'koriander'),
          _fails(HouseholdMeaningFailure.notAnswerable),
        );
      }
      await expectLater(
        service.saveAnswer(rawLine: 'zhoug', ingredientId: 'finns-inte'),
        _fails(HouseholdMeaningFailure.refused),
      );
      expect(repository.writes, isEmpty);
    });

    group('is refused when the account changes on the way', () {
      void switchAccount() {
        uid = 'johan';
        account.add('johan');
      }

      test('while the line or the ingredient is looked up', () async {
        await households([_home({})]);
        registry.onRead = () async {
          registry.onRead = null;
          switchAccount();
          await pumpEventQueue();
          repository.streams['johan']!.add([
            _home({}, id: 'other', members: ['johan']),
          ]);
          await pumpEventQueue();
        };
        await expectLater(
          service.saveAnswer(rawLine: 'zhoug', ingredientId: 'koriander'),
          _fails(HouseholdMeaningFailure.refused),
        );
        expect(repository.writes, isEmpty);
      });

      test('while the household is looked for, and for a removal', () async {
        await households([]);
        repository.onServer = [_home({})];
        repository.onServerRead = switchAccount;
        await expectLater(
          service.removeAnswer('zhoug'),
          _fails(HouseholdMeaningFailure.refused),
        );
        expect(repository.writes, isEmpty);
      });
    });

    test('an account that signs in during the retagging sends nothing of '
        'the one before', () async {
      await households([_home({})]);
      own = [
        await tag(_recipe('r', ['zhoug'])),
      ];
      final waiting = Completer<void>();
      final reached = Completer<void>();
      tagging = _Tagging((r) async {
        if (!reached.isCompleted) reached.complete();
        await waiting.future;
        return r;
      });

      final saved = service.saveAnswer(
        rawLine: 'zhoug',
        ingredientId: 'koriander',
      );
      await reached.future;
      uid = 'johan';
      account.add('johan');
      await pumpEventQueue();
      waiting.complete();
      await saved;

      expect(repository.writes, hasLength(1));
      expect(answered, isEmpty);
    });

    test('makes a household only when the server says there is none', () async {
      await households([]);
      await service.saveAnswer(rawLine: 'zhoug', ingredientId: 'koriander');
      expect(created, ['malin']);
      expect(repository.writes.single.$1, 'new-home');

      created.clear();
      repository.onServer = [_home({}, id: 'elsewhere')];
      await service.saveAnswer(rawLine: 'zhoug', ingredientId: 'onion');
      expect(created, isEmpty);
      expect(repository.writes.last.$1, 'elsewhere');

      repository.refusal = const HouseholdMeaningException(
        HouseholdMeaningFailure.offline,
      );
      await expectLater(
        service.saveAnswer(rawLine: 'zhoug', ingredientId: 'onion'),
        _fails(HouseholdMeaningFailure.offline),
      );
      expect(created, isEmpty);
    });
  });

  test('other members\' answers share one budget for retagging', () async {
    await households([_home({})]);
    own = [
      for (final name in ['zhoug', 'mirepoix'])
        for (var i = 0; i < 60; i++)
          await tag(_recipe('$name$i', ['1 dl $name'])),
    ];
    await households([
      _home({'zhoug': 'koriander'}),
    ]);
    await households([
      _home({'zhoug': 'koriander', 'mirepoix': 'onion'}),
    ]);
    expect(
      [for (final round in tagging.asked) round.length],
      [60, HouseholdMeaningService.maxRetags - 60],
    );
  });

  test(
    'another member\'s answer reaches the recipes while the app is open',
    () async {
      await households([_home({})]);
      own = [
        await tag(_recipe('with', ['1 dl zhoug'])),
      ];
      await households([
        _home({'zhoug': 'koriander'}),
      ]);
      expect(milk(own.single), TriState.free);
      await households([
        _home({'zhoug': 'cream'}),
      ]);
      expect(milk(own.single), TriState.contains);
    },
  );
}
