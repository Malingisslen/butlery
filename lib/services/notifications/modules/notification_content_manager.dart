// lib/services/notifications/modules/notification_content_manager.dart

import 'package:clock/clock.dart';
import 'package:butlery/services/notifications/notification_translations.dart';
import 'package:butlery/services/notifications/notification_types.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/l10n/app_locale.dart';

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
}
