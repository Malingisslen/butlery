// BUT-2660: the share sheet for one recipe, and "Delat med" on it.

import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/permissions/resource_permission.dart';
import 'package:butlery/models/recipe/sent_recipe_invitations.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/interfaces/invited_recipe_repository.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/recipe_detail_viewmodel.dart';
import 'package:butlery/views/recipe_detail/handlers/recipe_social_handler.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_sharing_status.dart';
import 'package:butlery/widgets/common/chips/butlery_removable_chip.dart';
import 'package:butlery/widgets/common/universal_share_dialog.dart';
import 'package:butlery/widgets/recipe/recipe_invite_share_sheet.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/helpers/widget_test_app.dart';
import '../../infrastructure/mocks/widget_mocks.dart';
import '../../test_support/base_unit_test.dart';
import '../../test_support/recipe_share_harness.dart';

class _Profiles extends Mock implements ProfileDirectory {}

void main() {
  final l10n = AppLocalizationsSv();
  late ShareHarness h;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    registerFallbackValue(ShareHarness.ownRecipe());
  });

  setUp(() async {
    h = ShareHarness();
    await h.setUp();
    h.friends.setFriendsState(
      isInitialized: true,
      friends: [
        ShareHarness.person('david', 'David Åberg'),
        ShareHarness.person('anna', 'Anna Lindqvist'),
      ],
      categoriesList: [ShareHarness.group('g1', 'Matlaget')],
    );
  });

  tearDown(() async {
    await TestServiceLocator.reset();
  });

  void tall(WidgetTester tester) {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  /// The handler, as the recipe page's "Dela med vänner" calls it.
  Future<void> open(
    WidgetTester tester, {
    bool settle = true,
    Recipe? recipe,
  }) async {
    tall(tester);
    final page = MockRecipeDetailViewModel()
      ..setRecipeDetailState(recipe: recipe ?? ShareHarness.ownRecipe());
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: ChangeNotifierProvider<RecipeDetailViewModel>.value(
          value: page,
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  RecipeSocialHandler.showSocialShareDialog(context),
              child: const Text('dela'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('dela'));
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }
  }

  Finder sendButton() => find.byKey(const ValueKey('recipe-share-send'));

  Future<void> tapOn(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  group('share sheet', () {
    testWidgets('gate off: the sheet of today opens', (tester) async {
      h.on = false;
      await open(tester);

      expect(find.byType(RecipeInviteShareSheet), findsNothing);
      expect(find.byType(UniversalShareDialog), findsOneWidget);
    });

    testWidgets("gate on, someone else's recipe: no invite sheet", (
      tester,
    ) async {
      await open(
        tester,
        recipe: ShareHarness.ownRecipe(createdBy: 'somebody'),
      );

      expect(find.byType(RecipeInviteShareSheet), findsNothing);
      expect(find.byType(UniversalShareDialog), findsOneWidget);
    });

    testWidgets('the sheet stays while a send runs, and shows the failure', (
      tester,
    ) async {
      h.recipes
        ..hold = Completer<void>()
        ..refusal = FirebaseException(plugin: 'x', code: 'internal');
      await open(tester);
      await tapOn(tester, find.text('Anna Lindqvist'));
      await tester.tap(sendButton());
      await tester.pump();

      await tester.tapAt(const Offset(5, 5));
      await tester.binding.handlePopRoute();
      await tester.tap(find.text(l10n.commonCancel), warnIfMissed: false);
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(RecipeInviteShareSheet), findsOneWidget);
      expect(
        tester.widget<BottomSheet>(find.byType(BottomSheet)).enableDrag,
        isFalse,
      );

      h.recipes.hold!.complete();
      await tester.pumpAndSettle();
      expect(find.text(l10n.recipeInviteSendFailed), findsOneWidget);
    });

    testWidgets('a copy to a group reaches the sharing of today', (
      tester,
    ) async {
      when(
        () => h.copies.shareRecipe(
          recipe: any(named: 'recipe'),
          friendUserIds: any(named: 'friendUserIds'),
          groupIds: any(named: 'groupIds'),
          message: any(named: 'message'),
        ),
      ).thenAnswer((_) async => true);
      await open(tester);
      await tapOn(tester, find.text(l10n.recipeShareModeCopy));
      await tapOn(tester, find.text(l10n.shareTabGroups));
      await tapOn(tester, find.textContaining('Matlaget'));
      await tapOn(tester, sendButton());

      verify(
        () => h.copies.shareRecipe(
          recipe: any(named: 'recipe'),
          friendUserIds: <String>[],
          groupIds: ['g1'],
        ),
      ).called(1);
    });

    testWidgets('two choices, invite first, friends alphabetical', (
      tester,
    ) async {
      await open(tester);

      expect(find.byType(RecipeInviteShareSheet), findsOneWidget);
      expect(find.text(l10n.recipeShareModeCopy), findsOneWidget);
      expect(find.text(l10n.recipeShareModeInvite), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Anna Lindqvist')).dy,
        lessThan(tester.getTopLeft(find.text('David Åberg')).dy),
      );
      expect(find.text(l10n.recipeInviteAction), findsOneWidget);
    });

    testWidgets('loading says so, and lists nobody', (tester) async {
      h.friends.setFriendsState(isInitialized: false);
      final load = Completer<void>();
      when(h.friends.initialize).thenAnswer((_) => load.future);

      await open(tester, settle: false);

      expect(find.text(l10n.commonLoading), findsOneWidget);
      expect(find.text(l10n.shareNoFriendsAvailable), findsNothing);
      load.complete();
      await tester.pumpAndSettle();
    });

    testWidgets('no friends, and no match', (tester) async {
      h.friends.setFriendsState(
        isInitialized: true,
        friends: [],
        categoriesList: [],
      );
      await open(tester);
      expect(find.text(l10n.shareNoFriendsAvailable), findsOneWidget);

      await tester.enterText(find.byType(TextField).last, 'zzz');
      await tester.pumpAndSettle();
      expect(find.text(l10n.shareNoFriendsMatchedSearch), findsOneWidget);
    });

    testWidgets('a failed read is not "no friends", and can be retried', (
      tester,
    ) async {
      h.friends.setFriendsState(
        isInitialized: true,
        friends: [],
        categoriesList: [],
        error: 'x',
      );
      when(h.friends.refresh).thenAnswer((_) async {});
      await open(tester);

      expect(find.text(l10n.friendsLoadFailed), findsOneWidget);
      expect(find.text(l10n.shareNoFriendsAvailable), findsNothing);

      clearInteractions(h.friends);
      await tapOn(tester, find.text(l10n.commonRetry));
      verify(h.friends.refresh).called(1);
    });

    testWidgets('offline with an empty list is not "no friends"', (
      tester,
    ) async {
      h.offline.setOnline(false);
      h.friends.setFriendsState(
        isInitialized: true,
        friends: [],
        categoriesList: [],
      );
      await open(tester);

      expect(find.text(l10n.friendsLoadFailed), findsOneWidget);
    });

    testWidgets('offline, nothing is sent', (tester) async {
      await open(tester);
      h.offline.setOnline(false);
      await tapOn(tester, find.text('Anna Lindqvist'));
      await tapOn(tester, sendButton());

      expect(h.recipes.sends, isEmpty);
      expect(find.text(l10n.recipeInviteOffline), findsOneWidget);
    });

    testWidgets('a refused send stays open and says so', (tester) async {
      h.recipes.refusal = FirebaseException(plugin: 'x', code: 'internal');
      await open(tester);
      await tapOn(tester, find.text('Anna Lindqvist'));
      await tapOn(tester, sendButton());

      expect(find.byType(RecipeInviteShareSheet), findsOneWidget);
      expect(find.text(l10n.recipeInviteSendFailed), findsOneWidget);
    });

    testWidgets('picks become chips whose cross removes them', (tester) async {
      await open(tester);
      await tapOn(tester, find.text('David Åberg'));
      await tapOn(tester, find.text('Anna Lindqvist'));

      expect(find.byType(ButleryRemovableChip), findsNWidgets(2));
      expect(find.text(l10n.recipeInviteCountAction(2)), findsOneWidget);

      await tapOn(
        tester,
        find.byTooltip(l10n.commonRemoveLabel('David Åberg')),
      );
      expect(find.byType(ButleryRemovableChip), findsOneWidget);
    });

    testWidgets('invite sends the picks and the message', (tester) async {
      h.recipes.answer = const SendRecipeInvitationsResult(
        sent: {'anna': 'i1'},
      );
      await open(tester);
      await tester.enterText(find.byType(TextField).first, ' Prova den ');
      await tapOn(tester, find.text('Anna Lindqvist'));
      await tapOn(tester, sendButton());

      expect(h.recipes.sends.single.userIds, ['anna']);
      expect(h.recipes.sends.single.message, 'Prova den');
      expect(find.byType(RecipeInviteShareSheet), findsNothing);
      expect(
        find.text(l10n.recipeInviteSentOne('Anna Lindqvist')),
        findsOneWidget,
      );
    });

    testWidgets('one neutral sentence for named people who were skipped', (
      tester,
    ) async {
      h.recipes.answer = const SendRecipeInvitationsResult(
        skipped: [
          RecipeInviteSkip('david', RecipeInviteSkipReason.full),
          RecipeInviteSkip('anna', RecipeInviteSkipReason.unavailable),
          // Somebody the sender did not pick by name is never mentioned.
          RecipeInviteSkip('m1', RecipeInviteSkipReason.unavailable),
        ],
      );
      await open(tester);
      await tapOn(tester, find.text('Anna Lindqvist'));
      await tapOn(tester, find.text('David Åberg'));
      await tapOn(tester, sendButton());

      expect(
        find.text(l10n.recipeInviteSkipped('Anna Lindqvist, David Åberg')),
        findsOneWidget,
      );
    });

    testWidgets('a group says only numbers', (tester) async {
      h.recipes.answer = const SendRecipeInvitationsResult(
        groups: {'g1': RecipeInviteGroupCount(sent: 4, full: 1)},
      );
      await open(tester);
      await tapOn(tester, find.text(l10n.shareTabGroups));
      expect(find.text(l10n.recipeShareGroupNoteInvite), findsOneWidget);
      await tapOn(tester, find.textContaining('Matlaget'));
      expect(find.text(l10n.recipeInviteGroupAction), findsOneWidget);
      await tapOn(tester, sendButton());

      expect(h.recipes.sends.single.groups.single.groupId, 'g1');
      expect(h.recipes.sends.single.groups.single.ownerId, ownerUid);
      expect(
        find.text(
          '${l10n.recipeInviteGroupCount(4)}. ${l10n.recipeInviteFull(1)}',
        ),
        findsOneWidget,
      );
    });

    testWidgets('a group that reached nobody new is not counted as zero', (
      tester,
    ) async {
      h.recipes.answer = const SendRecipeInvitationsResult(
        groups: {'g1': RecipeInviteGroupCount(sent: 0, full: 0)},
      );
      await open(tester);
      await tapOn(tester, find.text(l10n.shareTabGroups));
      await tapOn(tester, find.textContaining('Matlaget'));
      await tapOn(tester, sendButton());

      expect(find.text(l10n.recipeInviteNoneNew), findsOneWidget);
      expect(find.textContaining(l10n.recipeInviteGroupCount(0)), findsNothing);
    });

    testWidgets('the message is limited as the server counts it', (
      tester,
    ) async {
      await open(tester);
      // Each emoji is two UTF-16 units.
      await tester.enterText(find.byType(TextField).first, '🍝' * 300);
      await tapOn(tester, find.text('Anna Lindqvist'));
      await tapOn(tester, sendButton());

      expect(h.recipes.sends.single.message, '🍝' * 250);
    });

    testWidgets('at most ten groups', (tester) async {
      h.friends.setFriendsState(
        isInitialized: true,
        categoriesList: [
          for (var i = 10; i < 21; i++) ShareHarness.group('g$i', 'Grupp $i'),
        ],
      );
      await open(tester);
      await tapOn(tester, find.text(l10n.shareTabGroups));
      for (var i = 10; i < 21; i++) {
        await tapOn(tester, find.byKey(ValueKey('share-group-$ownerUid-g$i')));
      }

      expect(find.byType(ButleryRemovableChip), findsNWidgets(10));
      expect(find.text(l10n.recipeInviteGroupLimit(10)), findsOneWidget);
      await tapOn(tester, sendButton());
      final ids = [for (final g in h.recipes.sends.single.groups) g.groupId];
      expect(ids, hasLength(10));
    });

    testWidgets('the same group id under two owners is sent once, to the one '
        'ticked last', (tester) async {
      h.friends.setFriendsState(
        isInitialized: true,
        categoriesList: [
          ShareHarness.group('g1', 'Matlaget'),
          ShareHarness.group('g1', 'Bokcirkeln', ownerId: 'anna'),
        ],
      );
      await open(tester);
      await tapOn(tester, find.text(l10n.shareTabGroups));
      await tapOn(tester, find.byKey(ValueKey('share-group-$ownerUid-g1')));
      await tapOn(tester, find.byKey(const ValueKey('share-group-anna-g1')));

      expect(find.byType(ButleryRemovableChip), findsOneWidget);
      await tapOn(tester, sendButton());
      final group = h.recipes.sends.single.groups.single;
      expect((group.ownerId, group.groupId), ('anna', 'g1'));
    });

    testWidgets('a copy goes the way it goes today', (tester) async {
      when(
        () => h.copies.shareRecipe(
          recipe: any(named: 'recipe'),
          friendUserIds: any(named: 'friendUserIds'),
          groupIds: any(named: 'groupIds'),
          message: any(named: 'message'),
        ),
      ).thenAnswer((_) async => true);
      await open(tester);
      await tapOn(tester, find.text(l10n.recipeShareModeCopy));
      await tapOn(tester, find.text('Anna Lindqvist'));
      expect(find.text(l10n.recipeShareCopyAction), findsOneWidget);
      await tapOn(tester, sendButton());

      verify(
        () => h.copies.shareRecipe(
          recipe: any(named: 'recipe'),
          friendUserIds: ['anna'],
          groupIds: <String>[],
        ),
      ).called(1);
      expect(h.recipes.sends, isEmpty);
    });

    testWidgets('the receipt counts whom a copy reached', (tester) async {
      when(
        () => h.copies.shareRecipe(
          recipe: any(named: 'recipe'),
          friendUserIds: any(named: 'friendUserIds'),
          groupIds: any(named: 'groupIds'),
          message: any(named: 'message'),
        ),
      ).thenAnswer((_) async => true);
      when(() => h.copies.copiesReached).thenReturn(4);
      await open(tester);
      await tapOn(tester, find.text(l10n.recipeShareModeCopy));
      await tapOn(tester, find.text('Anna Lindqvist'));
      await tapOn(tester, sendButton());

      expect(find.text('Delat med 4 personer.'), findsOneWidget);
    });

    testWidgets('offline, no copy is sent and the sheet says so', (
      tester,
    ) async {
      await open(tester);
      h.offline.setOnline(false);
      await tapOn(tester, find.text(l10n.recipeShareModeCopy));
      await tapOn(tester, find.text('Anna Lindqvist'));
      await tapOn(tester, sendButton());

      expect(find.text(l10n.recipeInviteOffline), findsOneWidget);
      verifyNever(
        () => h.copies.shareRecipe(
          recipe: any(named: 'recipe'),
          friendUserIds: any(named: 'friendUserIds'),
          groupIds: any(named: 'groupIds'),
          message: any(named: 'message'),
        ),
      );
    });

    testWidgets('live sharing of a recipe is offered only while the gate is '
        'off', (tester) async {
      Future<void> show() async {
        tall(tester);
        await tester.pumpWidget(
          createLocalizedTestApp(
            child: SingleChildScrollView(
              key: UniqueKey(),
              child: UniversalShareDialog.recipe(
                recipe: ShareHarness.ownRecipe(),
                viewModel: h.copies,
                availableFriends: [ShareHarness.person('anna', 'Anna')],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await show();
      expect(find.text(l10n.shareMethod), findsNothing);
      expect(find.text(l10n.recipeShareModeCopyHint), findsOneWidget);

      h.on = false;
      await show();
      expect(find.text(l10n.shareMethod), findsOneWidget);
      expect(find.text(l10n.recipeShareModeCopyHint), findsNothing);
    });

    testWidgets('a menu can still be shared live', (tester) async {
      tall(tester);
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: SingleChildScrollView(
            child: UniversalShareDialog.menu(
              menu: {
                'Måndag': [ShareHarness.ownRecipe()],
              },
              viewModel: h.copies,
              availableFriends: [ShareHarness.person('anna', 'Anna')],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(l10n.shareMethod), findsOneWidget);
    });

    testWidgets('a copy that fails stays open and says why', (tester) async {
      when(
        () => h.copies.shareRecipe(
          recipe: any(named: 'recipe'),
          friendUserIds: any(named: 'friendUserIds'),
          groupIds: any(named: 'groupIds'),
          message: any(named: 'message'),
        ),
      ).thenAnswer((_) async => false);
      when(() => h.copies.errorMessage).thenReturn('Delningen gick inte.');
      await open(tester);
      await tapOn(tester, find.text(l10n.recipeShareModeCopy));
      await tapOn(tester, find.text('Anna Lindqvist'));
      await tapOn(tester, sendButton());

      expect(find.byType(RecipeInviteShareSheet), findsOneWidget);
      expect(find.text('Delningen gick inte.'), findsOneWidget);
    });
  });

  group('Delat med', () {
    late _Profiles profiles;

    setUp(() {
      when(
        () => h.friends.friendByUid('anna'),
      ).thenReturn(ShareHarness.person('anna', 'Anna Lindqvist'));
      profiles = _Profiles();
      when(() => profiles.getUserProfile(any())).thenAnswer((_) async => null);
      TestServiceLocator.registerMock<ProfileDirectory>(profiles);
    });

    Future<void> pumpStatus(WidgetTester tester, {Recipe? recipe}) async {
      tall(tester);
      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScrollView: true,
          child: RecipeDetailSharingStatus(
            recipe: recipe ?? ShareHarness.ownRecipe(),
            onSharingChanged: () {},
          ),
        ),
      );
    }

    final sent = SentRecipeInvitations(
      accepted: [
        AcceptedRecipeInvitee(userId: 'anna', since: DateTime.now()),
      ],
      waiting: [
        WaitingRecipeInvitee(
          userId: 'stranger-uid',
          sentAt: DateTime.now(),
          expiresAt: DateTime(2099),
        ),
      ],
      groups: [
        WaitingRecipeGroup(
          groupId: 'g1',
          invitedCount: 4,
          sentAt: DateTime.now(),
          expiresAt: DateTime(2099),
        ),
      ],
    );

    testWidgets('someone who is no friend is named from the profile', (
      tester,
    ) async {
      when(() => profiles.getUserProfile('stranger-uid')).thenAnswer(
        (_) async => ShareHarness.person('stranger-uid', 'Erik Holm'),
      );
      await pumpStatus(tester);
      h.recipes.deliver(
        SentRecipeInvitations(
          waiting: [
            WaitingRecipeInvitee(
              userId: 'stranger-uid',
              sentAt: DateTime.now(),
              expiresAt: DateTime(2099),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Erik Holm'), findsOneWidget);
    });

    testWidgets('gate off: nothing, and nothing is asked for', (tester) async {
      h.on = false;
      await pumpStatus(tester);

      expect(find.text(l10n.recipeSharedWithTitle), findsNothing);
      expect(h.recipes.watched, 0);
    });

    testWidgets('nothing while loading, nor when nobody is invited', (
      tester,
    ) async {
      await pumpStatus(tester);
      expect(find.text(l10n.recipeSharedWithTitle), findsNothing);
      expect(find.text(l10n.commonLoading), findsNothing);

      h.recipes.deliver(const SentRecipeInvitations());
      await tester.pump();
      expect(find.text(l10n.recipeSharedWithTitle), findsNothing);
    });

    testWidgets('the older stop button does not read as taking back invites', (
      tester,
    ) async {
      tall(tester);
      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScrollView: true,
          child: RecipeDetailSharingStatus(
            recipe: ShareHarness.ownRecipe().copyWith(
              type: RecipeType.collaborative,
              socialData: const RecipeSocialData(
                ownerId: ownerUid,
                memberPermissions: {'anna': ResourcePermission.read},
              ),
            ),
            onSharingChanged: () {},
          ),
        ),
      );
      expect(find.text(l10n.recipeSharingStopAll), findsNothing);

      await tester.tap(find.text(l10n.recipeSharingStopOlder));
      await tester.pumpAndSettle();
      expect(find.text(l10n.recipeSharingStopOlderConfirm), findsOneWidget);
    });

    testWidgets('a failed read says so and can be retried', (tester) async {
      await pumpStatus(tester);
      h.recipes.fail();
      await tester.pump();

      expect(find.text(l10n.recipeInviteUnreadable), findsOneWidget);
      await tester.tap(find.text(l10n.commonRetry));
      await tester.pump();
      expect(h.recipes.watched, 2);
    });

    testWidgets('offline, an empty answer is "could not read"', (tester) async {
      h.offline.setOnline(false);
      await pumpStatus(tester);
      h.recipes.deliver(const SentRecipeInvitations());
      await tester.pump();

      expect(find.text(l10n.recipeInviteUnreadableShort), findsOneWidget);
    });

    testWidgets('the rows, with a name or a stand-in but never a uid', (
      tester,
    ) async {
      await pumpStatus(tester);
      h.recipes.deliver(sent);
      await tester.pumpAndSettle();

      expect(find.text('Anna Lindqvist'), findsOneWidget);
      expect(find.text(l10n.recipeInviteSinceToday), findsOneWidget);
      expect(find.text(l10n.recipeInviteWaiting), findsOneWidget);
      expect(find.text('Matlaget'), findsOneWidget);
      expect(find.text(l10n.recipeInviteGroupCount(4)), findsOneWidget);
      expect(find.textContaining('stranger-uid'), findsNothing);
      expect(find.text(l10n.recipeInviteTakeBack), findsNWidgets(3));
    });

    testWidgets('Ta tillbaka asks first, then withdraws', (tester) async {
      await pumpStatus(tester);
      h.recipes.deliver(sent);
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey('take-back-accepted-anna')),
      );
      await tester.pumpAndSettle();
      expect(find.text(l10n.recipeInviteTakeBackTitle), findsOneWidget);
      expect(
        find.text(l10n.recipeInviteTakeBackBody('Anna Lindqvist')),
        findsOneWidget,
      );
      await tester.tap(find.text(l10n.commonCancel));
      await tester.pumpAndSettle();
      expect(h.recipes.withdrawn, isEmpty);

      await tester.tap(find.byKey(const ValueKey('take-back-group-g1')));
      await tester.pumpAndSettle();
      expect(find.text(l10n.recipeInviteTakeBackGroupBody), findsOneWidget);
      await tester.tap(find.text(l10n.recipeInviteTakeBack).last);
      await tester.pumpAndSettle();
      expect(h.recipes.withdrawn, ['group g1']);
    });

    testWidgets('a row being taken back cannot be asked again', (tester) async {
      await pumpStatus(tester);
      h.recipes.deliver(sent);
      await tester.pumpAndSettle();
      h.recipes.hold = Completer<void>();

      final row = find.byKey(const ValueKey('take-back-accepted-anna'));
      await tester.tap(row);
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.recipeInviteTakeBack).last);
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(row, warnIfMissed: false);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text(l10n.recipeInviteTakeBackTitle), findsNothing);

      h.recipes.hold!.complete();
      await tester.pumpAndSettle();
      expect(h.recipes.withdrawn, ['user anna']);
    });

    testWidgets('a take back that fails says so', (tester) async {
      await pumpStatus(tester);
      h.recipes.deliver(sent);
      await tester.pumpAndSettle();
      h.recipes.refusal = Exception('offline');

      await tester.tap(
        find.byKey(const ValueKey('take-back-waiting-stranger-uid')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.recipeInviteTakeBack).last);
      await tester.pumpAndSettle();

      expect(find.text(l10n.recipeInviteTakeBackFailed), findsOneWidget);
    });

    testWidgets('an older share with nobody known shows no id', (tester) async {
      final own = ShareHarness.ownRecipe();
      await pumpStatus(
        tester,
        recipe: Recipe(
          type: RecipeType.collaborative,
          core: own.core,
          socialData: const RecipeSocialData(
            ownerId: ownerUid,
            memberPermissions: {'member-uid': ResourcePermission.editor},
            categoryIds: ['gone-group-id'],
          ),
        ),
      );
      h.recipes.deliver(const SentRecipeInvitations());
      await tester.pumpAndSettle();

      expect(find.text(l10n.recipeInviteUnknownPerson), findsOneWidget);
      expect(find.text(l10n.recipeInviteUnknownGroup), findsOneWidget);
      expect(find.textContaining('member-uid'), findsNothing);
      expect(find.textContaining('gone-group-id'), findsNothing);
    });

    testWidgets('a hidden profile is never named', (tester) async {
      when(() => profiles.getUserProfile('stranger-uid')).thenAnswer(
        (_) async => ShareHarness.person(
          'stranger-uid',
          'Erik Holm',
        ).copyWith(isHidden: true),
      );
      await pumpStatus(tester);
      h.recipes.deliver(sent);
      await tester.pumpAndSettle();

      expect(find.text('Erik Holm'), findsNothing);
      expect(find.text(l10n.recipeInviteUnknownPerson), findsOneWidget);
    });

    testWidgets('leaving the page stops the listening', (tester) async {
      await pumpStatus(tester);
      expect(h.recipes.listening, 1);

      await tester.pumpWidget(const SizedBox.shrink());

      expect(h.recipes.listening, 0);
    });
  });
}
