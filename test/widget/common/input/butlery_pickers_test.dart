import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/widgets/common/input/butlery_pickers.dart';
import 'package:butlery/widgets/common/surfaces/butlery_card_surface.dart';

import '../../../infrastructure/helpers/widget_test_app.dart';

void main() {
  testWidgets('the date sheet names the chosen day on its button', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    DateTime? picked;
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () async => picked = await showButleryDatePicker(
              context,
              title: 'Bäst före',
              initialDate: DateTime(2026, 12, 22),
              firstDate: DateTime(2026, 12, 1),
              lastDate: DateTime(2027, 1, 31),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.byType(ButleryCardSurface), findsOneWidget);
    await tester.tap(find.text('28'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Välj 28 december'));
    await tester.pumpAndSettle();

    expect(picked, DateTime(2026, 12, 28));
  });

  testWidgets('the clock is on 24 hours', (tester) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        locale: const Locale('en'),
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => showButleryTimePicker(
              context,
              initialTime: const TimeOfDay(hour: 22, minute: 0),
              keyboardIcon: const Icon(Icons.keyboard),
              dialIcon: const Icon(Icons.schedule),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('22'), findsWidgets);
    expect(find.text('PM'), findsNothing);
  });
}
