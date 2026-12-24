import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';
import 'package:butlery/widgets/common/dialogs/share_selection/shopping_list_selection_dialog.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';

import '../../../../infrastructure/di/test_service_locator.dart';
import '../../../../infrastructure/helpers/widget_test_app.dart';
import '../../../../test_support/base_unit_test.dart';

class _MockShoppingService extends Mock implements UnifiedShoppingService {}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await BaseUnitTest.setupUnit();
  });

  setUp(() async {
    await TestServiceLocator.initialize();
    final service = _MockShoppingService();
    when(() => service.hasLists).thenReturn(true);
    when(() => service.lists).thenReturn([
      UnifiedShoppingList(
        name: 'Veckohandling',
        ownerId: 'u1',
        ownerDisplayName: 'Malin',
      ),
    ]);
    TestServiceLocator.registerMock<UnifiedShoppingService>(service);
    production.ServiceLocator.initialize(DIContainer());
  });

  tearDown(() async {
    await TestServiceLocator.reset();
  });

  tearDownAll(() async {
    await BaseUnitTest.teardownUnit();
  });

  testWidgets('the lists to share lie in the white card', (tester) async {
    await tester.pumpWidget(
      createLocalizedTestApp(child: const ShoppingListSelectionDialog()),
    );
    await tester.pump();

    expect(
      find.ancestor(
        of: find.text('Veckohandling'),
        matching: find.byType(ButlerySheetCard),
      ),
      findsOneWidget,
    );
  });
}
