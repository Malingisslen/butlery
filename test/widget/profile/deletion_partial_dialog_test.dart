// A partial deletion: the account is gone and some parts remain. The way on is
// support with the audit id, which the contact button copies; the dialog can
// only be left through its buttons, and its words keep the dialog's own size.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/common/profile/dialogs/profile_dialogs.dart';

void main() {
  final sv = AppLocalizationsSv();
  late List<String?> clipboard;
  late List<String?> contacted;

  setUp(() {
    clipboard = [];
    contacted = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            clipboard.add((call.arguments as Map)['text'] as String?);
          }
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  Future<void> open(WidgetTester tester, {required String? auditLogId}) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('sv'),
        theme: AppTheme.lightTheme,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => ProfileDialogs.showPartialDeletionDialog(
                context,
                failedCount: 2,
                auditLogId: auditLogId,
                onContactSupport: (id) async => contacted.add(id),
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

  testWidgets('contacting support copies the audit id and passes it on', (
    tester,
  ) async {
    await open(tester, auditLogId: 'audit-123');

    await tester.tap(
      find.widgetWithText(FilledButton, sv.accountDeletionPartialContact),
    );
    await tester.pumpAndSettle();

    expect(clipboard, ['audit-123']);
    expect(contacted, ['audit-123']);
  });

  testWidgets('without an audit id nothing is copied and support is still '
      'reached', (tester) async {
    await open(tester, auditLogId: null);

    expect(find.text(sv.accountDeletionPartialNoAuditId), findsOneWidget);
    await tester.tap(
      find.widgetWithText(FilledButton, sv.accountDeletionPartialContact),
    );
    await tester.pumpAndSettle();

    expect(clipboard, isEmpty);
    expect(contacted, [null]);
  });

  testWidgets('a tap outside does not close it; Stäng does', (tester) async {
    await open(tester, auditLogId: 'audit-123');

    await tester.tapAt(const Offset(4, 4));
    await tester.pumpAndSettle();
    expect(find.text(sv.accountDeletionPartialTitle), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, sv.commonClose));
    await tester.pumpAndSettle();
    expect(find.text(sv.accountDeletionPartialTitle), findsNothing);
    expect(contacted, isEmpty);
  });

  testWidgets('the body has no style of its own, so it keeps the dialog text '
      'size', (tester) async {
    await open(tester, auditLogId: 'audit-123');

    final body = tester.widget<Text>(
      find.text(sv.accountDeletionPartialBody(2)),
    );
    expect(body.style, isNull);
  });
}
