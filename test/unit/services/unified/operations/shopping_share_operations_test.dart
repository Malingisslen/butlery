import 'package:flutter_test/flutter_test.dart';
import 'package:butlery/services/unified/operations/shopping_share_operations.dart';

import '../../../../test_support/base_unit_test.dart';
import '../../../../infrastructure/di/test_service_locator.dart';
import '../../../../infrastructure/mocks/production_mocks.dart';

const _testUserId = 'test-user-123';

void main() {
  group('ShoppingShareOperations', () {
    late ShoppingShareOperations operations;

    setUpAll(() async {
      await BaseUnitTest.setupUnit();
    });

    setUp(() async {
      await TestServiceLocator.initialize();

      // Configure permission service with authenticated state
      final mockPermissionService = FakePermissionService();
      mockPermissionService.setPermissionState(
        isAuthenticated: true,
        currentUserId: _testUserId,
        userDisplayName: 'Test User',
      );

      operations = ShoppingShareOperations(
        permissionService: mockPermissionService,
        generateShortUrl: (url) async => url,
      );
    });

    tearDown(() async {
      BaseUnitTest.resetMocks();
      await TestServiceLocator.reset();
    });

    tearDownAll(() async {
      await BaseUnitTest.teardownUnit();
    });

    group('Export Operations', () {
      test('should export list as text', () {
        final result = operations.exportListAsText('list-123');
        expect(result, isA<String>());
        expect(result, contains('Shopping List'));
      });

      test('should export list as minimal text', () {
        final result = operations.exportListAsMinimalText('list-123');
        expect(result, isA<String>());
        expect(result, contains('List list-123'));
      });

      test('should export list as JSON', () {
        final result = operations.exportListAsJson('list-123');
        expect(result, isA<Map<String, dynamic>>());
        expect(result['listId'], equals('list-123'));
        expect(result['items'], isA<List>());
      });

      test('should export list as CSV', () {
        final result = operations.exportListAsCSV('list-123');
        expect(result, isA<String>());
        expect(result, contains('Item'));
        expect(result, contains('Quantity'));
      });
    });

    group('External Sharing Operations', () {
      test('should share list via external apps', () async {
        final result = await operations.shareList(
          listId: 'list-123',
          format: 'text',
          customMessage: 'Check out my shopping list',
        );
        expect(result, isTrue);
      });

      test('should share list in JSON format', () async {
        final result = await operations.shareList(
          listId: 'list-123',
          format: 'json',
        );
        expect(result, isTrue);
      });

      test('should create public link', () async {
        // createPublicLink uses DeepLinkService statics. With auth configured,
        // it generates a URL containing the listId; generateShortUrl falls back
        // to the long URL in test env.
        final result = await operations.createPublicLink('list-123');
        expect(result, isA<String>());
        expect(result, contains('list-123'));
      });
    });

    group('Import Operations', () {
      test('should import from text', () async {
        const text = '''
        Milk - 2 liters
        Bread - 1 loaf
        Eggs - 12
        ''';

        final result = await operations.importFromText(
          text: text,
          listName: 'Imported List',
        );
        expect(result, isA<String?>());
        expect(result, contains('list'));
      });

      test('should import from JSON', () async {
        final jsonData = {
          'name': 'Shopping List',
          'items': [
            {'name': 'Milk', 'quantity': 2, 'unit': 'liters'},
            {'name': 'Bread', 'quantity': 1, 'unit': 'loaf'},
          ],
        };

        final result = await operations.importFromJson(jsonData);
        expect(result, isA<String?>());
        expect(result, contains('list'));
      });
    });

    group('Module Access', () {
      test('should provide access to export module', () {
        final module = operations.export;
        expect(module, isA<ShoppingExportModule>());
        expect(module.exportListAsText('list-123'), isA<String>());
      });
    });
  });
}
