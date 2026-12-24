// BUT-2660, step 9 of the approved sketch: the suggestion as a sheet, what is
// there now before what is suggested, and a way to report or block someone who
// was invited through a group and is not a friend. With invitations off the
// old page stands (recipe_suggestion_view_test.dart).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/permissions/resource_permission.dart';
import 'package:butlery/models/realtime/realtime_recipe.dart';
import 'package:butlery/models/recipe_suggestion.dart';
import 'package:butlery/models/social/content_type.dart';
import 'package:butlery/models/social/report_reason.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/feature_flags/recipe_invitations_gate.dart';
import 'package:butlery/services/moderation/report_service.dart';
import 'package:butlery/services/realtime/realtime_types.dart';
import 'package:butlery/services/recipe_suggestion_lines.dart';
import 'package:butlery/services/recipe_suggestion_service.dart';
import 'package:butlery/services/unified/friends/friends_service_roles.dart';
import 'package:butlery/services/unified/operations/friends_management_operations.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/friends_viewmodel.dart';
import 'package:butlery/views/realtime/recipe_suggestion_view.dart';
import 'package:butlery/widgets/common/diff_field_row.dart';
import 'package:butlery/widgets/recipe/recipe_suggestion_rows.dart';
import 'package:butlery/widgets/recipe/recipe_suggestion_sheet.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/factories/user_profile_factory.dart';
import '../../infrastructure/helpers/widget_test_app.dart';
import '../../infrastructure/mocks/widget_mocks.dart';
import '../../test_support/invited_recipes.dart';

class _MockService extends Mock implements RecipeSuggestionService {}

class _MockReports extends Mock implements ReportService {}

class _Friends extends Fake implements FriendsReader {
  _Friends(this.friendsList);

  @override
  final List<UserProfile> friendsList;
  @override
  Set<String> blockedUsers = {};

  @override
  UserProfile? friendByUid(String uid) =>
      friendsList.where((f) => f.uid == uid).firstOrNull;
}

class _Profiles extends Fake implements ProfileDirectory {
  final Map<String, UserProfile> byUid = {};

  @override
  Future<UserProfile?> getUserProfile(String userId) async => byUid[userId];
}

class _BlockingViewModel extends MockFriendsViewModel {
  final blocked = <String>[];

  @override
  Future<BlockOutcome> blockUser(String userId) async {
    blocked.add(userId);
    return BlockOutcome.blocked;
  }
}

final _madeAt = DateTime.utc(2026, 9, 26, 10);

final _suggestion = RecipeSuggestion(
  id: 's1',
  recipeId: 'r1',
  ownerId: 'anna',
  suggesterId: 'gunnar',
  suggestion: RealtimeRecipe(
    id: 'r1',
    ownerId: 'anna',
    ownerDisplayName: 'Anna',
    participants: const {'anna': ResourcePermission.owner},
    createdAt: _madeAt,
    lastEditedAt: _madeAt,
    lastEditedBy: 'gunnar',
    lastEditedByDisplayName: 'Gunnar',
    recipe: RecipeFactory.build(id: 'r1', title: 'Bubbelgryta'),
  ).toFirestore(),
  status: RecipeSuggestionStatus.pending,
  createdAt: DateTime.utc(2026, 9, 26, 10),
  expiresAt: DateTime.utc(2026, 10, 3, 10),
);

void main() {
  final l10n = AppLocalizationsSv();
  late _MockService service;
  late _MockReports reports;
  late _Friends friends;
  late _Profiles profiles;
  late _BlockingViewModel blocking;

  setUpAll(() {
    registerFallbackValue(_suggestion);
    registerFallbackValue(ContentType.recipe);
    registerFallbackValue(ReportReason.spam);
  });

  setUp(() async {
    await TestServiceLocator.initialize();
    production.ServiceLocator.initialize(DIContainer());
    TestServiceLocator.registerMock<RecipeInvitationsGate>(
      invitationsGate(() => true),
    );
    service = _MockService();
    when(() => service.diffAgainstLive(any())).thenAnswer(
      (_) async => const ConflictDiff([
        ConflictFieldDiff(
          fieldKey: 'tags',
          localText: 'Snabbt, Fredag',
          remoteText: 'Fredag',
        ),
        ConflictFieldDiff(
          fieldKey: 'ingredients',
          localText: '2 dl havremjölk\n1 lök\n1 tsk salt',
          remoteText: '2 dl mjölk\n1 lök',
        ),
        ConflictFieldDiff(
          fieldKey: 'sourceUrl',
          localText: 'https://recept.example',
          remoteText: '',
        ),
        ConflictFieldDiff(
          fieldKey: 'title',
          localText: 'Bubbelgryta',
          remoteText: 'Annas gryta',
        ),
      ]),
    );
    when(() => service.accept(any())).thenAnswer((_) async {});
    when(() => service.dismiss(any())).thenAnswer((_) async {});
    TestServiceLocator.registerMock<RecipeSuggestionService>(service);

    reports = _MockReports();
    when(() => reports.newReportId()).thenReturn('rep-1');
    when(
      () => reports.submitReport(
        reportId: any(named: 'reportId'),
        contentType: any(named: 'contentType'),
        contentId: any(named: 'contentId'),
        reason: any(named: 'reason'),
        contentOwnerId: any(named: 'contentOwnerId'),
        description: any(named: 'description'),
        dishId: any(named: 'dishId'),
      ),
    ).thenAnswer((_) async => true);
    TestServiceLocator.registerMock<ReportService>(reports);

    friends = _Friends([]);
    TestServiceLocator.registerMock<FriendsReader>(friends);
    profiles = _Profiles()
      ..byUid['gunnar'] = UserProfileFactory.build(
        uid: 'gunnar',
        displayName: 'Gunnar',
      );
    TestServiceLocator.registerMock<ProfileDirectory>(profiles);
    blocking = _BlockingViewModel();
    TestServiceLocator.registerFactory<FriendsViewModel>(() => blocking);
  });

  tearDown(TestServiceLocator.reset);

  Future<void> open(
    WidgetTester tester, {
    bool asOwner = true,
    RecipeSuggestion? suggestion,
  }) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => RecipeSuggestionView.show(
                context,
                suggestion ?? _suggestion,
                asOwner: asOwner,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('says who suggests what, and shows now before the suggestion', (
    tester,
  ) async {
    await open(tester);

    expect(find.byType(RecipeSuggestionSheet), findsOneWidget);
    expect(find.byType(RecipeSuggestionView), findsNothing);
    expect(
      find.textContaining(
        'Gunnar föreslår en ändring i Annas gryta.',
        findRichText: true,
      ),
      findsOneWidget,
    );
    expect(
      [
        for (final row in tester.widgetList<SuggestionFieldRow>(
          find.byType(SuggestionFieldRow),
        ))
          row.field.fieldKey,
      ],
      ['title', 'ingredients', 'sourceUrl', 'tags'],
    );
    expect(
      tester.getTopLeft(find.text('Annas gryta')).dy,
      lessThan(tester.getTopLeft(find.text('Bubbelgryta')).dy),
    );
    // Of a list, only the rows that differ.
    expect(find.text('2 dl mjölk'), findsOneWidget);
    expect(find.text('2 dl havremjölk\n1 tsk salt'), findsOneWidget);
    expect(find.textContaining('1 lök'), findsNothing);
    expect(find.text('Ingen källa'), findsOneWidget);
    expect(find.text('Använd förslaget'), findsOneWidget);
    expect(find.text('Avvisa förslaget'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  Future<(String, String)> compareField(
    WidgetTester tester,
    ConflictFieldDiff field,
  ) async {
    when(
      () => service.diffAgainstLive(any()),
    ).thenAnswer((_) async => ConflictDiff([field]));
    await open(tester);
    expect(find.text(l10n.conflictDiffEmptyValue), findsNothing);
    final row = tester.widget<DiffFieldRow>(find.byType(DiffFieldRow));
    String shown(DiffVersion v) {
      final text = v.text.orEmpty().isEmpty ? row.emptyText : v.text!;
      expect(find.text(text), findsOneWidget);
      return text;
    }

    return (shown(row.versions.first), shown(row.versions.last));
  }

  group('headings', () {
    final cases =
        <
          String,
          (List<SuggestionLine>, List<SuggestionLine>, (String, String))
        >{
          'a renamed one': (
            [(heading: 'Sås', text: '2 dl mjölk')],
            [(heading: 'Grund', text: '2 dl mjölk')],
            ('Sås:\n2 dl mjölk', 'Grund:\n2 dl mjölk'),
          ),
          'a row moved to another, beside a changed row': (
            [
              (heading: 'Sås', text: '2 dl mjölk'),
              (heading: 'Sås', text: '1 lök'),
              (heading: 'Grund', text: 'salt'),
            ],
            [
              (heading: 'Sås', text: '3 dl mjölk'),
              (heading: 'Grund', text: '1 lök'),
              (heading: 'Grund', text: 'salt'),
            ],
            (
              'Sås:\n2 dl mjölk\n1 lök',
              'Sås:\n3 dl mjölk\nGrund:\n1 lök',
            ),
          ),
          'one taken away': (
            [
              (heading: 'Sås', text: '2 dl mjölk'),
              (heading: 'Sås', text: '1 lök'),
            ],
            [
              (heading: '', text: '2 dl mjölk'),
              (heading: '', text: '1 lök'),
            ],
            (
              'Sås:\n2 dl mjölk\n1 lök',
              '2 dl mjölk\n1 lök\nTas bort rubriken Sås',
            ),
          ),
          'a changed order beside a removed row': (
            [
              (heading: 'Sås', text: '2 dl mjölk'),
              (heading: 'Sås', text: '1 lök'),
              (heading: 'Sås', text: 'salt'),
            ],
            [
              (heading: 'Sås', text: 'salt'),
              (heading: 'Sås', text: '2 dl mjölk'),
            ],
            (
              'Sås:\n2 dl mjölk\n1 lök\nsalt',
              'Sås:\nsalt\n2 dl mjölk\nTas bort: 1 lök',
            ),
          ),
        };
    for (final MapEntry(key: name, value: (now, suggested, expected))
        in cases.entries) {
      testWidgets(name, (tester) async {
        expect(
          await compareField(
            tester,
            SuggestionLinesDiff(
              fieldKey: 'ingredients',
              now: now,
              suggested: suggested,
            ),
          ),
          expected,
        );
      });
    }
  });

  group('says what is taken away', () {
    Future<(String, String)> compare(
      WidgetTester tester,
      String key,
      String now,
      String suggested,
    ) => compareField(
      tester,
      ConflictFieldDiff(fieldKey: key, localText: suggested, remoteText: now),
    );

    testWidgets('a removed row', (tester) async {
      expect(
        await compare(tester, 'ingredients', '2 dl mjölk\n1 lök', '2 dl mjölk'),
        ('1 lök', 'Tas bort: 1 lök'),
      );
    });

    testWidgets('a removed row beside a rewritten one', (tester) async {
      expect(
        await compare(
          tester,
          'ingredients',
          '1 lök\n2 dl mjölk\nsalt',
          '3 dl havremjölk\nsalt',
        ),
        ('1 lök\n2 dl mjölk', '3 dl havremjölk\nTas bort: 1 lök'),
      );
    });

    testWidgets('one new row stands in for one removed row only', (
      tester,
    ) async {
      expect(
        await compare(
          tester,
          'ingredients',
          '2 dl mjölk\n1 msk mjölk',
          '3 dl mjölk',
        ),
        ('2 dl mjölk\n1 msk mjölk', '3 dl mjölk\nTas bort: 1 msk mjölk'),
      );
    });

    testWidgets('every step', (tester) async {
      expect(await compare(tester, 'instructions', 'Koka.\nRör.', ''), (
        'Koka.\nRör.',
        'Tas bort: Koka.\nTas bort: Rör.',
      ));
    });

    testWidgets('a description', (tester) async {
      expect(await compare(tester, 'description', 'God', ''), (
        'God',
        'Tas bort',
      ));
    });

    testWidgets('the tags', (tester) async {
      expect(await compare(tester, 'tags', 'Fredag', ''), (
        'Fredag',
        'Tas bort',
      ));
    });

    testWidgets('a new row is not in the recipe now', (tester) async {
      expect(
        await compare(tester, 'ingredients', '1 lök', '1 lök\n1 tsk salt'),
        ('Finns inte i receptet', '1 tsk salt'),
      );
    });
  });

  for (final (status, text) in [
    (RecipeSuggestionStatus.accepted, 'Ägaren tog in ditt förslag'),
    (RecipeSuggestionStatus.dismissed, 'Ägaren avvisade ditt förslag.'),
  ]) {
    testWidgets('the suggester reads what became of a decided one, not that it '
        'still waits (${status.name})', (tester) async {
      when(
        () => service.diffAgainstLive(any()),
      ).thenAnswer((_) async => const ConflictDiff([]));
      await open(
        tester,
        asOwner: false,
        suggestion: RecipeSuggestion(
          id: 's1',
          recipeId: 'r1',
          ownerId: 'owner',
          suggesterId: 'gunnar',
          suggestion: _suggestion.suggestion,
          status: status,
          createdAt: DateTime.utc(2026, 9, 26, 10),
          expiresAt: DateTime.utc(2026, 10, 3, 10),
        ),
      );

      expect(find.textContaining(text), findsOneWidget);
      expect(find.textContaining('Receptet ändras bara om'), findsNothing);
      // An accepted one is the recipe, so there is no list of changes to
      // call empty.
      expect(
        find.text('Förslaget är likadant som receptet nu.'),
        status == RecipeSuggestionStatus.accepted
            ? findsNothing
            : findsOneWidget,
      );
      // The date is said once: by the dismissed intro, else by the note.
      expect(find.textContaining('3 oktober'), findsOneWidget);
    });
  }

  testWidgets('using it closes the sheet and says so', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(RecipeSuggestionSheet.acceptKey));
    await tester.pumpAndSettle();

    verify(() => service.accept(_suggestion)).called(1);
    expect(find.byType(RecipeSuggestionSheet), findsNothing);
    expect(find.text(l10n.recipeSuggestionAccepted), findsOneWidget);
  });

  testWidgets('declining it closes the sheet and says so', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(RecipeSuggestionSheet.dismissKey));
    await tester.pumpAndSettle();

    verify(() => service.dismiss(_suggestion)).called(1);
    verifyNever(() => service.accept(any()));
    expect(find.text(l10n.recipeSuggestionDismissed), findsOneWidget);
  });

  testWidgets('a photo that could not be copied is said in the sheet, and can '
      'be tried again', (tester) async {
    when(
      () => service.accept(any()),
    ).thenThrow(const RecipeSuggestionPhotoFailed());
    await open(tester);
    await tester.tap(find.byKey(RecipeSuggestionSheet.acceptKey));
    await tester.pumpAndSettle();

    expect(find.byType(RecipeSuggestionSheet), findsOneWidget);
    expect(
      find.textContaining(
        'Bilden kunde inte sparas hos dig, så förslaget är inte använt.',
      ),
      findsOneWidget,
    );
    when(() => service.accept(any())).thenAnswer((_) async {});
    await tester.tap(find.text(l10n.commonRetry));
    await tester.pumpAndSettle();
    expect(find.byType(RecipeSuggestionSheet), findsNothing);
  });

  testWidgets('a suggestion replaced while open is not decided again', (
    tester,
  ) async {
    when(
      () => service.accept(any()),
    ).thenThrow(const RecipeSuggestionChanged('s1'));
    await open(tester);
    await tester.tap(find.byKey(RecipeSuggestionSheet.acceptKey));
    await tester.pumpAndSettle();
    expect(
      find.textContaining(l10n.recipeSuggestionChangedSinceOpened),
      findsOneWidget,
    );
    expect(find.text(l10n.commonRetry), findsNothing);
  });

  testWidgets('a recipe that is gone is said, with no decision offered', (
    tester,
  ) async {
    when(
      () => service.diffAgainstLive(any()),
    ).thenAnswer((_) async => throw const RecipeSuggestionTargetMissing('r1'));
    await open(tester);

    expect(
      find.textContaining(l10n.recipeSuggestionRecipeGone),
      findsOneWidget,
    );
    expect(find.text(l10n.commonRetry), findsNothing);
    expect(find.byKey(RecipeSuggestionSheet.acceptKey), findsNothing);
  });

  testWidgets('a suggestion that could not be read can be read again', (
    tester,
  ) async {
    var reads = 0;
    when(() => service.diffAgainstLive(any())).thenAnswer((_) async {
      if (reads++ == 0) throw StateError('offline');
      return const ConflictDiff([]);
    });
    await open(tester);
    expect(find.byKey(RecipeSuggestionSheet.acceptKey), findsNothing);

    await tester.tap(find.text(l10n.commonRetry));
    await tester.pumpAndSettle();

    expect(find.text(l10n.recipeSuggestionNoChanges), findsOneWidget);
    expect(find.byKey(RecipeSuggestionSheet.acceptKey), findsOneWidget);
  });

  group('report and block', () {
    Future<void> openMenu(WidgetTester tester) async {
      await open(tester);
      await tester.tap(find.byKey(RecipeSuggestionSheet.moreKey));
      await tester.pumpAndSettle();
    }

    testWidgets('are not offered for a friend', (tester) async {
      friends.friendsList.add(
        UserProfileFactory.build(uid: 'gunnar', displayName: 'Gunnar'),
      );
      await open(tester);
      expect(find.byKey(RecipeSuggestionSheet.moreKey), findsNothing);
    });

    testWidgets('are not offered to the one who made it', (tester) async {
      await open(tester, asOwner: false);
      // A waiting one still says it waits on the owner.
      expect(
        find.textContaining(
          l10n.recipeSuggestionIntroMine('Annas gryta'),
          findRichText: true,
        ),
        findsOneWidget,
      );
      expect(find.byKey(RecipeSuggestionSheet.moreKey), findsNothing);
      expect(find.byKey(RecipeSuggestionSheet.acceptKey), findsNothing);
      expect(find.byKey(RecipeSuggestionSheet.dismissKey), findsNothing);
    });

    testWidgets('a report names the suggestion and its maker', (tester) async {
      await openMenu(tester);
      await tester.tap(find.text(l10n.recipeInvitationReport));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.reportReasonSpam));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('reportContent.submit')));
      await tester.pumpAndSettle();

      verify(
        () => reports.submitReport(
          reportId: 'rep-1',
          contentType: ContentType.recipeSuggestion,
          contentId: 's1',
          reason: ReportReason.spam,
          contentOwnerId: 'gunnar',
          description: any(named: 'description'),
          dishId: any(named: 'dishId'),
        ),
      ).called(1);
    });

    testWidgets('a block asks first, and then blocks the suggester', (
      tester,
    ) async {
      await openMenu(tester);
      await tester.tap(find.text('Blockera Gunnar'));
      await tester.pumpAndSettle();
      expect(blocking.blocked, isEmpty);
      expect(find.text(l10n.socialBlockUserConfirm), findsOneWidget);

      await tester.tap(find.text(l10n.socialBlock));
      await tester.pumpAndSettle();
      expect(blocking.blocked, ['gunnar']);
      expect(find.text(l10n.socialUserBlocked('Gunnar')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('work without a name when the profile is hidden', (
      tester,
    ) async {
      profiles.byUid['gunnar'] = UserProfileFactory.build(
        uid: 'gunnar',
        displayName: 'Gunnar',
      ).copyWith(isHidden: true);
      await openMenu(tester);
      expect(find.textContaining('Gunnar', findRichText: true), findsNothing);
      expect(
        find.text('Blockera ${l10n.displayUnknownUser}'),
        findsOneWidget,
      );
    });
  });

  testWidgets('the page shows as before while invitations are off', (
    tester,
  ) async {
    TestServiceLocator.registerMock<RecipeInvitationsGate>(
      invitationsGate(() => false),
    );
    await open(tester);
    expect(find.byType(RecipeSuggestionView), findsOneWidget);
    expect(find.byType(RecipeSuggestionSheet), findsNothing);
    expect(find.byKey(RecipeSuggestionSheet.moreKey), findsNothing);
  });
}
