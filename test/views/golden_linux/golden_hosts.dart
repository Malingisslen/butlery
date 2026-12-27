/// P8-U04: hosts for the key screens that are not among the 53 rows.
library;

import 'dart:async';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:file/memory.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart' show WidgetTester, find;
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/cooking/cooking_session.dart';
import 'package:butlery/models/friend_category.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/offline/queued_change.dart';
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/services/persistence_service.dart';
import 'package:butlery/services/presence_service.dart';
import 'package:butlery/services/search_service.dart';
import 'package:butlery/services/tagging/personal_tag_service.dart';
import 'package:butlery/services/tagging/tag_editing_service.dart';
import 'package:butlery/services/unified/friends/friends_service_roles.dart';
import 'package:butlery/services/unified/operations/cooking/cooking_session_module.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/views/settings/cook_history_view.dart';
import 'package:butlery/repositories/interfaces/cook_event_repository.dart';
import 'package:butlery/models/cook_event.dart';
import 'package:butlery/viewmodels/friends_viewmodel.dart';
import 'package:butlery/viewmodels/personal_tag_viewmodel.dart';
import 'package:butlery/viewmodels/recipe_list_viewmodel.dart';
import 'package:butlery/viewmodels/shared_content/shared_content_coordinator_viewmodel.dart';
import 'package:butlery/views/mina_recept_view.dart';
import 'package:butlery/views/more/more_view.dart';
import 'package:butlery/views/sync/sync_queue_view.dart';
import 'package:butlery/widgets/common/profile/dialogs/profile_dialogs.dart';

import '../../infrastructure/builders/recipe_builder.dart';
import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/mock_factory.dart';
import '../../infrastructure/mocks/production_mocks.dart';
import '../../infrastructure/mocks/service_mocks.dart' show MockSearchService;
import '../../infrastructure/mocks/widget_mocks.dart';
import '../design_states/hosts/host_helpers.dart' show OpensOnMount;
import '../design_states/hosts/review_hosts_misc.dart' show reviewMiscHosts;
import '../design_states/hosts/review_hosts_social2.dart'
    show reviewSocial2Hosts;
import '../design_states/state_harness.dart';
import '../design_states/state_host.dart';

/// The deletion dialog with its offer to fetch the data first.
final StateHost deleteAccountDialogHost = StateHost(
  build: (ctx) async => OpensOnMount(
    page: const Scaffold(body: SizedBox.expand()),
    open: (context) =>
        unawaited(ProfileDialogs.showDeleteAccountDialog(context)),
  ),
);

/// Mer with two changes waiting, so the sync band shows.
final StateHost moreHost = StateHost(
  build: (ctx) async {
    ctx.env.queue.set(_changes());
    return const MoreView();
  },
);

/// Väntar på synk with one change draining and one that needs the user.
final StateHost syncQueueHost = StateHost(
  build: (ctx) async {
    ctx.env.queue.set(_changes());
    return SyncQueueView(backTo: sv.moreTitle);
  },
);

/// Mina recept itself: the real [MinaReceptView] over a library of four
/// recipes, shown as a grid.
///
/// The view builds its own RecipeListViewModel, RecipeQueryViewModel and
/// HemViewModel from the locator, so the fakes sit at the service edge
/// (recipes, week plan, pantry, search, persistence) and the view models are
/// the real ones. FriendsViewModel and the shared-content coordinator are the
/// shared mocks.
final StateHost minaReceptHost = minaReceptHostWith();

/// [minaReceptHost] in multi-select with three recipes ticked, so the box
/// from the bottom (MinaReceptSelectionBox) shows.
final StateHost minaReceptSelectingHost = minaReceptHostWith(selecting: true);

/// [minaReceptHost] with a never-cooked recipe and a favourite not cooked for
/// over 90 days, so the discovery shelf shows both its tabs.
final StateHost minaReceptShelfHost = minaReceptHostWith(
  dormantRecipe: true,
  forgottenFavorite: true,
);

/// Its recipes have photos, someone in the household is cooking and tonight's
/// dinner can be moved (HM-30).
///
/// [minaReceptHost], optionally with a never-cooked recipe or a forgotten
/// favourite, which fill the discovery shelf (one shelf with tabs, one per
/// kind) above the cards, and optionally in list mode. Without [profile] the
/// user service has no loaded profile, so Hem draws no "Byt rätt".
StateHost minaReceptHostWith({
  bool dormantRecipe = false,
  bool profile = true,
  bool forgottenFavorite = false,
  bool grid = true,
  bool photos = true,
  bool selecting = false,
  bool party = false,
  bool emptyLibrary = false,
}) => StateHost(
  build: (ctx) async {
    if (photos) {
      CachedNetworkImageProvider.defaultCacheManager = _FixturePhotos();
    }
    final recipeService = MockUnifiedRecipeService()
      ..setRecipeState(
        recipes: emptyLibrary
            ? const []
            : _library(
                dormantRecipe: dormantRecipe,
                forgottenFavorite: forgottenFavorite,
                photos: photos,
              ),
        isInitialized: true,
        currentUserId: _me,
        currentUserDisplayName: 'Malin',
      );
    when(recipeService.initialize).thenAnswer((_) async {});
    TestServiceLocator.registerMock<UnifiedRecipeService>(recipeService);

    // Order is kept as given, so the picture does not depend on a sort.
    registerFallbackValue(SortCriteria.title);
    final search = MockSearchService();
    when(
      () => search.sortRecipes(
        any(),
        any(),
        ascending: any(named: 'ascending'),
      ),
    ).thenAnswer((i) => i.positionalArguments[0] as List<Recipe>);
    TestServiceLocator.registerMock<SearchService>(search);

    // The real view model over the fakes above. A factory, because the view
    // disposes the one it takes.
    TestServiceLocator.registerFactory<RecipeListViewModel>(() {
      final viewModel = RecipeListViewModel(
        recipeService: recipeService,
        searchService: search,
        tagEditingService: TagEditingService(overridesLog: () => null),
      );
      if (selecting) {
        viewModel
          ..enterSelectionMode('r1')
          ..toggleSelection('r2')
          ..toggleSelection('r3');
      }
      return viewModel;
    });

    TestServiceLocator.registerMock<PersistenceService>(
      _ViewModePersistence(grid: grid),
    );
    TestServiceLocator.registerMock<UserService>(
      _SignedInUser(profile: profile),
    );

    TestServiceLocator.registerMock<FriendsViewModel>(
      MockFriendsViewModel(),
    );
    TestServiceLocator.registerMock<SharedContentCoordinatorViewModel>(
      MockFactory.createSharedContentCoordinatorViewModel(),
    );

    final tags = MockPersonalTagService();
    // Without these the view model's load fails and retries on a timer.
    when(tags.getAllTags).thenAnswer((_) async => []);
    when(tags.getAllGroups).thenAnswer((_) async => []);
    when(tags.watchTagsWithGroups).thenAnswer((_) => const Stream.empty());
    TestServiceLocator.registerMock<PersonalTagService>(tags);
    TestServiceLocator.registerMock<PersonalTagViewModel>(
      PersonalTagViewModel(service: tags),
    );

    _registerHousehold();
    final flags = _MockFeatureFlags();
    when(() => flags.isEnabled(any())).thenReturn(false);
    when(
      () => flags.isEnabled(FeatureFlags.enableNotTonight),
    ).thenReturn(true);
    when(
      () => flags.isEnabled(FeatureFlags.enablePartyDinner),
    ).thenReturn(party);
    TestServiceLocator.registerMock<FeatureFlagService>(flags);

    // HemViewModel.fromServices reads these for tonight's dish.
    final plan = _MockWeeklyMenuPlanService();
    when(() => plan.readWeek(any())).thenAnswer(
      (_) async => WeeklyMenuPlanRead(
        plan: party ? _partyTonight() : _tonight(),
        readFailed: false,
      ),
    );
    TestServiceLocator.registerMock<WeeklyMenuPlanService>(plan);
    final pantry = _MockPantryService();
    when(() => pantry.getAll(any())).thenAnswer((_) async => const []);
    TestServiceLocator.registerMock<PantryService>(pantry);

    return const MinaReceptView();
  },
  // The view loads its social data after 1.5 s (_safeLoadSocialData); the
  // runner's own pump is shorter, so let that timer fire inside the test.
  reach: (tester, ctx) async {
    await tester.pump(const Duration(milliseconds: 1600));
    // A photo from disk is found by real IO, which fake time never runs.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pump();
    // An asset decodes outside fake time, so a placeholder illustration no
    // earlier screen in the run has shown would draw blank.
    await tester.runAsync(() async {
      for (final element in find.byType(Image).evaluate()) {
        await precacheImage((element.widget as Image).image, element);
      }
    });
    await tester.pump();
    // A photo fades in, and the picture is taken once it has.
    await tester.pump(const Duration(seconds: 1));
  },
);

const _me = 'test-user-123';

/// Two others in the household are online and one of them is cooking.
void _registerHousehold() {
  UserProfile member(String uid, String name) => UserProfile(
    uid: uid,
    displayName: name,
    email: '$uid@example.com',
    joinedAt: goldenNow,
    lastActiveAt: goldenNow,
  );
  final friends = _MockFriendsReader();
  when(() => friends.currentUserId).thenReturn(_me);
  when(() => friends.friends).thenReturn([
    member('sam', 'Sam'),
    member('alex', 'Alex'),
  ]);
  when(() => friends.categoriesList).thenReturn([
    FriendCategory(
      id: 'home',
      ownerId: _me,
      name: 'Hemma',
      friendUserIds: const ['sam', 'alex'],
    ),
  ]);
  TestServiceLocator.registerMock<FriendsReader>(friends);

  final presence = _MockPresenceService();
  when(() => presence.getMultiplePresenceStream(any())).thenAnswer(
    (_) => Stream.value({
      for (final uid in ['sam', 'alex'])
        uid: UserPresence(
          userId: uid,
          status: PresenceStatus.online,
          lastSeen: goldenNow,
        ),
    }),
  );
  TestServiceLocator.registerMock<PresenceService>(presence);

  final cooking = _MockCookingSessionModule();
  when(() => cooking.watchGroupSessions(any())).thenAnswer(
    (_) => Stream.value([
      CookingSession(
        recipeId: 'r9',
        recipeTitle: 'ugnsbakad lax med citron',
        startedAt: goldenNow,
        userId: 'sam',
        userName: 'Sam',
      ),
    ]),
  );
  TestServiceLocator.registerMock<CookingSessionModule>(cooking);
}

class _MockFriendsReader extends Mock implements FriendsReader {}

class _MockPresenceService extends Mock implements PresenceService {}

class _MockCookingSessionModule extends Mock implements CookingSessionModule {}

class _MockFeatureFlags extends Mock implements FeatureFlagService {}

class _SignedInUser extends MockUserService {
  _SignedInUser({required this.profile}) {
    when(() => addListener(any())).thenReturn(null);
    when(() => removeListener(any())).thenReturn(null);
  }

  final bool profile;

  @override
  UserAllergenPreferences get allergenPreferences =>
      UserAllergenPreferences.defaults;

  // Hem's "Byt rätt" needs a loaded profile: hemHouseholdPrefs returns null
  // without one. `none` is declared, so no common-allergen floor is added.
  @override
  UserProfile? get currentUserProfile => profile
      ? UserProfile(
          uid: _me,
          displayName: 'Malin',
          email: 'test@example.com',
          joinedAt: goldenNow,
          lastActiveAt: goldenNow,
          allergenPreferences: UserAllergenPreferences.none,
          settingsMerged: true,
        )
      : null;

  @override
  String? get currentUserId => _me;
}

/// Grid or list is the stored display preference, which the view model reads.
class _ViewModePersistence extends PersistenceService {
  _ViewModePersistence({required this.grid});

  final bool grid;

  @override
  Future<bool> getIsGridView() async => grid;
}

class _MockWeeklyMenuPlanService extends Mock implements WeeklyMenuPlanService {
  @override
  Stream<void> get savedOrWritten => const Stream<void>.empty();

  // BUT-2215: the week menu listens from its constructor.
  @override
  Stream<String?> get weekWrites => const Stream.empty();

  @override
  Stream<LateWeekConflict> get lateConflicts => const Stream.empty();
}

/// [_tonight] as a party for eight with a starter and a dessert (BUT-2546).
WeeklyMenuPlan _partyTonight() {
  final plan = _tonight();
  return plan.copyWith(
    entries: [
      ...plan.entries,
      for (final (course, title) in [
        (PartyCourse.starter, 'Gazpacho'),
        (PartyCourse.dessert, 'Chokladmousse'),
      ])
        WeeklyMenuPlanEntry(
          id: course.name,
          day: DayOfWeek.thu,
          slot: MealSlot.ovrigt,
          recipeId: course.name,
          recipeTitle: title,
          course: course,
        ),
    ],
    parties: const {DayOfWeek.thu: <String>{}},
    eaterCounts: const {
      DayOfWeek.thu: {MealSlot.middag: 8},
    },
  );
}

class _MockPantryService extends Mock implements PantryService {}

WeeklyMenuPlan _tonight() =>
    WeeklyMenuPlan.empty(userId: _me, date: goldenNow).copyWith(
      entries: [
        WeeklyMenuPlanEntry.create(
          day: DayOfWeek.thu,
          slot: MealSlot.middag,
          recipeId: 'r1',
          recipeTitle: 'Krämig svamppasta med timjan',
        ),
      ],
    );

// The card draws a photo through the network image widget, which would never
// load a URL in a test: its cache manager is swapped for one that serves the
// fixture files.
const _photoHost = 'https://golden.test/';

String _photo(String name) => '$_photoHost$name';

class _FixturePhotos extends Fake implements BaseCacheManager {
  // In memory, because a read from disk is real IO that fake time never runs.
  final _fs = MemoryFileSystem();

  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
  }) {
    final name = url.substring(_photoHost.length);
    final file = _fs.file('/$name');
    if (!file.existsSync()) {
      file.writeAsBytesSync(
        File('test/views/golden_linux/fixtures/$name').readAsBytesSync(),
      );
    }
    return Stream.value(FileInfo(file, FileSource.Cache, DateTime(2100), url));
  }
}

/// Dates are relative to [goldenNow], never to the real clock. Every recipe
/// was cooked within the last 60 days, so neither discovery shelf (never
/// cooked for 60 days, favourites not cooked for 90) has anything to show,
/// unless [dormantRecipe] adds one never cooked or [forgottenFavorite] a
/// favourite last cooked 100 days ago.
List<Recipe> _library({
  bool dormantRecipe = false,
  bool forgottenFavorite = false,
  bool photos = false,
}) {
  Recipe recipe(
    String id,
    String title,
    int minutes,
    double rating,
    int? cookedDaysAgo, {
    bool favourite = false,
    List<String> ingredients = const ['1 gul lök'],
    String? photo,
  }) {
    final created = goldenNow.subtract(const Duration(days: 120));
    final r =
        (RecipeBuilder()
              ..id = id
              ..title = title
              ..timeMinutes = minutes
              ..rating = rating
              ..ingredients = ingredients
              ..createdAt = created
              ..updatedAt = created
              ..lastCookedAt = cookedDaysAgo == null
                  ? null
                  : goldenNow.subtract(Duration(days: cookedDaysAgo))
              ..tags = const []
              ..imageUrls = photo == null ? const [] : [photo])
            .build();
    r.core.isFavorite = favourite;
    return r;
  }

  return [
    recipe(
      'r1',
      'Krämig svamppasta med timjan',
      45,
      4.5,
      12,
      ingredients: const ['300 g svamp', '400 g pasta'],
      photo: photos ? _photo('recipe_photo_pasta.png') : null,
    ),
    recipe('r2', 'Linsgryta med kokos', 35, 4.0, 40, favourite: true),
    recipe(
      'r3',
      'Citronrisotto',
      30,
      4.5,
      21,
      photo: photos ? _photo('recipe_photo_risotto.png') : null,
    ),
    recipe('r4', 'Rårakor med lingon', 25, 3.5, 30),
    if (dormantRecipe) recipe('r5', 'Kålpudding', 90, 0, null),
    if (forgottenFavorite)
      recipe('r6', 'Fisksoppa med saffran', 50, 4.5, 100, favourite: true),
  ];
}

/// A queue time fixed so the ages read the same on every run.
final goldenNow = DateTime(2026, 9, 24, 17, 30);

List<QueuedChange> _changes() => [
  QueuedChange(
    kind: QueuedChangeKind.recipe,
    id: 'q1',
    operation: QueuedOperation.update,
    queuedAt: goldenNow.subtract(const Duration(minutes: 12)),
    subject: 'Linsgryta med kokos',
  ),
  QueuedChange(
    kind: QueuedChangeKind.recipe,
    id: 'q2',
    operation: QueuedOperation.update,
    queuedAt: goldenNow.subtract(const Duration(hours: 3)),
    subject: 'Citronrisotto',
    needsUser: true,
    reason: QueuedChangeReason.permissionDenied,
  ),
];

class _MockCookEvents extends Mock implements CookEventRepository {}

/// Lagade recept with a cook that carries a note.
final StateHost cookHistoryHost = StateHost(
  build: (ctx) async {
    final events = _MockCookEvents();
    when(
      () => events.fetchRecent(
        limit: any(named: 'limit'),
        before: any(named: 'before'),
      ),
    ).thenAnswer(
      (_) async => [
        CookEvent(
          id: 'e1',
          userId: 'u',
          recipeId: 'gone',
          cookedAt: DateTime(2026, 9, 21),
          note: 'Lite mer citron nästa gång',
        ),
      ],
    );
    TestServiceLocator.registerMock<CookEventRepository>(events);
    TestServiceLocator.registerMock<UnifiedRecipeService>(
      MockUnifiedRecipeService(),
    );
    return const CookHistoryView();
  },
);

/// "Vad tyckte ni?" with one diner at four stars, one at five and one unrated.
final StateHost ratedFamilyHost = StateHost(
  build: reviewMiscHosts['FamilyRatingEntryView']!.build,
  reach: (tester, ctx) async {
    await _letLoad(tester);
    for (final (name, stars) in [('Malin', 4), ('Emma', 5)]) {
      await tester.tap(
        find.bySemanticsLabel(sv.a11yRateStarsForMember(name, stars)),
      );
      await tester.pump(const Duration(seconds: 1));
    }
    // The last tapped star would otherwise be drawn with its focus fill.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump(const Duration(seconds: 1));
  },
);

/// Redigera profil scrolled to the helper text under "Om mig".
final StateHost profileBioHost = StateHost(
  build: reviewSocial2Hosts['UserProfileEditView']!.build,
  reach: (tester, ctx) async {
    await _letLoad(tester);
    await Scrollable.ensureVisible(
      tester.element(find.text(sv.profileBioVisibility)),
      alignment: 0.5,
    );
    await tester.pump(const Duration(seconds: 1));
  },
);

Future<void> _letLoad(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump(const Duration(milliseconds: 200));
  }
}
