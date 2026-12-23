/// The server's closed table of what the app may send (BUT-2644): a strategy the
/// table lacks, or lists differently, is refused with `invalid-argument` and the
/// notification is silently lost.
library;

import 'dart:io';
import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/notification_preferences.dart';
import 'package:butlery/services/notifications/notification_types.dart';
import 'package:butlery/services/notifications/recipe_activity_strategies.dart';

String _source(String path) {
  final code = File(path).readAsStringSync();
  return code.replaceAll(RegExp(r'^\s*//.*$', multiLine: true), '');
}

/// The body of `export const <name> ... = {` up to its closing line.
String _objectBody(String source, String name) {
  final match = RegExp(
    'export const $name\\b[^=]*= \\{\\n(.*?)\\n\\}( as const)?;',
    dotAll: true,
  ).firstMatch(source);
  expect(match, isNotNull, reason: '$name not found');
  return match!.group(1)!;
}

typedef _ServerType = ({
  String category,
  String route,
  String delivery,
  String? request,
});

Map<String, _ServerType> _serverTypes() {
  final body = _objectBody(
    _source('functions/src/notifications/client-notification-types.ts'),
    'CLIENT_NOTIFICATION_TYPES',
  );
  String? field(String entry, String name) =>
      RegExp('\\b$name: "([^"]*)"').firstMatch(entry)?.group(1);
  return {
    for (final m in RegExp(r'(\w+): \{([^{}]*)\}').allMatches(body))
      m.group(1)!: (
        category: field(m.group(2)!, 'category')!,
        route: field(m.group(2)!, 'route')!,
        delivery: field(m.group(2)!, 'delivery')!,
        request: field(m.group(2)!, 'request'),
      ),
  };
}

/// `title` and `body` of `REQUEST_TEXTS.<request>.<language>`, with the
/// template placeholders written as the app writes them.
({String title, String body}) _requestText(String request, String language) {
  final all = _objectBody(
    _source('functions/src/notifications/request-notification.ts'),
    'REQUEST_TEXTS',
  );
  final start = all.indexOf('  $request: {');
  expect(start, isNot(-1), reason: '$request not found');
  final block = all.substring(start);
  final text = RegExp(
    '$language: \\{\\s*title: "([^"]*)",\\s*body: [^`]*`([^`]*)`',
    dotAll: true,
  ).firstMatch(block);
  expect(text, isNotNull, reason: '$request.$language not found');
  return (
    title: text!.group(1)!,
    body: text.group(2)!.replaceAll(r'${', '{'),
  );
}

void main() {
  final strategies = [
    ...NotificationStrategy.all,
    ...RecipeActivityStrategies.all,
  ];

  late Map<String, _ServerType> server;

  setUpAll(() => server = _serverTypes());

  test('the app and the server name the same types', () {
    expect(
      server.keys.toSet(),
      strategies.map((s) => s.notificationType).toSet(),
    );
  });

  test('each type has the route, category and silence the server expects', () {
    for (final strategy in strategies) {
      final entry = server[strategy.notificationType];
      final type = strategy.notificationType;
      expect(entry, isNotNull, reason: '$type is not in the server table');
      expect(entry!.route, strategy.destination.route, reason: '$type route');
      expect(entry.category, strategy.category.name, reason: '$type category');
      expect(
        entry.delivery == 'silent',
        strategy.type == NotificationType.silent,
        reason: '$type silent',
      );
    }
  });

  test('only the two requests open a send to someone who is not a friend', () {
    expect(
      {
        for (final e in server.entries)
          if (e.value.request != null) e.key: e.value.request,
      },
      {
        NotificationStrategy.friendRequest.notificationType: 'friend',
        NotificationStrategy.recipeShareRequest.notificationType:
            'recipeShareRequest',
      },
    );
  });

  for (final language in ['sv', 'en']) {
    final l10n = lookupAppLocalizations(Locale(language));

    test('the server writes the app\'s friend request text ($language)', () {
      final text = _requestText('friend', language);
      final app = NotificationStrategy.friendRequest.localization;

      expect(text.title, app['title_$language']);
      expect(
        text.body,
        app['body_$language']!.replaceAll('{senderName}', '{name}'),
      );
    });

    test('the server writes the app\'s recipe request text ($language)', () {
      final text = _requestText('recipeShareRequest', language);

      expect(text.title, l10n.recipeShareRequestNotifTitle);
      expect(
        text.body,
        l10n.recipeShareRequestNotifBody('{name}', '{title}'),
      );
    });

    test('the server names an unknown sender as the app does ($language)', () {
      final block = _objectBody(
        _source('functions/src/notifications/request-notification.ts'),
        'UNKNOWN_SENDER',
      );
      final name = RegExp('$language: "([^"]*)"').firstMatch(block);

      expect(name?.group(1), l10n.displayUnknownUser);
    });
  }

  test('the server falls back to the app\'s category defaults', () {
    final body = _objectBody(
      _source('functions/src/shared/preference-aware-push.ts'),
      'CLIENT_CATEGORY_DEFAULTS',
    );

    expect(
      {
        for (final m in RegExp(r'(\w+): (true|false)').allMatches(body))
          m.group(1)!: m.group(2) == 'true',
      },
      {
        for (final e
            in NotificationPreferences.defaults().categorySettings.entries)
          e.key.name: e.value,
      },
    );
  });
}
