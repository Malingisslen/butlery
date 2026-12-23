/// Unit tests for NotificationContentManager
///
/// Tests notification content generation including template creation,
/// variable substitution and localization.
/// Tests against the REAL NotificationContentManager production code.
library;

import 'package:flutter_test/flutter_test.dart';

// Production code being tested
import 'package:butlery/services/notifications/modules/notification_content_manager.dart';
import 'package:butlery/services/notifications/notification_types.dart';

// Test infrastructure
import '../../../../test_support/base_unit_test.dart';
import '../../../../infrastructure/di/test_service_locator.dart';

void main() {
  group('NotificationContentManager', () {
    late NotificationContentManager contentManager;

    // Create test notification strategy
    NotificationStrategy createTestStrategy({
      NotificationType? type,
      NotificationCategory? category,
      NotificationPriority? priority,
      Map<String, String>? localization,
    }) {
      return NotificationStrategy(
        notificationType: 'test',
        destination: NotificationDestination(NotificationRoutes.home),
        type: type ?? NotificationType.immediate,
        priority: priority ?? NotificationPriority.medium,
        category: category ?? NotificationCategory.social,
        localization:
            localization ??
            {
              'title_sv': 'Test titel {senderName}',
              'body_sv': 'Test meddelande {recipeTitle}',
              'title_en': 'Test title {senderName}',
              'body_en': 'Test message {recipeTitle}',
            },
        requiresInternet: true,
      );
    }

    setUp(() async {
      // Initialize test infrastructure
      await BaseUnitTest.setupUnit();
      await TestServiceLocator.initialize();

      // Create the REAL NotificationContentManager
      contentManager = NotificationContentManager(
        userId: 'test-user-123',
      );
    });

    tearDown(() async {
      // Clean up
      await TestServiceLocator.reset();
      BaseUnitTest.resetMocks();
    });

    group('Template Creation', () {
      test(
        'should create Swedish notification template with variable substitution',
        () {
          // Arrange
          final strategy = createTestStrategy();
          final variables = {
            'senderName': 'Anna',
            'recipeTitle': 'Köttbullar med gräddsås',
          };

          // Act
          final template = contentManager.createNotificationContent(
            strategy: strategy,
            variables: variables,
          );

          // Assert
          expect(template.title, equals('Test titel Anna'));
          expect(
            template.body,
            equals('Test meddelande Köttbullar med gräddsås'),
          );
          expect(template.data['category'], equals('social'));
          expect(template.data['type'], equals('immediate'));
        },
      );

      test(
        'the top-level Swedish text takes the Swedish per-locale values (BUT-2351)',
        () {
          final template = contentManager.createNotificationContent(
            strategy: createTestStrategy(),
            variables: {'senderName': '', 'recipeTitle': 'Soppa'},
            variablesByLocale: {
              'sv': {'senderName': 'Okänd användare'},
              'en': {'senderName': 'Unknown user'},
            },
          );

          expect(template.title, 'Test titel Okänd användare');
          expect(template.body, 'Test meddelande Soppa');
          expect(
            template.translations?['en']?.title,
            'Test title Unknown user',
          );
        },
      );

      test('should create English notification template', () {
        // Arrange
        final strategy = createTestStrategy();
        final variables = {
          'senderName': 'John',
          'recipeTitle': 'Pasta Carbonara',
        };

        // Act
        final template = contentManager.createEnglishTemplate(
          strategy: strategy,
          variables: variables,
        );

        // Assert
        expect(template.title, equals('Test title John'));
        expect(template.body, equals('Test message Pasta Carbonara'));
        expect(template.data['language'], equals('en'));
      });

      test('should handle missing template variables gracefully', () {
        // Arrange
        final strategy = createTestStrategy();
        final variables = <String, String>{}; // Empty variables

        // Act
        final template = contentManager.createNotificationContent(
          strategy: strategy,
          variables: variables,
        );

        // Assert
        expect(
          template.title,
          equals('Test titel {senderName}'),
        ); // Variable not replaced
        expect(template.body, equals('Test meddelande {recipeTitle}'));
      });

      test('should create fallback template on localization error', () {
        // Arrange
        final strategy = createTestStrategy(
          localization: {}, // Empty localization
        );
        final variables = {'test': 'value'};

        // Act
        final template = contentManager.createNotificationContent(
          strategy: strategy,
          variables: variables,
        );

        // Assert
        expect(template.title, equals('Ny aktivitet'));
        expect(template.body, equals('Du har ny aktivitet i Butlery'));
        expect(template.data['fallback'], isNull); // Fallback only on error
      });

      test('should include additional data and actions in template', () {
        // Arrange
        final strategy = createTestStrategy();
        final variables = {'senderName': 'Test'};
        final additionalData = {
          'recipeId': 'recipe-123',
          'actionType': 'shared',
        };
        final actions = [
          const NotificationAction(
            id: 'view',
            title: 'View Recipe',
            data: {'action': 'navigate', 'destination': '/recipe/123'},
          ),
        ];

        // Act
        final template = contentManager.createNotificationContent(
          strategy: strategy,
          variables: variables,
          additionalData: additionalData,
          imageUrl: 'https://example.com/image.jpg',
          actions: actions,
        );

        // Assert
        expect(template.data['recipeId'], equals('recipe-123'));
        expect(template.data['actionType'], equals('shared'));
        expect(template.imageUrl, equals('https://example.com/image.jpg'));
        expect(template.actions, hasLength(1));
        expect(template.actions?.first.id, equals('view'));
      });
    });

    group('Deep-link fields (BUT-2400)', () {
      const strategy = NotificationStrategy.chatMessage;
      const extra = <String, dynamic>{
        'conversationId': 'conv-1',
        'route': '/not-a-route',
        'notificationType': '',
      };

      void expectChatFields(NotificationTemplate t, String targetId) {
        expect(t.data['route'], NotificationRoutes.conversation);
        expect(t.data['targetId'], targetId);
        expect(t.data['notificationType'], 'new_message');
      }

      test('createNotificationContent stamps them over additionalData', () {
        expectChatFields(
          contentManager.createNotificationContent(
            strategy: strategy,
            variables: const {'title': 'Anna', 'body': 'Hej'},
            additionalData: extra,
          ),
          'conv-1',
        );
      });

      test('createEnglishTemplate stamps them over additionalData', () {
        expectChatFields(
          contentManager.createEnglishTemplate(
            strategy: strategy,
            variables: const {'title': 'Anna', 'body': 'Hej'},
            additionalData: extra,
          ),
          'conv-1',
        );
      });
    });
  });
}
