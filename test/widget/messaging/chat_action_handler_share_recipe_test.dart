// Sharing recipes into a chat: the picker pops the chosen recipes themselves,
// and the handler has to send each of them.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/services/messaging_service.dart';
import 'package:butlery/viewmodels/recipe_list_viewmodel.dart';
import 'package:butlery/views/messaging/chat_view/chat_action_handler.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/helpers/widget_test_app.dart';
import '../../test_support/base_unit_test.dart';

class _MockMessagingService extends Mock implements MessagingService {}

class _MockAuthRepository extends Mock implements AuthRepository {}

class _Recipes extends Fake with ChangeNotifier implements RecipeListViewModel {
  _Recipes(this.all);
  final List<Recipe> all;
  @override
  bool get isLoading => false;
  @override
  bool get hasError => false;
  @override
  List<Recipe> get recipes => all;
  @override
  List<Recipe> get allMatching => all;
}

void main() {
  late _MockMessagingService messagingService;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await BaseUnitTest.setupUnit();
  });

  setUp(() async {
    await TestServiceLocator.initialize();
    messagingService = _MockMessagingService();
    when(
      () => messagingService.sendRecipeShare(
        conversationId: any(named: 'conversationId'),
        recipeId: any(named: 'recipeId'),
        recipeTitle: any(named: 'recipeTitle'),
        message: any(named: 'message'),
      ),
    ).thenAnswer((_) async {});
    TestServiceLocator.registerMock<MessagingService>(messagingService);
    TestServiceLocator.registerMock<AuthRepository>(_MockAuthRepository());
    TestServiceLocator.registerMock<RecipeListViewModel>(
      _Recipes([
        RecipeFactory.build(id: 'r1', title: 'Linssoppa'),
        RecipeFactory.build(id: 'r2', title: 'Pannkakor'),
      ]),
    );
    production.ServiceLocator.initialize(DIContainer());
  });

  tearDown(() async {
    await TestServiceLocator.reset();
  });

  tearDownAll(() async {
    await BaseUnitTest.teardownUnit();
  });

  testWidgets('every picked recipe is sent, in the order of the list', (
    tester,
  ) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) => Center(
            child: ElevatedButton(
              onPressed: () => ChatActionHandler(
                conversationId: 'conv-1',
                context: context,
              ).handleAttachment('recipe'),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    for (final name in ['Linssoppa', 'Pannkakor']) {
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Lägg till (2)'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    verifyInOrder([
      () => messagingService.sendRecipeShare(
        conversationId: 'conv-1',
        recipeId: 'r1',
        recipeTitle: 'Linssoppa',
        message: any(named: 'message'),
      ),
      () => messagingService.sendRecipeShare(
        conversationId: 'conv-1',
        recipeId: 'r2',
        recipeTitle: 'Pannkakor',
        message: any(named: 'message'),
      ),
    ]);
  });
}
