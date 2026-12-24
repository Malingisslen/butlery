// BUT-2660: the card a recipe invitation waits on, and answering it.

import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/recipe/received_recipe_invitation.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/feature_flags/recipe_invitations_gate.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/repositories/interfaces/invited_recipe_repository.dart';
import 'package:butlery/viewmodels/recipe_invitations_viewmodel.dart';
import 'package:butlery/views/social/recipe_invitations_host.dart';
import 'package:butlery/widgets/recipe/recipe_invitation_card.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/helpers/widget_test_app.dart';
import '../../infrastructure/mocks/production_mocks.dart';
import '../../test_support/base_unit_test.dart';
import '../../test_support/invited_recipes.dart';

/// The library an accepted copy arrives in.
class _Recipes extends MockUnifiedRecipeService {
  final List<String> waitedFor = [];
  Future<Recipe?>? answer;

  @override
  Future<Recipe?> awaitInvitedRecipe(String id, {bool firstReadOnly = false}) {
    waitedFor.add(id);
    return answer ?? Future.value();
  }
}

void main() {
  final l10n = AppLocalizationsSv();
  late FakeInvitedRecipes repository;
  late _Recipes recipes;
  late bool on;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
  });

  setUp(() async {
    await TestServiceLocator.initialize();
    production.ServiceLocator.initialize(DIContainer());
    repository = FakeInvitedRecipes();
    recipes = _Recipes();
    on = true;
    TestServiceLocator.registerMock<RecipeInvitationsGate>(
      invitationsGate(() => on),
    );
    TestServiceLocator.registerMock<InvitedRecipeRepository>(repository);
    TestServiceLocator.registerMock<UnifiedRecipeService>(recipes);
  });

  tearDown(() async {
    await TestServiceLocator.reset();
  });

  ReceivedRecipeInvitation invitation({
    String id = 'i1',
    String? message,
    DateTime? expiresAt,
  }) => ReceivedRecipeInvitation(
    id: id,
    ownerId: 'anna',
    ownerDisplayName: 'Anna',
    recipeId: 'r1',
    recipeTitle: 'Annas lasagne',
    sentAt: DateTime(2026, 12, 1),
    expiresAt: expiresAt ?? DateTime(2099),
    timeMinutes: 45,
    portions: 4,
    message: message,
  );

  Future<void> pumpHost(WidgetTester tester) => tester.pumpWidget(
    createLocalizedTestApp(
      wrapInScrollView: true,
      child: RecipeInvitationsHost(
        builder: (context, cards) => Column(children: cards),
      ),
    ),
  );

  testWidgets('gate off: no card, and nothing is asked for', (tester) async {
    on = false;
    await pumpHost(tester);

    expect(find.byType(RecipeInvitationCard), findsNothing);
    expect(repository.askedReceived, 0);
  });

  testWidgets('the card names the recipe, the owner and the facts', (
    tester,
  ) async {
    await pumpHost(tester);
    repository.deliverReceived([invitation(message: 'Prova den')]);
    await tester.pump();

    expect(find.text('Annas lasagne'), findsOneWidget);
    expect(find.text(l10n.recipeInvitationBody('Anna')), findsOneWidget);
    expect(find.text('”Prova den”'), findsOneWidget);
    expect(find.textContaining('45 min'), findsOneWidget);
    expect(find.text(l10n.recipeInvitationAccept), findsOneWidget);
    expect(find.text(l10n.commonDecline), findsOneWidget);
  });

  testWidgets('Avböj declines and the card goes', (tester) async {
    await pumpHost(tester);
    repository.deliverReceived([invitation()]);
    await tester.pump();

    await tester.tap(find.text(l10n.commonDecline));
    await tester.pumpAndSettle();

    expect(repository.writes, ['decline i1']);
    expect(find.byType(RecipeInvitationCard), findsNothing);
    expect(find.text(l10n.recipeInvitationDeclined), findsOneWidget);
  });

  testWidgets('a yes says the recipe is here', (tester) async {
    await pumpHost(tester);
    repository.deliverReceived([invitation()]);
    await tester.pump();

    await tester.tap(find.text(l10n.recipeInvitationAccept));
    await tester.pumpAndSettle();

    expect(repository.writes, ['accept i1']);
    expect(find.text(l10n.recipeInvitationAccepted), findsOneWidget);
    expect(find.byType(RecipeInvitationCard), findsNothing);
  });

  testWidgets('a no that does not get through keeps the card and says why', (
    tester,
  ) async {
    await pumpHost(tester);
    repository.deliverReceived([invitation()]);
    await tester.pump();
    repository.refusal = FirebaseException(
      plugin: 'firestore',
      code: 'unavailable',
    );

    await tester.tap(find.text(l10n.commonDecline));
    await tester.pumpAndSettle();

    expect(find.textContaining(l10n.errorNetwork), findsOneWidget);
    expect(find.text(l10n.recipeInvitationDeclined), findsNothing);
    expect(find.byType(RecipeInvitationCard), findsOneWidget);
  });

  test('an expired invitation is not offered', () {
    final vm = RecipeInvitationsViewModel(
      repository: repository,
      recipes: recipes,
    );
    addTearDown(vm.dispose);

    repository.deliverReceived([
      invitation(id: 'old', expiresAt: DateTime(2020)),
      invitation(id: 'new'),
    ]);

    expect(vm.invitations.map((i) => i.id), ['new']);
  });

  test('after a block, a stale snapshot brings none of them back', () {
    final vm = RecipeInvitationsViewModel(
      repository: repository,
      recipes: recipes,
    );
    addTearDown(vm.dispose);
    final both = [invitation(), invitation(id: 'i2')];
    repository.deliverReceived(both);

    vm.dismissFrom('anna');
    repository.deliverReceived(both);

    expect(vm.invitations, isEmpty);
  });

  test('a gone invitation goes, an unknown failure can be retried', () async {
    final vm = RecipeInvitationsViewModel(
      repository: repository,
      recipes: recipes,
    );
    addTearDown(vm.dispose);
    repository.deliverReceived([invitation()]);

    repository.refusal = StateError('unexpected');
    expect(await vm.decline(invitation()), RecipeInvitationOutcome.failed);
    expect(vm.invitations, hasLength(1));

    repository.refusal = ResourceNotFoundException('gone');
    expect(
      await vm.decline(invitation()),
      RecipeInvitationOutcome.notAvailable,
    );
    expect(vm.invitations, isEmpty);
  });

  testWidgets('the menu has Anmäl and Blockera', (tester) async {
    await pumpHost(tester);
    repository.deliverReceived([invitation()]);
    await tester.pump();

    await tester.tap(
      find.byKey(const ValueKey('recipe-invitation-more-i1')),
    );
    await tester.pumpAndSettle();

    expect(find.text(l10n.recipeInvitationReport), findsOneWidget);
    expect(
      find.text(l10n.listInvitationBlockSender('Anna')),
      findsOneWidget,
    );
  });

  test('a yes keeps the card busy until the recipe is here', () async {
    final vm = RecipeInvitationsViewModel(
      repository: repository,
      recipes: recipes,
    );
    addTearDown(vm.dispose);
    repository.deliverReceived([invitation()]);
    final copy = Completer<Recipe?>();
    recipes.answer = copy.future;

    final answered = vm.accept(invitation());
    // The server stops listing it as waiting before the copy arrives.
    repository.deliverReceived(const []);
    await pumpEventQueue();
    expect(vm.isAnswering('i1'), isTrue);
    expect(vm.invitations.map((i) => i.id), ['i1']);

    // A second yes while the first is on its way writes nothing.
    expect(await vm.accept(invitation()), RecipeInvitationOutcome.failed);
    expect(repository.writes, ['accept i1']);

    copy.complete(invitedRecipe('r1'));
    expect(await answered, RecipeInvitationOutcome.accepted);
    expect(recipes.waitedFor, ['r1']);
    expect(vm.invitations, isEmpty);
  });

  test(
    'a refused yes says it is gone, an offline one keeps the card',
    () async {
      final vm = RecipeInvitationsViewModel(
        repository: repository,
        recipes: recipes,
      );
      addTearDown(vm.dispose);
      repository.deliverReceived([invitation()]);

      repository.refusal = FirebaseException(
        plugin: 'functions',
        code: 'unavailable',
      );
      expect(await vm.accept(invitation()), RecipeInvitationOutcome.offline);
      expect(vm.invitations, hasLength(1));

      repository.refusal = FirebaseException(
        plugin: 'functions',
        code: 'failed-precondition',
      );
      expect(
        await vm.accept(invitation()),
        RecipeInvitationOutcome.notAvailable,
      );
      expect(vm.invitations, isEmpty);
    },
  );
}
