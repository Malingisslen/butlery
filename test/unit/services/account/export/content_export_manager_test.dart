/// Direct unit tests for [ContentExportManager] (BUT-1438, BUT-1401 follow-up).
///
/// Proves the GDPR Article-15/20 *content* export contract across the
/// record types this manager owns, among them: recipes (personal), menus
/// (personal + shared), shopping lists with items, personal tags, personal
/// tag groups, cook snaps, cook events, pantry items, activity events,
/// weekly menu plans, and group weekly menu plans. Each method must surface
/// its record-type key with rows reshaped (source `id` → typed id key,
/// payload under `data`) and a `total_count`. A dropped type would fail a
/// key assertion here while the assembled bundle stayed green.
///
/// Mocking: every dependency is a constructor seam, so we inject `Fake`
/// repos returning canned rows — no emulator, no ServiceLocator. The recipe
/// repo fake must `implement FirebaseRecipeRepository` because the manager
/// gates recipe export on an `is FirebaseRecipeRepository` check.
library;

import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/repositories/firebase/firebase_data_export_repository.dart';
import 'package:butlery/repositories/firebase/firebase_personal_tag_group_repository.dart';
import 'package:butlery/repositories/firebase/firebase_personal_tag_repository.dart';
import 'package:butlery/repositories/firebase/firebase_recipe_repository.dart';
import 'package:butlery/repositories/interfaces/activity_event_repository.dart';
import 'package:butlery/repositories/interfaces/cook_event_repository.dart';
import 'package:butlery/repositories/interfaces/cook_snap_repository.dart';
import 'package:butlery/repositories/interfaces/group_weekly_menu_plan_repository.dart';
import 'package:butlery/repositories/interfaces/pantry_repository.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/account/export/content_export_manager.dart';
import 'package:butlery/services/account/export/export_pagination_helper.dart';
import 'package:butlery/services/account/export/shared_shopping_list_export.dart';
import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart' show DayOfWeek;
import 'package:butlery/models/unified/shopping_item_origin.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/services/shopping/restorable_rows.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';

import '../../../../infrastructure/factories/recipe_factory.dart';

class _FakeRecipeRepository extends Fake implements FirebaseRecipeRepository {
  _FakeRecipeRepository({this.personal = const []});
  final List<Map<String, dynamic>> personal;

  @override
  Future<List<Map<String, dynamic>>> exportPersonalRecipesByUser(
    String userId, {
    int maxDocuments = 1000,
  }) async => personal;
}

class _FakeDataExportRepository extends Fake
    implements FirebaseDataExportRepository {
  _FakeDataExportRepository({
    this.personalMenus = const [],
    this.sharedMenus = const [],
    this.shoppingLists = const [],
    this.sharedOwned = const [],
    this.sharedMember = const [],
    this.ingredientSuggestions = const [],
  });
  final List<Map<String, dynamic>> personalMenus;
  final List<Map<String, dynamic>> sharedMenus;
  final List<Map<String, dynamic>> shoppingLists;
  final List<Map<String, dynamic>> sharedOwned;
  final List<Map<String, dynamic>> sharedMember;
  // BUT-2028.
  final List<Map<String, dynamic>> ingredientSuggestions;

  int? capturedMaxLists;

  // Sentinel default (NOT the real 500), same shape as `_FakePantryRepository`:
  // Dart fills in the callee's default when the caller omits a named argument,
  // so the default decides what a dropped `maxDocuments:` looks like here.
  // `take(-1)` throws, the section falls into its catch, and both truncation
  // cases redden on a missing key.
  @override
  Future<List<Map<String, dynamic>>> exportIngredientSuggestions(
    String userId, {
    int maxDocuments = -1,
  }) async => ingredientSuggestions.take(maxDocuments).toList();

  @override
  Future<List<Map<String, dynamic>>> exportSharedShoppingListsOwned(
    String userId, {
    int maxDocuments = 500,
  }) async => sharedOwned;

  @override
  Future<List<Map<String, dynamic>>> exportSharedShoppingListsAsMember(
    String userId, {
    int maxDocuments = 500,
  }) async => sharedMember;

  @override
  Future<List<Map<String, dynamic>>> exportPersonalMenus(
    String userId, {
    int maxDocuments = 1000,
  }) async => personalMenus;

  @override
  Future<List<Map<String, dynamic>>> exportSharedMenusByOwner(
    String userId, {
    int maxDocuments = 1000,
  }) async => sharedMenus;

  // Sentinel default (NOT the real 1000), same shape as `_FakePantryRepository`.
  // Shopping lists is the migrated section whose fetch parameter is NAMED
  // `maxLists` rather than `maxDocuments`. (`exportCookEvents` passes `limit:`,
  // the same shape, and its fake captures nothing, so that one is unpinned.)
  @override
  Future<List<Map<String, dynamic>>> exportPersonalShoppingLists(
    String userId, {
    int maxLists = -1,
    int maxItemsPerList = 500,
  }) async {
    capturedMaxLists = maxLists;
    return shoppingLists;
  }
}

class _FakePersonalTagRepository extends Fake
    implements FirebasePersonalTagRepository {
  _FakePersonalTagRepository(this.rows);
  final List<Map<String, dynamic>> rows;

  @override
  Future<List<Map<String, dynamic>>> exportAllByUser(
    String userId, {
    int maxDocuments = 1000,
  }) async => rows;
}

class _FakePersonalTagGroupRepository extends Fake
    implements FirebasePersonalTagGroupRepository {
  _FakePersonalTagGroupRepository(this.rows);
  final List<Map<String, dynamic>> rows;

  @override
  Future<List<Map<String, dynamic>>> exportAllByUser(
    String userId, {
    int maxDocuments = 1000,
  }) async => rows;
}

class _FakeCookSnapRepository extends Fake implements CookSnapRepository {
  _FakeCookSnapRepository(this.rows);
  final List<Map<String, dynamic>> rows;

  @override
  Future<List<Map<String, dynamic>>> exportCookSnapsByUser(
    String userId, {
    int maxDocuments = 1000,
  }) async => rows;
}

class _FakeCookEventRepository extends Fake implements CookEventRepository {
  _FakeCookEventRepository(this.rows);
  final List<Map<String, dynamic>> rows;

  @override
  Future<List<Map<String, dynamic>>> exportCookEventsByUser(
    String userId, {
    int? limit,
  }) async => rows;
}

class _FakePantryRepository extends Fake implements PantryRepository {
  _FakePantryRepository(this.rows);
  final List<Map<String, dynamic>> rows;
  int? capturedMaxDocuments;

  // Sentinel default (NOT the real 1000): Dart fills in the callee's default
  // when the caller omits a named arg, so if production ever stops passing
  // `maxDocuments`, capturedMaxDocuments becomes -1 and the forwarding test
  // fails — the false-green BUT-1440 guards against.
  @override
  Future<List<Map<String, dynamic>>> exportAllByUser(
    String userId, {
    int maxDocuments = -1,
  }) async {
    capturedMaxDocuments = maxDocuments;
    return rows;
  }
}

class _FakeActivityEventRepository extends Fake
    implements ActivityEventRepository {
  _FakeActivityEventRepository(this.rows);
  final List<Map<String, dynamic>> rows;

  @override
  Future<List<Map<String, dynamic>>> exportEventsByUser(
    String userId, {
    int maxDocuments = 1000,
  }) async => rows;
}

class _FakeWeeklyMenuPlanRepository extends Fake
    implements WeeklyMenuPlanRepository {
  _FakeWeeklyMenuPlanRepository(this.rows);
  final List<Map<String, dynamic>> rows;

  @override
  Future<List<Map<String, dynamic>>> exportAllByUser(
    String userId, {
    int maxDocuments = 260,
  }) async => rows;
}

class _FakeGroupWeeklyMenuPlanRepository extends Fake
    implements GroupWeeklyMenuPlanRepository {
  _FakeGroupWeeklyMenuPlanRepository(this.rows);
  final List<Map<String, dynamic>> rows;

  @override
  Future<List<Map<String, dynamic>>> exportPlansForParticipant(
    String userId, {
    int maxDocuments = 260,
  }) async => rows;
}

/// BUT-1760: every export read raises [error], so each section's catch block
/// is the only thing that can shape the result. `Fake.noSuchMethod` would raise
/// a bare `UnimplementedError` — useless here, because the defect under test is
/// what happens to an exception whose STRING carries other people's identifiers.
mixin _AlwaysThrows on Fake {
  Object get error;

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<Never>.error(error);
}

class _ThrowingRecipeRepository extends Fake
    with _AlwaysThrows
    implements FirebaseRecipeRepository {
  _ThrowingRecipeRepository(this.error);
  @override
  final Object error;
}

class _ThrowingDataExportRepository extends Fake
    with _AlwaysThrows
    implements FirebaseDataExportRepository {
  _ThrowingDataExportRepository(this.error);
  @override
  final Object error;
}

class _ThrowingPersonalTagRepository extends Fake
    with _AlwaysThrows
    implements FirebasePersonalTagRepository {
  _ThrowingPersonalTagRepository(this.error);
  @override
  final Object error;
}

class _ThrowingPersonalTagGroupRepository extends Fake
    with _AlwaysThrows
    implements FirebasePersonalTagGroupRepository {
  _ThrowingPersonalTagGroupRepository(this.error);
  @override
  final Object error;
}

class _ThrowingCookSnapRepository extends Fake
    with _AlwaysThrows
    implements CookSnapRepository {
  _ThrowingCookSnapRepository(this.error);
  @override
  final Object error;
}

class _ThrowingCookEventRepository extends Fake
    with _AlwaysThrows
    implements CookEventRepository {
  _ThrowingCookEventRepository(this.error);
  @override
  final Object error;
}

class _ThrowingPantryRepository extends Fake
    with _AlwaysThrows
    implements PantryRepository {
  _ThrowingPantryRepository(this.error);
  @override
  final Object error;
}

class _ThrowingActivityEventRepository extends Fake
    with _AlwaysThrows
    implements ActivityEventRepository {
  _ThrowingActivityEventRepository(this.error);
  @override
  final Object error;
}

class _ThrowingWeeklyMenuPlanRepository extends Fake
    with _AlwaysThrows
    implements WeeklyMenuPlanRepository {
  _ThrowingWeeklyMenuPlanRepository(this.error);
  @override
  final Object error;
}

class _ThrowingGroupWeeklyMenuPlanRepository extends Fake
    with _AlwaysThrows
    implements GroupWeeklyMenuPlanRepository {
  _ThrowingGroupWeeklyMenuPlanRepository(this.error);
  @override
  final Object error;
}

ContentExportManager _explodingManager(Object error) => ContentExportManager(
  recipeRepository: _ThrowingRecipeRepository(error),
  dataExportRepository: _ThrowingDataExportRepository(error),
  personalTagRepository: _ThrowingPersonalTagRepository(error),
  personalTagGroupRepository: _ThrowingPersonalTagGroupRepository(error),
  cookSnapRepository: _ThrowingCookSnapRepository(error),
  cookEventRepository: _ThrowingCookEventRepository(error),
  pantryRepository: _ThrowingPantryRepository(error),
  activityEventRepository: _ThrowingActivityEventRepository(error),
  weeklyMenuPlanRepository: _ThrowingWeeklyMenuPlanRepository(error),
  groupWeeklyMenuPlanRepository: _ThrowingGroupWeeklyMenuPlanRepository(error),
);

Map<String, dynamic> _recipeRow(String prefix, int i) => {
  'id': '$prefix$i',
  'data': {'title': 'r$i'},
};

ContentExportManager _manager({
  _FakeRecipeRepository? recipes,
  _FakeDataExportRepository? exports,
  List<Map<String, dynamic>> personalTags = const [],
  List<Map<String, dynamic>> personalTagGroups = const [],
  List<Map<String, dynamic>> cookSnaps = const [],
  List<Map<String, dynamic>> cookEvents = const [],
  List<Map<String, dynamic>> pantry = const [],
  List<Map<String, dynamic>> activityEvents = const [],
  List<Map<String, dynamic>> weeklyMenus = const [],
  List<Map<String, dynamic>> groupMenus = const [],
}) {
  return ContentExportManager(
    recipeRepository: recipes ?? _FakeRecipeRepository(),
    dataExportRepository: exports ?? _FakeDataExportRepository(),
    personalTagRepository: _FakePersonalTagRepository(personalTags),
    personalTagGroupRepository: _FakePersonalTagGroupRepository(
      personalTagGroups,
    ),
    cookSnapRepository: _FakeCookSnapRepository(cookSnaps),
    cookEventRepository: _FakeCookEventRepository(cookEvents),
    pantryRepository: _FakePantryRepository(pantry),
    activityEventRepository: _FakeActivityEventRepository(activityEvents),
    weeklyMenuPlanRepository: _FakeWeeklyMenuPlanRepository(weeklyMenus),
    groupWeeklyMenuPlanRepository: _FakeGroupWeeklyMenuPlanRepository(
      groupMenus,
    ),
  );
}

void main() {
  group('ContentExportManager.exportRecipes (BUT-1438)', () {
    // BUT-1801 removed the second source. A "top-level legacy" leg used to be
    // exported beside this one under `'type': 'unified'`; it read a collection
    // no rule grants, so in production it threw `permission-denied` and the
    // catch around BOTH legs returned `recipes-export-failed` for the whole
    // section. Nothing here caught it because `Fake` answers whatever the test
    // asks for. There is one source now, and it is still typed, because the
    // key is in every shipped bundle's schema.
    test('includes personal recipes, typed', () async {
      final manager = _manager(
        recipes: _FakeRecipeRepository(
          personal: [
            {
              'id': 'rp1',
              'data': {'title': 'Soup'},
            },
          ],
        ),
      );

      final result = await manager.exportRecipes('user-uid');

      // Guard the runtime `is FirebaseRecipeRepository` branch (production
      // line ~93): if the fake ever stopped satisfying that check, the export
      // branch would be skipped silently and `recipes` would be empty — a
      // false green. A non-empty recipes list proves the branch ran.
      expect(
        result['recipes'],
        isNotEmpty,
        reason: 'the is-FirebaseRecipeRepository export branch must have run',
      );
      expect(result['recipes'], [
        {
          'recipe_id': 'rp1',
          'type': 'personal',
          'data': {'title': 'Soup'},
        },
      ]);
      expect(result['total_count'], 1);
    });
  });

  group('ContentExportManager.exportRecipes baked-in parts (BUT-2519)', () {
    test(
      'a stored dish ships its parts and step headings, JSON-safe',
      () async {
        final dish =
            RecipeFactory.build(
              id: 'dish',
              title: 'Dillkött',
              instructions: ['Koka', 'Rör'],
            ).core.copyWith(
              instructionSections: ['', 'Sås'],
              embeddedParts: const [
                EmbeddedPart(
                  heading: 'Sås',
                  sourceTitle: 'Dillsås',
                  status: EmbeddedPartStatus.missing,
                  sourceRecipeId: 'r-sas',
                  sourceIngredients: ['2 dl grädde'],
                ),
              ],
            );
        final manager = _manager(
          recipes: _FakeRecipeRepository(
            personal: [
              {'id': 'dish', 'data': dish.toFirestore()},
            ],
          ),
        );

        final result = await manager.exportRecipes('user-uid');

        expect(() => json.encode(result), returnsNormally);
        final row = (result['recipes'] as List).single['data'] as Map;
        expect(row['instructionSections'], ['', 'Sås']);
        final part = (row['embeddedParts'] as List).single as Map;
        expect(part['status'], 'missing');
        expect(part['heading'], 'Sås');
        expect(part['sourceTitle'], 'Dillsås');
        expect(part['sourceRecipeId'], 'r-sas');
        expect(part['sourceIngredients'], ['2 dl grädde']);
      },
    );
  });

  group('ContentExportManager.exportMenus (BUT-1438)', () {
    test('includes personal and shared-by-owner menus', () async {
      final manager = _manager(
        exports: _FakeDataExportRepository(
          personalMenus: [
            {
              'id': 'm1',
              'data': {'name': 'Personal'},
            },
          ],
          sharedMenus: [
            {
              'id': 'm2',
              'data': {'name': 'Shared'},
            },
          ],
        ),
      );

      final result = await manager.exportMenus('user-uid');

      // Order is deterministic: personal menus are appended before shared.
      expect(result['menus'], [
        {
          'menu_id': 'm1',
          'data': {'name': 'Personal'},
        },
        {
          'menu_id': 'm2',
          'type': 'shared',
          'data': {'name': 'Shared'},
        },
      ]);
      expect(result['total_count'], 2);
    });
  });

  group('ContentExportManager.exportShoppingLists (BUT-1438)', () {
    test('includes lists with their nested items reshaped', () async {
      final manager = _manager(
        exports: _FakeDataExportRepository(
          shoppingLists: [
            {
              'id': 'list1',
              'data': {'name': 'Groceries'},
              'items': [
                {
                  'id': 'item1',
                  'data': {'name': 'Milk'},
                },
              ],
            },
          ],
        ),
      );

      final result = await manager.exportShoppingLists('user-uid');

      final lists = result['shopping_lists'] as List;
      expect(lists, hasLength(1));
      final list = lists.single as Map<String, dynamic>;
      expect(list['list_id'], 'list1');
      expect(list['list_info'], {'name': 'Groceries'});
      expect(list['items'], [
        {
          'item_id': 'item1',
          'data': {'name': 'Milk'},
        },
      ]);
      expect(result['total_count'], 1);
    });

    test(
      'forwards the N+1 probe size to the repo\'s maxLists parameter '
      '(BUT-1662)',
      () async {
        // Shopping lists is the only section whose fetch parameter is named
        // `maxLists`, not `maxDocuments` — a rename-shaped slip here would
        // silently drop the cap to the repo default and break the truncation
        // probe. Paired with the sentinel default on the fake, this fails if
        // production stops forwarding.
        final exports = _FakeDataExportRepository();
        final manager = _manager(exports: exports);

        await manager.exportShoppingLists('user-uid');

        expect(
          exports.capturedMaxLists,
          ExportPaginationHelper.getLimitForType('shopping_lists') + 1,
        );
      },
    );

    // A Timestamp on the list document used to reach the encoder untouched.
    // `DataExportService` rethrows out of its encode, so one such field threw
    // JsonUnsupportedObjectError out of the WHOLE GDPR export, not just this
    // section.
    test(
      'sanitizes list_info so a Timestamp cannot break jsonEncode',
      () async {
        final manager = _manager(
          exports: _FakeDataExportRepository(
            shoppingLists: [
              {
                'id': 'list1',
                'data': {
                  'name': 'Groceries',
                  'createdAt': Timestamp.fromDate(DateTime.utc(2026, 7, 25)),
                },
                'items': const <Map<String, dynamic>>[],
              },
            ],
          ),
        );

        final result = await manager.exportShoppingLists('user-uid');

        final list = (result['shopping_lists'] as List).single as Map;
        final info = list['list_info'] as Map;
        expect(info['name'], 'Groceries');
        expect(info['createdAt'], isNot(isA<Timestamp>()));
        expect(() => jsonEncode(result), returnsNormally);
      },
    );
  });

  group('ContentExportManager — single-collection record types (BUT-1438)', () {
    test(
      'exportPersonalTags includes tag records under personal_tags',
      () async {
        final manager = _manager(
          personalTags: [
            {
              'id': 't1',
              'data': {'name': 'Quick'},
            },
          ],
        );

        final result = await manager.exportPersonalTags('user-uid');

        expect(result['personal_tags'], [
          {
            'tag_id': 't1',
            'data': {'name': 'Quick'},
          },
        ]);
        expect(result['total_count'], 1);
      },
    );

    test('exportPersonalTagGroups includes group records', () async {
      final manager = _manager(
        personalTagGroups: [
          {
            'id': 'g1',
            'data': {'name': 'Cuisine'},
          },
        ],
      );

      final result = await manager.exportPersonalTagGroups('user-uid');

      expect(result['personal_tag_groups'], [
        {
          'group_id': 'g1',
          'data': {'name': 'Cuisine'},
        },
      ]);
      expect(result['total_count'], 1);
    });

    test('exportCookSnaps includes snap records', () async {
      final manager = _manager(
        cookSnaps: [
          {
            'id': 's1',
            'data': {'photo': 'url'},
          },
        ],
      );

      final result = await manager.exportCookSnaps('user-uid');

      expect(result['cook_snaps'], [
        {
          'snap_id': 's1',
          'data': {'photo': 'url'},
        },
      ]);
      expect(result['total_count'], 1);
    });

    test('exportCookEvents includes cook-event records', () async {
      final manager = _manager(
        cookEvents: [
          {
            'id': 'e1',
            'data': {'recipeId': 'r1'},
          },
        ],
      );

      final result = await manager.exportCookEvents('user-uid');

      expect(result['recipe_cook_events'], [
        {
          'event_id': 'e1',
          'data': {'recipeId': 'r1'},
        },
      ]);
      expect(result['total_count'], 1);
    });

    test('exportPantryItems includes pantry records', () async {
      final manager = _manager(
        pantry: [
          {
            'id': 'p1',
            'data': {'name': 'Flour'},
          },
        ],
      );

      final result = await manager.exportPantryItems('user-uid');

      expect(result['pantry_items'], [
        {
          'item_id': 'p1',
          'data': {'name': 'Flour'},
        },
      ]);
      expect(result['total_count'], 1);
    });

    test(
      'exportPantryItems forwards its computed limit to the repo (BUT-1440)',
      () async {
        // Regression guard: pantry was the lone export method that computed
        // its limit (for the `truncated` flag) but did not pass it to the
        // repo, so the repo silently fell back to its own default.
        //
        // BUT-1662: the forwarded value is now cap + 1 — the N+1 truncation
        // probe fetches one past the cap so a complete export of exactly `cap`
        // rows stays distinguishable from a clipped one.
        final pantryRepo = _FakePantryRepository(const []);
        final manager = ContentExportManager(
          recipeRepository: _FakeRecipeRepository(),
          dataExportRepository: _FakeDataExportRepository(),
          personalTagRepository: _FakePersonalTagRepository(const []),
          personalTagGroupRepository: _FakePersonalTagGroupRepository(const []),
          cookSnapRepository: _FakeCookSnapRepository(const []),
          cookEventRepository: _FakeCookEventRepository(const []),
          pantryRepository: pantryRepo,
          activityEventRepository: _FakeActivityEventRepository(const []),
          weeklyMenuPlanRepository: _FakeWeeklyMenuPlanRepository(const []),
          groupWeeklyMenuPlanRepository: _FakeGroupWeeklyMenuPlanRepository(
            const [],
          ),
        );

        await manager.exportPantryItems('user-uid');

        expect(
          pantryRepo.capturedMaxDocuments,
          ExportPaginationHelper.getLimitForType('pantry_items') + 1,
        );
      },
    );

    test(
      'exportPantryItems flags truncated only when rows were actually '
      'omitted (BUT-1662)',
      () async {
        // Boundary contract: below the cap and EXACTLY at the cap the export
        // is complete, so `truncated` must be absent — the pre-BUT-1662
        // `length >= cap` test stamped a complete cap-sized export as
        // truncated, a false incompleteness claim on a GDPR bundle. Only when
        // the source holds more than the cap (the N+1 probe returns cap + 1)
        // may the flag appear, and the payload is trimmed back to the cap.
        // The fake echoes whatever rows it is given, so we can drive all three
        // sides of the boundary directly. The cap is DERIVED: re-tuning it is a
        // config change, not a behaviour regression, and must not fail here.
        final cap = ExportPaginationHelper.getLimitForType('pantry_items');
        Map<String, dynamic> row(int i) => {
          'id': 'p$i',
          'data': {'name': 'item$i'},
        };

        final belowCap = _manager(
          pantry: List.generate(3, row),
        );
        final belowResult = await belowCap.exportPantryItems('user-uid');
        expect(belowResult.containsKey('truncated'), isFalse);
        expect(belowResult['total_count'], 3);

        final atCap = _manager(
          pantry: List.generate(cap, row),
        );
        final atResult = await atCap.exportPantryItems('user-uid');
        expect(atResult.containsKey('truncated'), isFalse);
        expect(atResult['total_count'], cap);

        final overCap = _manager(
          pantry: List.generate(cap + 1, row),
        );
        final overResult = await overCap.exportPantryItems('user-uid');
        expect(overResult['truncated'], isTrue);
        expect(overResult['total_count'], cap);
      },
    );

    // The recipes counterpart of the BUT-1662 "two complete legs sum past the
    // cap" test is GONE, not forgotten, and so is its "only the top-level leg
    // clipped" sibling: recipes have ONE source since BUT-1801, so no fixture
    // can stage a second leg. The menus tests below still stage both halves of
    // that OR, and `exportRecipes`'s own flag stays pinned by the clipped-leg
    // test immediately following.

    test(
      'exportRecipes stamps truncated when the personal-recipe leg clipped '
      '(BUT-1662)',
      () async {
        // The whole guard for `exportRecipes`'s truncation flag now that
        // there is one source: drop the flag and this test reddens.
        final cap = ExportPaginationHelper.getLimitForType('recipes');

        final manager = _manager(
          recipes: _FakeRecipeRepository(
            personal: List.generate(cap + 1, (i) => _recipeRow('p', i)),
          ),
        );

        final result = await manager.exportRecipes('user-uid');

        expect(result['truncated'], isTrue);
        // Trimmed back to the cap. The flag is the only thing that tells the
        // reader of the bundle rows are missing, so a clipped export claiming
        // completeness is the dangerous direction for Art. 15.
        expect(result['total_count'], cap);
      },
    );

    test(
      'exportRecipes omits truncated below the cap AND exactly at it '
      '(BUT-1662 recall control)',
      () async {
        // The other half of the boundary, and the one BUT-1801 accidentally
        // removed: deleting the two-leg test took the section's ONLY assertion
        // that the flag can be ABSENT. Measured — with that gone, making the
        // stamp unconditional left the whole suite green, so every Art. 15
        // bundle would have claimed its recipe section was clipped when it was
        // complete. That is the BUT-1662 false-positive direction, and recipes
        // was the only capped section in this file without a control for it.
        //
        // Both sides asserted, because `>= cap` and `> cap` differ only at the
        // boundary: the pre-BUT-1662 rule stamped an exactly-cap-sized export
        // as truncated. The pantry section above ships the same trio.
        final cap = ExportPaginationHelper.getLimitForType('recipes');

        final below = await _manager(
          recipes: _FakeRecipeRepository(
            personal: List.generate(cap - 1, (i) => _recipeRow('p', i)),
          ),
        ).exportRecipes('user-uid');
        expect(below.containsKey('truncated'), isFalse);
        expect(below['total_count'], cap - 1);

        final atCap = await _manager(
          recipes: _FakeRecipeRepository(
            personal: List.generate(cap, (i) => _recipeRow('p', i)),
          ),
        ).exportRecipes('user-uid');
        expect(atCap.containsKey('truncated'), isFalse);
        expect(atCap['total_count'], cap);
      },
    );

    test(
      'exportMenus stamps truncated when only the personal-menu leg clipped '
      '(BUT-1662)',
      () async {
        // First half of the menus OR. Without it, an expression collapsed to
        // `shared.truncated` alone stays green — covering only the LAST leg
        // catches collapse-to-first but never collapse-to-last.
        final cap = ExportPaginationHelper.getLimitForType('menus');

        final manager = _manager(
          exports: _FakeDataExportRepository(
            personalMenus: List.generate(
              cap + 1,
              (i) => {
                'id': 'p$i',
                'data': {'name': 'Personal$i'},
              },
            ),
            sharedMenus: [
              {
                'id': 's1',
                'data': {'name': 'Shared'},
              },
            ],
          ),
        );

        final result = await manager.exportMenus('user-uid');

        expect(result['truncated'], isTrue);
        // Personal trimmed back to the cap; the intact shared leg still lands.
        expect(result['total_count'], cap + 1);
        expect((result['menus'] as List).last, {
          'menu_id': 's1',
          'type': 'shared',
          'data': {'name': 'Shared'},
        });
      },
    );

    test(
      'exportMenus stamps truncated when only the shared-menu leg clipped '
      '(BUT-1662)',
      () async {
        // Second half of the menus OR: a regression keeping only
        // `personal.truncated` would leave the test above green.
        final cap = ExportPaginationHelper.getLimitForType('menus');

        final manager = _manager(
          exports: _FakeDataExportRepository(
            personalMenus: [
              {
                'id': 'm1',
                'data': {'name': 'Personal'},
              },
            ],
            sharedMenus: List.generate(
              cap + 1,
              (i) => {
                'id': 's$i',
                'data': {'name': 'Shared$i'},
              },
            ),
          ),
        );

        final result = await manager.exportMenus('user-uid');

        expect(result['truncated'], isTrue);
        expect(result['total_count'], cap + 1);
      },
    );

    test('exportActivityEvents includes activity-event records', () async {
      final manager = _manager(
        activityEvents: [
          {
            'id': 'a1',
            'data': {'kind': 'view'},
          },
        ],
      );

      final result = await manager.exportActivityEvents('user-uid');

      expect(result['activity_events'], [
        {
          'event_id': 'a1',
          'data': {'kind': 'view'},
        },
      ]);
      expect(result['total_count'], 1);
    });

    test('exportWeeklyMenuPlans includes plan records', () async {
      final manager = _manager(
        weeklyMenus: [
          {
            'id': 'w1',
            'data': {'week': 22},
          },
        ],
      );

      final result = await manager.exportWeeklyMenuPlans('user-uid');

      expect(result['weekly_menu_plans'], [
        {
          'plan_id': 'w1',
          'data': {'week': 22},
        },
      ]);
      expect(result['total_count'], 1);
    });

    // BUT-2483: a dish's chosen alternatives, with the allergen or diet each
    // was chosen for, are the person's own data and leave with the week.
    test(
      'exportWeeklyMenuPlans carries the week\'s variants as stored',
      () async {
        final row = const EntryVariant(
          ingredientIndex: 0,
          lineHash: '0123456789abcdef',
          chosen: 'margarin',
          reasonKey: 'mjölk',
          auto: true,
        ).toFirestore('e1');
        final manager = _manager(
          weeklyMenus: [
            {
              'id': 'w1',
              'data': {
                'week': 22,
                'variants': [row],
              },
            },
          ],
        );

        final result = await manager.exportWeeklyMenuPlans('user-uid');

        final data =
            (result['weekly_menu_plans'] as List).single['data'] as Map;
        expect(data['variants'], [
          {
            'entryId': 'e1',
            'ingredientIndex': 0,
            'lineHash': '0123456789abcdef',
            'chosen': 'margarin',
            'kind': 'choice',
            'reasonKey': 'mjölk',
            'auto': true,
            'personId': null,
          },
        ]);
      },
    );

    // BUT-1971 follow-up. Weeks in groups the user has LEFT are not in the
    // export and cannot be: the query that finds them discovers on
    // `memberPermissions`, which a departure clears. The sentence saying so is
    // UNCONDITIONAL because a probe cannot make it conditional — Firestore
    // rules are not filters, so a `contributorUserIds array-contains` query is
    // refused for EVERY caller, measured on the emulator in
    // `weekly-menu-plans-rules.test.ts`. A note derived from such a probe would
    // have fired for people who have left nothing.
    test('drops the erasure handle from the bundle', () async {
      // `contributorUserIds` exists so the deletion cascade can find this
      // document after the roster stops naming someone — so it accumulates the
      // uids of people who have LEFT. No widget renders it, which is why the
      // keep decision for per-dish provenance does not reach it: that decision
      // was re-grounded on the app showing the voters by name.
      final manager = _manager(
        groupMenus: [
          {
            'id': 'gw1',
            'data': {
              'groupId': 'grp1',
              'contributorUserIds': ['user-uid', 'someone-who-left'],
            },
          },
        ],
      );

      final result = await manager.exportGroupWeeklyMenuPlans('user-uid');

      final data =
          (result['group_weekly_menu_plans'] as List).single
              as Map<String, dynamic>;
      expect(
        (data['data'] as Map).containsKey('contributorUserIds'),
        isFalse,
      );
      expect(
        (data['data'] as Map)['groupId'],
        'grp1',
        reason: 'and the rest of the document still ships',
      );
      expect(
        result['data_minimisation'],
        contains('The internal list each week keeps'),
        reason:
            'a withholding the bundle does not name is a silent one — every '
            'sibling section names its own drops. Asserted on the phrase only '
            'THIS sentence carries: `is not included` is one plural away from '
            'the left-groups clause beside it, so it would stop '
            'discriminating the day somebody reworded that one',
      );
      expect(
        result['data_minimisation'],
        isNot(contains('everyone who has been on it')),
        reason: 'BUT-2006',
      );
    });

    test(
      'says outright that weeks in groups you left are not included',
      () async {
        final manager = _manager(groupMenus: const []);

        final result = await manager.exportGroupWeeklyMenuPlans('user-uid');

        expect(
          result['data_minimisation'],
          contains('Weeks in groups you have LEFT are not included at all'),
        );
        expect(
          result['data_minimisation'],
          contains('removed from them when you delete your account'),
          reason:
              'a gap the bundle names must also say what still protects the '
              'requester, or it reads as data kept beyond their reach',
        );
      },
    );

    test(
      'exportGroupWeeklyMenuPlans includes participant plan records',
      () async {
        final manager = _manager(
          groupMenus: [
            {
              'id': 'gw1',
              'data': {'groupId': 'grp1'},
            },
          ],
        );

        final result = await manager.exportGroupWeeklyMenuPlans('user-uid');

        expect(result['group_weekly_menu_plans'], [
          {
            'plan_id': 'gw1',
            'data': {'groupId': 'grp1'},
          },
        ]);
        expect(result['total_count'], 1);
      },
    );

    // BUT-1971 / ADR-0010, Malin's two Art. 15 calls on this collection. They
    // point OPPOSITE WAYS and that asymmetry is the decision. Do not harmonise
    // them. The reasoning is in the dated deviation entries, not here — one
    // version of it was measured false and must not be re-typed.
    test('keeps other members provenance and filters the edit trail', () async {
      final manager = _manager(
        groupMenus: [
          {
            'id': 'gw1',
            'data': {
              'groupId': 'grp1',
              'entries': [
                {
                  'id': 'e1',
                  'proposedBy': 'user-bob',
                  'votedInBy': ['user-bob', 'user-uid'],
                },
              ],
              'editTrail': [
                {'actorId': 'user-uid', 'action': 'removed'},
                {'actorId': 'user-bob', 'subjectId': 'user-uid'},
                {'actorId': 'user-bob', 'subjectId': 'user-cara'},
                'not-a-map',
              ],
            },
          },
        ],
      );

      final result = await manager.exportGroupWeeklyMenuPlans('user-uid');
      final data =
          (result['group_weekly_menu_plans'] as List).single['data']
              as Map<String, dynamic>;

      expect(
        data['entries'],
        [
          {
            'id': 'e1',
            'proposedBy': 'user-bob',
            'votedInBy': ['user-bob', 'user-uid'],
          },
        ],
      );
      expect(data['editTrail'], [
        {'actorId': 'user-uid', 'action': 'removed'},
        {'actorId': 'user-bob', 'subjectId': 'user-uid'},
      ]);
      expect(
        result['data_minimisation'],
        contains('who voted for it'),
        reason:
            'a type-only assertion also passes on the earlier wording, '
            'which described a COUNT while the bundle carries the uid list',
      );
    });

    // The rules cap is `.size() <= 50`, and `.size()` is polymorphic — a
    // 50-key MAP is ALLOWED by it, measured on the emulator. A per-row filter
    // alone would skip such a value entirely and ship it whole.
    test('a trail that is not a list is dropped, not exported whole', () async {
      final manager = _manager(
        groupMenus: [
          {
            'id': 'gw1',
            'data': {
              'groupId': 'grp1',
              'editTrail': {'someone-elses': 'secret'},
            },
          },
        ],
      );

      final result = await manager.exportGroupWeeklyMenuPlans('user-uid');
      final data =
          (result['group_weekly_menu_plans'] as List).single['data']
              as Map<String, dynamic>;

      expect(data['editTrail'], isEmpty);
    });
  });

  // BUT-1732. `exportShoppingLists` only ever read the PERSONAL subcollection,
  // so a household that shops from a shared list had its entire shopping
  // history missing from the Article-15 bundle — while the deletion cascade
  // scrubs exactly those documents under Article 17.
  group('exportSharedShoppingLists', () {
    Map<String, dynamic> sharedDoc({
      required String id,
      required String ownerId,
    }) => {
      'id': id,
      'data': {
        'name': 'Veckans handla',
        'ownerId': ownerId,
        'ownerDisplayName': 'Alice A',
        'memberPermissions': {'alice': 'admin', 'bob': 'edit'},
        'contributorUserIds': ['alice', 'bob'],
        'lastActivityByUserId': 'bob',
        'lastActivityByDisplayName': 'Bob B',
        'items': [
          {
            'id': 'i1',
            'name': 'Mjölk',
            'addedByUserId': 'alice',
            'addedByDisplayName': 'Alice A',
          },
          {
            'id': 'i2',
            'name': 'Bröd',
            'addedByUserId': 'bob',
            'addedByDisplayName': 'Bob B',
            'assignedToUserId': 'bob',
            'assignedToDisplayName': 'Bob B',
            // BUT-1732 review: the two fields the first minimisation map
            // MISSED. They are stamped on every tick of a shared list
            // (`togglePurchased`), which makes them the most frequently populated
            // attribution fields on the collection — and the bundle's own
            // data_minimisation line claimed they were dropped.
            'purchasedByUserId': 'bob',
            'purchasedByDisplayName': 'Bob B',
            'lastModifiedByUserId': 'bob',
            'lastModifiedByDisplayName': 'Bob B',
          },
        ],
      },
    };

    test('merges the two probes and records every role', () async {
      final manager = _manager(
        exports: _FakeDataExportRepository(
          sharedOwned: [sharedDoc(id: 'l1', ownerId: 'alice')],
          sharedMember: [
            sharedDoc(id: 'l1', ownerId: 'alice'),
            sharedDoc(id: 'l2', ownerId: 'bob'),
          ],
        ),
      );

      final result = await manager.exportSharedShoppingLists('alice');

      expect(result['total_count'], 2, reason: 'l1 appears in two probes');
      final byId = {
        for (final list in result['shared_shopping_lists'] as List)
          (list as Map)['list_id']: list,
      };
      expect(byId['l1']!['your_roles'], ['member', 'owner']);
      expect(byId['l2']!['your_roles'], ['member']);
    });

    // The minimisation contract, asserted as ABSENCE of the other member's
    // name and PRESENCE of their uid — the BUT-1450 balance. Asserting the row
    // is merely non-null would pass against a manager that copied the document
    // through untouched.
    test('drops other members\' names and keeps their ids', () async {
      final manager = _manager(
        exports: _FakeDataExportRepository(
          sharedOwned: [sharedDoc(id: 'l1', ownerId: 'alice')],
        ),
      );

      final result = await manager.exportSharedShoppingLists('alice');
      final list = (result['shared_shopping_lists'] as List).single as Map;
      final info = list['list_info'] as Map;
      final items = {
        for (final row in list['items'] as List)
          (row as Map)['item_id']: (row['data'] as Map),
      };

      // Alice's own cached name is her own record, so it stays.
      expect(info['ownerDisplayName'], 'Alice A');
      expect(items['i1']!['addedByDisplayName'], 'Alice A');

      // Bob's is another data subject's profile.
      expect(info.containsKey('lastActivityByDisplayName'), isFalse);
      expect(info['lastActivityByUserId'], 'bob');
      expect(items['i2']!.containsKey('addedByDisplayName'), isFalse);
      expect(items['i2']!.containsKey('assignedToDisplayName'), isFalse);
      expect(items['i2']!.containsKey('purchasedByDisplayName'), isFalse);
      expect(items['i2']!.containsKey('lastModifiedByDisplayName'), isFalse);
      expect(items['i2']!['addedByUserId'], 'bob');
      expect(items['i2']!['purchasedByUserId'], 'bob');
      expect(items['i2']!['lastModifiedByUserId'], 'bob');
      expect(items['i2']!['name'], 'Bröd', reason: 'the row itself stays');

      // Access control is the requester's own record too.
      expect((info['memberPermissions'] as Map).keys, contains('bob'));
      expect(result['data_minimisation'], isNotNull);
      expect(info.containsKey('items'), isFalse);
    });

    // BUT-1732 review: the map enumerated FOUR of the six persisted
    // `*DisplayName` fields, so the two most frequently written ones shipped
    // raw while the bundle claimed otherwise. Enumeration by hand is the
    // defect; this reads the models' own key sets, so a new attribution field
    // cannot be added without either appearing in the map or reddening here.
    test('every persisted *DisplayName field is covered by the map', () {
      Set<String> persistedKeys() => {
        ...UnifiedShoppingList.collaborative(
          name: 'x',
          ownerId: 'alice',
          ownerDisplayName: 'Alice',
          memberPermissions: const {'alice': SharedListPermission.admin},
        ).toFirestore().keys,
        ...UnifiedShoppingItem(
          id: 'i',
          name: 'x',
          amount: 1,
        ).toFirestore().keys,
      };

      final allKeys = persistedKeys();
      final nameKeys = allKeys
          .where((key) => key.endsWith('DisplayName'))
          .toSet();
      final map = SharedShoppingListExport.nameKeysByOwnerIdKey;

      expect(nameKeys, isNotEmpty, reason: 'the key scan must find something');
      expect(
        nameKeys.difference(map.keys.toSet()),
        isEmpty,
        reason:
            'an unlisted *DisplayName field ships another household '
            'member name into a GDPR bundle that says it was dropped',
      );

      // And every paired id key must itself be persisted, or the "keep it when
      // it is yours" branch silently becomes "drop it always".
      for (final idKey in map.values) {
        expect(allKeys, contains(idKey), reason: '$idKey is not persisted');
      }
    });

    // One test per probe, each clipping only its own leg, so a collapse to any
    // single term reddens (the same per-leg shape the recipes and menus
    // sections already carry).
    Map<String, dynamic> lightDoc(String id) => {
      'id': id,
      'data': {
        'name': 'Lista $id',
        'ownerId': 'alice',
        'items': const <Map<String, dynamic>>[],
      },
    };

    for (final leg in ['owned', 'member']) {
      test('stamps truncated when only the $leg probe clipped', () async {
        // Derived, not literal: re-tuning the cap is a config change, not a
        // behaviour regression, and must not fail here.
        final cap = ExportPaginationHelper.getLimitForType(
          'shared_shopping_lists',
        );
        // The N+1 probe: cap + 1 rows means rows were omitted. Ids are
        // leg-unique so the merge cannot dedupe the fixture away.
        final clipped = List.generate(cap + 1, (i) => lightDoc('$leg-$i'));

        final manager = _manager(
          exports: _FakeDataExportRepository(
            sharedOwned: leg == 'owned' ? clipped : const [],
            sharedMember: leg == 'member' ? clipped : const [],
          ),
        );

        final result = await manager.exportSharedShoppingLists('alice');

        expect(result['truncated'], isTrue);
        expect(
          result['total_count'],
          cap,
          reason: 'the payload is trimmed back to the declared cap',
        );
      });
    }

    // The recall control for both above: a section that fits must NOT
    // claim to be incomplete. Exactly AT the cap is the flip point — the
    // pre-BUT-1662 `length >= cap` shape stamped a complete export as
    // truncated, a false incompleteness claim on a GDPR bundle.
    test('a complete section at exactly the cap is not flagged', () async {
      final cap = ExportPaginationHelper.getLimitForType(
        'shared_shopping_lists',
      );
      final manager = _manager(
        exports: _FakeDataExportRepository(
          sharedOwned: List.generate(cap, (i) => lightDoc('o-$i')),
        ),
      );

      final result = await manager.exportSharedShoppingLists('alice');

      expect(result.containsKey('truncated'), isFalse);
      expect(result['total_count'], cap);
    });

    // Empty-safe. A user with no shared lists must get an empty SECTION, not
    // an `error` key: `DataExportService` renders one per record type, and an
    // error there reads to the data subject as "we could not give you this",
    // which is a different Art. 15 answer from "there is nothing".
    test('no shared lists yields an empty, error-free section', () async {
      final manager = _manager(exports: _FakeDataExportRepository());

      final result = await manager.exportSharedShoppingLists('alice');

      expect(result['total_count'], 0);
      expect(result['shared_shopping_lists'], isEmpty);
      expect(result.containsKey('error'), isFalse);
      expect(result.containsKey('truncated'), isFalse);
    });

    // The twin of the personal-list test above, and the one this group was
    // missing. EVERY real document in this collection carries Timestamps —
    // `createdAt`/`updatedAt` on the list, `addedAt`/`purchasedAt`/
    // `lastModifiedAt`/`assignedAt` on the rows — while every other fixture
    // here is Strings and Maps. So both `sanitizeForJson` calls in
    // `_minimiseList` were deletable with this whole group green.
    //
    // `DataExportService` rethrows out of its encode, so one surviving
    // Timestamp throws JsonUnsupportedObjectError out of the ENTIRE
    // GDPR bundle — every section, for the first user who owns a shared list
    // and asks for their data. That is the normal path, not a corner case.
    test(
      'sanitizes list_info AND item rows so a Timestamp cannot break jsonEncode',
      () async {
        final manager = _manager(
          exports: _FakeDataExportRepository(
            sharedOwned: [
              {
                'id': 'list1',
                'data': {
                  'name': 'Delad lista',
                  'ownerId': 'alice',
                  'createdAt': Timestamp.fromDate(DateTime.utc(2026, 7, 25)),
                  'updatedAt': Timestamp.fromDate(DateTime.utc(2026, 7, 29)),
                  'items': [
                    {
                      'id': 'item1',
                      'name': 'Mjölk',
                      'addedByUserId': 'alice',
                      'addedAt': Timestamp.fromDate(DateTime.utc(2026, 7, 26)),
                    },
                  ],
                },
              },
            ],
          ),
        );

        final result = await manager.exportSharedShoppingLists('alice');

        final list = (result['shared_shopping_lists'] as List).single as Map;
        final info = list['list_info'] as Map;
        expect(info['name'], 'Delad lista');
        expect(info['createdAt'], isNot(isA<Timestamp>()));
        expect(info['updatedAt'], isNot(isA<Timestamp>()));

        // The row leg is a SEPARATE sanitizeForJson call, so assert it
        // separately — sanitising only the list would still pass above.
        final row = (list['items'] as List).single as Map;
        expect(row['item_id'], 'item1');
        expect((row['data'] as Map)['addedAt'], isNot(isA<Timestamp>()));

        expect(() => jsonEncode(result), returnsNormally);
      },
    );

    // The position fallback in `_itemId`. Without it a legacy row written
    // without an id exports as `"item_id": null`, and several such rows in one
    // list are mutually indistinguishable in a bundle whose whole purpose is
    // to show the subject their own records.
    test('an item with no usable id still gets a distinct identifier', () async {
      final manager = _manager(
        exports: _FakeDataExportRepository(
          sharedOwned: [
            {
              'id': 'list1',
              'data': {
                'name': 'Delad lista',
                'ownerId': 'alice',
                'items': [
                  {'name': 'Utan id'},
                  {'id': '   ', 'name': 'Blankt id'},
                  {'id': 'real-id', 'name': 'Med id'},
                ],
              },
            },
          ],
        ),
      );

      final result = await manager.exportSharedShoppingLists('alice');

      final rows =
          ((result['shared_shopping_lists'] as List).single as Map)['items']
              as List;
      final ids = rows.map((r) => (r as Map)['item_id']).toList();

      expect(ids, ['row_0', 'row_1', 'real-id']);
      expect(
        ids.toSet(),
        hasLength(3),
        reason:
            'two id-less rows must not collapse to the same identifier — that '
            'is the whole point of the position fallback',
      );
    });
  });

  // BUT-2140 (conditions P1, P2): the restore history rides inside the list
  // document and the rows. The shared-list export only drops display names at
  // the TOP level of a row, so a snapshot that carried a name or uid would
  // ship another member's data unredacted. The fixtures are the models' own
  // output, so a field added to the snapshot is exercised here.
  group('restore history in the Art. 15 export (BUT-2140)', () {
    final at = DateTime.utc(2026, 10, 8, 12);

    // Bob edited and then removed rows; every attribution field is filled.
    Map<String, dynamic> listWithHistory() {
      final bobsRow = UnifiedShoppingItem(
        id: 'i1',
        name: 'Mjölk',
        amount: 1,
        addedByUserId: 'bob',
        addedByDisplayName: 'Bob B',
        purchasedByUserId: 'bob',
        purchasedByDisplayName: 'Bob B',
        lastModifiedByUserId: 'bob',
        lastModifiedByDisplayName: 'Bob B',
        assignedToUserId: 'bob',
        assignedToDisplayName: 'Bob B',
      );
      final edited = RestorableRows.withPrevious(
        bobsRow,
        bobsRow.copyWith(name: 'Havremjölk'),
        at,
      );
      final list = RestorableRows.withRemoved(
        UnifiedShoppingList.collaborative(
          name: 'Veckans handla',
          ownerId: 'alice',
          ownerDisplayName: 'Alice A',
          memberPermissions: const {
            'alice': SharedListPermission.admin,
            'bob': SharedListPermission.edit,
          },
          items: [edited],
        ),
        [bobsRow],
        at,
      );
      return list.toFirestore();
    }

    Iterable<String> keysUnder(Object? node) sync* {
      if (node is Map) {
        for (final e in node.entries) {
          yield e.key.toString();
          yield* keysUnder(e.value);
        }
      } else if (node is List) {
        for (final v in node) {
          yield* keysUnder(v);
        }
      }
    }

    test(
      'a shared list exports previous and recentlyRemoved as plain JSON, '
      'with every key of a full snapshot free of names and uids',
      () async {
        final manager = _manager(
          exports: _FakeDataExportRepository(
            sharedOwned: [
              {'id': 'l1', 'data': listWithHistory()},
            ],
          ),
        );

        final result = await manager.exportSharedShoppingLists('alice');

        // The documents hold Timestamps in nested lists and maps; one left
        // unsanitised throws out of the whole bundle here.
        expect(() => jsonEncode(result), returnsNormally);
        final list = (result['shared_shopping_lists'] as List).single as Map;
        final removed = (list['list_info'] as Map)['recentlyRemoved'] as List;
        final row = ((list['items'] as List).single as Map)['data'] as Map;
        final previous = row['previous'] as Map;

        expect(removed, hasLength(1));
        expect((removed.single as Map)['at'], isA<String>());
        expect(previous['name'], 'Mjölk');
        expect(previous['at'], isA<String>());

        final snapshotKeys = keysUnder([...removed, previous]).toSet();
        expect(snapshotKeys, {
          'id',
          'name',
          'amount',
          'unit',
          'category',
          'note',
          'at',
        });
        expect(
          snapshotKeys.where(
            (k) => k.endsWith('UserId') || k.endsWith('DisplayName'),
          ),
          isEmpty,
        );

        // Bob's name is dropped from the row itself, and is absent from the
        // history he created.
        expect(row.containsKey('addedByDisplayName'), isFalse);
        final history = jsonEncode([removed, previous]);
        expect(history, isNot(contains('Bob B')));
        expect(history, isNot(contains('"bob"')));
      },
    );

    test(
      'a personal list exports previous and recentlyRemoved as plain JSON',
      () async {
        final data = listWithHistory();
        final manager = _manager(
          exports: _FakeDataExportRepository(
            shoppingLists: [
              {
                'id': 'p1',
                'data': data,
                'items': [
                  {'id': 'i1', 'data': (data['items'] as List).single},
                ],
              },
            ],
          ),
        );

        final result = await manager.exportShoppingLists('alice');

        expect(() => jsonEncode(result), returnsNormally);
        final list = (result['shopping_lists'] as List).single as Map;
        expect((list['list_info'] as Map)['recentlyRemoved'], hasLength(1));
        final row = ((list['items'] as List).single as Map)['data'] as Map;
        expect((row['previous'] as Map)['name'], 'Mjölk');
      },
    );
  });

  // BUT-2028: the section's USE of `fetchCapped`. The primitive's boundary is
  // pinned centrally, but `if (entries.truncated) 'truncated': true` is
  // deletable with every other test green — and an undeclared truncation is the
  // dangerous direction, because the data subject reads a clipped bundle as a
  // complete one.
  group('ingredient suggestions truncation (BUT-2028)', () {
    Map<String, dynamic> row(String id) => {
      'id': id,
      'data': {'ingredientName': id},
    };

    // Derived, not literal: re-tuning the cap is a config change, not a
    // behaviour regression, and must not fail here.
    final cap = ExportPaginationHelper.getLimitForType(
      'ingredient_suggestions',
    );

    test('stamps truncated when the N+1 probe clipped', () async {
      final manager = _manager(
        exports: _FakeDataExportRepository(
          ingredientSuggestions: List.generate(cap + 1, (i) => row('s-$i')),
        ),
      );

      final result = await manager.exportIngredientSuggestions('alice');

      expect(result['truncated'], isTrue);
      expect(
        result['total_count'],
        cap,
        reason: 'the payload is trimmed back to the declared cap',
      );
    });

    // The recall control: a section that FITS must not claim to be incomplete.
    // Exactly at the cap is the flip point — the pre-BUT-1662 `length >= cap`
    // shape stamped a complete export as truncated, which is a false
    // incompleteness claim on a GDPR bundle.
    test('a complete section at exactly the cap is not flagged', () async {
      final manager = _manager(
        exports: _FakeDataExportRepository(
          ingredientSuggestions: List.generate(cap, (i) => row('s-$i')),
        ),
      );

      final result = await manager.exportIngredientSuggestions('alice');

      // The absence assertion alone is satisfied by the failure envelope too
      // (it carries neither key), so `total_count` is what makes this case
      // discriminate. Do not simplify it away.
      expect(result.containsKey('truncated'), isFalse);
      expect(result['total_count'], cap);
    });
  });

  /// BUT-1760: the sections used to fail with `{'error': e.toString()}`.
  ///
  /// Two defects in one line. The raw string lands in an Article-15 artifact
  /// the data subject downloads and may forward to a supervisory authority,
  /// and a Firestore refusal string routinely names ANOTHER person's uid, an
  /// internal document path, or a `create_composite` URL embedding field paths
  /// and the project id. And with no `error_code`, the section could only be
  /// named at bundle level by `DataExportService`'s derived fallback — the
  /// manager itself said nothing about WHICH read failed.
  group('ContentExportManager failure envelopes (BUT-1760)', () {
    // A realistic refusal, not a bare Exception: the message is the payload
    // under test. `uid-bob` is a second data subject, so its presence anywhere
    // in the returned map is the leak itself.
    final leaky = FirebaseException(
      plugin: 'cloud_firestore',
      code: 'permission-denied',
      message:
          'Missing or insufficient permissions: '
          'users/uid-alice/blocks/uid-alice_uid-bob',
    );

    // (section phrase used in the authored sentence, error_code, call).
    final cases =
        <
          (
            String,
            String,
            Future<Map<String, dynamic>> Function(
              ContentExportManager,
            ),
          )
        >[
          ('recipes', 'recipes-export-failed', (m) => m.exportRecipes('alice')),
          ('menus', 'menus-export-failed', (m) => m.exportMenus('alice')),
          (
            'shopping lists',
            'shopping-lists-export-failed',
            (m) => m.exportShoppingLists('alice'),
          ),
          (
            'personal tags',
            'personal-tags-export-failed',
            (m) => m.exportPersonalTags('alice'),
          ),
          (
            'personal tag groups',
            'personal-tag-groups-export-failed',
            (m) => m.exportPersonalTagGroups('alice'),
          ),
          (
            'cook snaps',
            'cook-snaps-export-failed',
            (m) => m.exportCookSnaps('alice'),
          ),
          (
            'cook events',
            'recipe-cook-events-export-failed',
            (m) => m.exportCookEvents('alice'),
          ),
          (
            'pantry items',
            'pantry-items-export-failed',
            (m) => m.exportPantryItems('alice'),
          ),
          (
            'activity events',
            'activity-events-export-failed',
            (m) => m.exportActivityEvents('alice'),
          ),
          (
            'weekly menu plans',
            'weekly-menu-plans-export-failed',
            (m) => m.exportWeeklyMenuPlans('alice'),
          ),
          (
            'group weekly menu plans',
            'group-weekly-menu-plans-export-failed',
            (m) => m.exportGroupWeeklyMenuPlans('alice'),
          ),
          // BUT-2028. This table is hand-typed, so a new section does not join
          // it by existing — and the test below is named "every section", a
          // quantifier that goes false silently while staying green.
          (
            'ingredient suggestions',
            'ingredient-suggestions-export-failed',
            (m) => m.exportIngredientSuggestions('alice'),
          ),
        ];

    for (final (section, code, call) in cases) {
      test('$section returns an authored sentence + $code, never the raw '
          'exception', () async {
        final result = await call(_explodingManager(leaky));

        expect(
          result['error'],
          'Could not export $section.',
          reason: 'an authored sentence, not e.toString()',
        );
        expect(
          result['error_code'],
          code,
          reason:
              'the token DataExportService names the failing section by in '
              'export_metadata.warnings',
        );
        // The whole map, not just `error`: a leak anywhere in the section is
        // still a leak in the bundle.
        final encoded = jsonEncode(result);
        expect(
          encoded,
          isNot(contains('uid-bob')),
          reason: "another data subject's uid must never reach the bundle",
        );
        expect(
          encoded,
          isNot(contains('users/uid-alice/blocks')),
          reason: 'internal document paths must never reach the bundle',
        );
        expect(encoded, isNot(contains('permission-denied')));
      });
    }

    test('every section carries its OWN token', () {
      final codes = cases.map((c) => c.$2).toList();
      expect(
        codes.toSet(),
        hasLength(codes.length),
        reason:
            'a shared token would make the bundle-level warning unable to say '
            'which read failed — the reason the codes are authored at all',
      );
    });
  });

  // BUT-2485: a row's dishes are the requester's own list content, so both
  // shopping sections export them whole, recipe names included.
  group('a row\'s dishes in the Art. 15 export (BUT-2485)', () {
    final row = UnifiedShoppingItem(
      id: 'row',
      name: 'Kycklingfilé',
      amount: 600,
      unit: 'g',
      lastModifiedAt: DateTime.utc(2026, 12, 6),
      origins: ShoppingItemOrigins.of(
        const [
          ShoppingItemOrigin(
            recipeId: 'gryta',
            recipeName: 'Mormors kycklinggryta',
            day: DayOfWeek.mon,
            meal: ShoppingOriginMeal.middag,
            amount: 600,
            unit: 'g',
          ),
        ],
        extraAmounts: const [(amount: 2, unit: 'dl')],
      ),
      pantryMark: ShoppingRowPantryMark.checkDate,
    );
    const exportedOrigins = {
      'entries': [
        {
          'recipeId': 'gryta',
          'recipeName': 'Mormors kycklinggryta',
          'day': 'mon',
          'meal': 'middag',
          'amount': 600.0,
          'unit': 'g',
        },
      ],
      'more': 0,
      'dishes': 1,
      'extraAmounts': [
        {'amount': 2.0, 'unit': 'dl'},
      ],
    };

    test('the personal lists section carries them', () async {
      final manager = _manager(
        exports: _FakeDataExportRepository(
          shoppingLists: [
            {
              'id': 'week',
              'data': {'name': 'Vecka 50'},
              'items': [
                {'id': 'row', 'data': row.toFirestore()},
              ],
            },
          ],
        ),
      );

      final result = await manager.exportShoppingLists('user-uid');

      final list = (result['shopping_lists'] as List).single as Map;
      final data = ((list['items'] as List).single as Map)['data'] as Map;
      expect(data['origins'], exportedOrigins);
      expect(data['pantryMark'], 'checkDate');
      expect(() => jsonEncode(result), returnsNormally);
    });

    test('the shared lists section carries them, names included', () async {
      final shared = UnifiedShoppingList.collaborative(
        name: 'Veckans handla',
        ownerId: 'alice',
        ownerDisplayName: 'Alice A',
        memberPermissions: const {
          'alice': SharedListPermission.admin,
          'bob': SharedListPermission.edit,
        },
        items: [row],
      );
      final manager = _manager(
        exports: _FakeDataExportRepository(
          sharedMember: [
            {'id': 'l1', 'data': shared.toFirestore()},
          ],
        ),
      );

      final result = await manager.exportSharedShoppingLists('bob');

      final list = (result['shared_shopping_lists'] as List).single as Map;
      final data = ((list['items'] as List).single as Map)['data'] as Map;
      expect(data['origins'], exportedOrigins);
      expect(data['pantryMark'], 'checkDate');
      expect(() => jsonEncode(result), returnsNormally);
    });
  });
}
