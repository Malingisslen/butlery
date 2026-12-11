import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/tagging/personal_tag_rule.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/tagging/rule_condition_card.dart';

void main() {
  // Behavior: a yes/no condition stores the answer it shows, so a rule is
  // never rejected for a value the user can see ("Nej") on screen.
  final booleanType = ConditionType.values.firstWhere((t) => t.isBoolean);
  final textType = ConditionType.ingredient;

  Future<List<String>> pumpCard(
    WidgetTester tester,
    ConditionType type,
    String value,
  ) async {
    final written = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('sv'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: RuleConditionCard(
            condition: RuleCondition(
              type: type,
              operator: ConditionOperator.contains,
              value: value,
            ),
            canDelete: false,
            onTypeChanged: (_) {},
            onOperatorChanged: (_) {},
            onValueChanged: written.add,
            onDelete: () {},
          ),
        ),
      ),
    );
    await tester.pump();
    return written;
  }

  testWidgets('an empty yes/no value is written as the shown "false"', (
    tester,
  ) async {
    final written = await pumpCard(tester, booleanType, '');
    expect(written, ['false']);
  });

  testWidgets('an odd yes/no value is written as the shown "false"', (
    tester,
  ) async {
    final written = await pumpCard(tester, booleanType, 'x');
    expect(written, ['false']);
  });

  testWidgets('a stored "true" is left alone', (tester) async {
    final written = await pumpCard(tester, booleanType, 'true');
    expect(written, isEmpty);
  });

  testWidgets('a text condition is left alone', (tester) async {
    final written = await pumpCard(tester, textType, '');
    expect(written, isEmpty);
  });
}
