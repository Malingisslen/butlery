import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/menus/butlery_menu.dart';

import '../../../infrastructure/helpers/widget_test_app.dart';

const _options = [
  ButleryDropdownOption(value: 'st', label: 'st'),
  ButleryDropdownOption(value: 'dl', label: 'dl'),
  ButleryDropdownOption(value: 'msk', label: 'msk'),
];

void main() {
  final check = find.byWidgetPredicate(
    (w) => w is ButleryIcon && w.icon == ButleryIcons.check,
  );

  testWidgets('the list opens under the field with the chosen row checked', (
    tester,
  ) async {
    String? picked;
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: ButleryDropdown<String>(
            semanticLabel: 'Enhet',
            value: 'dl',
            options: _options,
            onChanged: (v) => picked = v,
          ),
        ),
      ),
    );
    final field = tester.getRect(find.byType(InputDecorator));

    await tester.tap(find.text('dl'));
    await tester.pumpAndSettle();

    expect(check, findsOneWidget);
    expect(
      tester.getTopLeft(find.text('st')).dy,
      greaterThan(field.bottom),
    );

    await tester.tap(find.text('msk'));
    await tester.pumpAndSettle();

    expect(picked, 'msk');
    expect(check, findsNothing);
  });

  testWidgets('a disabled field does not open', (tester) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: const ButleryDropdown<String>(
          semanticLabel: 'Enhet',
          value: 'dl',
          options: _options,
          onChanged: null,
        ),
      ),
    );

    await tester.tap(find.text('dl'));
    await tester.pumpAndSettle();

    expect(find.text('msk'), findsNothing);
  });

  testWidgets('a Form validator shows its error under the field', (
    tester,
  ) async {
    final form = GlobalKey<FormState>();
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Form(
          key: form,
          child: ButleryDropdown<String>(
            semanticLabel: 'Enhet',
            value: null,
            hint: 'Välj',
            options: _options,
            validator: (v) => v == null ? 'Välj en enhet' : null,
            onChanged: (_) {},
          ),
        ),
      ),
    );

    expect(form.currentState!.validate(), isFalse);
    await tester.pump();

    expect(find.text('Välj en enhet'), findsOneWidget);
  });

  testWidgets('back closes the list and nothing under it', (tester) async {
    var leaveAsked = 0;
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => PopScope(
                  canPop: false,
                  onPopInvokedWithResult: (_, _) => leaveAsked++,
                  child: Scaffold(
                    body: ButleryDropdown<String>(
                      semanticLabel: 'Enhet',
                      value: 'dl',
                      options: _options,
                      onChanged: (_) {},
                    ),
                  ),
                ),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('dl'));
    await tester.pumpAndSettle();
    expect(find.text('msk'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.text('msk'), findsNothing);
    expect(find.byType(ButleryDropdown<String>), findsOneWidget);
    expect(leaveAsked, 0);

    // With the list closed, back reaches the page's own guard.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(leaveAsked, 1);
  });
}
