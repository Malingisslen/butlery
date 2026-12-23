// lib/services/notifications/modules/notification_content_manager.dart

import 'package:clock/clock.dart';
import 'package:butlery/services/notifications/notification_translations.dart';
import 'package:butlery/services/notifications/notification_types.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/l10n/app_localizations.dart';

/// Fills in a notification's title and body, in every language the app has.
class NotificationContentManager {
  final String _userId;

  NotificationContentManager({
    required String userId,
  }) : _userId = userId;

  /// Create notification content from strategy with variable substitution
  /// Main entry point for creating notification content
  NotificationTemplate createNotificationContent({
    required NotificationStrategy strategy,
    required Map<String, String> variables,
    LocalizedVariables? variablesByLocale,
    Map<String, dynamic>? additionalData,
    String? imageUrl,
    List<NotificationAction>? actions,
  }) {
    return createTemplate(
      strategy: strategy,
      variables: variables,
      variablesByLocale: variablesByLocale,
      additionalData: additionalData,
      imageUrl: imageUrl,
      actions: actions,
    );
  }

  /// Create notification template from strategy with variable substitution
  /// Handles localization, variable replacement, and data payload construction
  NotificationTemplate createTemplate({
    required NotificationStrategy strategy,
    required Map<String, String> variables,
    LocalizedVariables? variablesByLocale,
    Map<String, dynamic>? additionalData,
    String? imageUrl,
    List<NotificationAction>? actions,
  }) {
    try {
      AppLogger.debug(
        '🔔 Creating notification template for strategy: ${strategy.category.name}',
      );

      // Use Swedish by default (app is primarily Swedish)
      final l = AppLocale.current;
      final titleTemplate =
          strategy.localization['title_sv'] ?? l.notificationDefaultTitle;
      final bodyTemplate =
          strategy.localization['body_sv'] ?? l.notificationDefaultBody;

      // The top-level text is the Swedish slot, so it takes the Swedish
      // per-locale values too; the server falls back to it when the
      // recipient's language cannot be read.
      final svVariables = {...variables, ...?variablesByLocale?['sv']};
      final title = _substituteVariables(titleTemplate, svVariables);
      final body = _substituteVariables(bodyTemplate, svVariables);

      // Build data payload
      final data = <String, dynamic>{
        'type': strategy.type.name,
        'priority': strategy.priority.name,
        'category': strategy.category.name,
        'timestamp': clock.now().toIso8601String(),
        'user_id': _userId,
        ...?additionalData,
        ...strategy.deepLinkData(additionalData),
      };

      final template = NotificationTemplate(
        title: title,
        body: body,
        data: data,
        imageUrl: imageUrl,
        actions: actions,
        translations: translateStrategy(
          strategy,
          variables,
          variablesByLocale: variablesByLocale,
        ),
      );

      AppLogger.success('✅ Created notification template: "$title"');
      return template;
    } catch (e) {
      AppLogger.error('❌ Failed to create notification template', e);
      // Return fallback template
      return _createFallbackTemplate(strategy, variables);
    }
  }

  /// Create English notification template (for international users)
  NotificationTemplate createEnglishTemplate({
    required NotificationStrategy strategy,
    required Map<String, String> variables,
    Map<String, dynamic>? additionalData,
    String? imageUrl,
    List<NotificationAction>? actions,
  }) {
    try {
      // Use English templates
      final titleTemplate = strategy.localization['title_en'] ?? 'New activity';
      final bodyTemplate =
          strategy.localization['body_en'] ??
          'You have new activity in Butlery';

      final title = _substituteVariables(titleTemplate, variables);
      final body = _substituteVariables(bodyTemplate, variables);

      final data = <String, dynamic>{
        'type': strategy.type.name,
        'priority': strategy.priority.name,
        'category': strategy.category.name,
        'timestamp': clock.now().toIso8601String(),
        'user_id': _userId,
        'language': 'en',
        ...?additionalData,
        ...strategy.deepLinkData(additionalData),
      };

      return NotificationTemplate(
        title: title,
        body: body,
        data: data,
        imageUrl: imageUrl,
        actions: actions,
      );
    } catch (e) {
      AppLogger.error('❌ Failed to create English notification template', e);
      return _createFallbackTemplate(strategy, variables);
    }
  }

  /// Build combined notification from multiple templates
  /// Combines multiple notifications into a single summary notification
  /// to prevent notification spam while preserving important information
  NotificationTemplate buildBatchedNotification(
    List<NotificationTemplate> notifications,
  ) {
    if (notifications.isEmpty) {
      throw ArgumentError('Cannot batch empty notification list');
    }

    if (notifications.length == 1) {
      AppLogger.debug('🔔 Single notification in batch, returning as-is');
      return notifications.first;
    }

    try {
      AppLogger.info(
        '🔔 Building batched notification from ${notifications.length} templates',
      );

      final firstNotification = notifications.first;
      final category = firstNotification.data['category'] as String;

      final batchContent = batchContentFor(
        category,
        notifications.length,
        AppLocale.current,
      );

      final batchedTemplate = NotificationTemplate(
        title: batchContent['title']!,
        body: batchContent['body']!,
        data: {
          ...firstNotification.data,
          'batched': true,
          'count': notifications.length,
          'original_notifications': notifications.map((n) => n.data).toList(),
          ...NotificationTemplate.batchDestination(notifications),
        },
        imageUrl: firstNotification.imageUrl, // Use first notification's image
        actions: _generateBatchActions(category),
      );

      AppLogger.success(
        '✅ Created batched notification: "${batchContent['title']}"',
      );
      return batchedTemplate;
    } catch (e) {
      AppLogger.error('❌ Failed to build batched notification', e);
      // Return first notification as fallback
      return notifications.first;
    }
  }

  /// Substitute variables in template strings
  String _substituteVariables(String template, Map<String, String> variables) {
    String result = template;
    variables.forEach((key, value) {
      result = result.replaceAll('{$key}', value);
    });
    return result;
  }

  /// Create fallback template when template creation fails
  NotificationTemplate _createFallbackTemplate(
    NotificationStrategy strategy,
    Map<String, String> variables,
  ) {
    return NotificationTemplate(
      title: AppLocale.current.notificationDefaultTitle,
      body: AppLocale.current.notificationDefaultBody,
      data: {
        'type': strategy.type.name,
        'category': strategy.category.name,
        'timestamp': clock.now().toIso8601String(),
        'fallback': true,
        ...strategy.deepLinkData(null),
      },
    );
  }

  /// Summary title and body for [count] batched notifications of [category].
  static Map<String, String> batchContentFor(
    String category,
    int count,
    AppLocalizations l,
  ) {
    switch (category) {
      case 'recipes':
        return {
          'title': l.notificationTitleNewRecipeActivity,
          'body': l.notificationBatchBodyRecipes(count),
        };
      case 'friends':
        return {
          'title': l.notificationTitleFriendActivity,
          'body': l.notificationBatchBodyFriends(count),
        };
      case 'shopping':
        return {
          'title': l.notificationTitleShoppingLists,
          'body': l.notificationBatchBodyShopping(count),
        };
      case 'collaboration':
        return {
          'title': l.notificationTitleCollaborationActivity,
          'body': l.notificationBatchBodyCollaboration(count),
        };
      default:
        return {
          'title': l.notificationDefaultTitle,
          'body': l.notificationBatchBodyDefault(count),
        };
    }
  }

  /// Generate action buttons for batched notifications
  List<NotificationAction>? _generateBatchActions(String category) {
    final l = AppLocale.current;
    switch (category) {
      case 'recipes':
        return [
          NotificationAction(
            id: 'view_recipes',
            title: l.notificationActionViewRecipes,
            data: const {'action': 'navigate', 'destination': '/recipes'},
          ),
        ];
      case 'friends':
        return [
          NotificationAction(
            id: 'view_friends',
            title: l.notificationActionViewFriends,
            data: const {'action': 'navigate', 'destination': '/friends'},
          ),
        ];
      default:
        return [
          NotificationAction(
            id: 'open_app',
            title: l.notificationActionOpenApp,
            data: const {'action': 'navigate', 'destination': '/home'},
          ),
        ];
    }
  }
}
