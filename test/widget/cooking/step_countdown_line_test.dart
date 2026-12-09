import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/services/cooking/step_timer_service.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/cooking/step_countdown_line.dart';

void main() {
  Widget harness(StepTimerService service, String id) => MaterialApp(
    home: Scaffold(
      body: StepCountdownLine(service: service, timerId: id),
    ),
  );

  testWidgets('shows the time left for its own step only', (tester) async {
    final service = StepTimerService();
    service.startTimer(id: 'step-1', duration: const Duration(minutes: 7));

    await tester.pumpWidget(harness(service, 'step-1'));
    expect(find.text('07:00'), findsOneWidget);

    await tester.pumpWidget(harness(service, 'step-2'));
    expect(find.text('07:00'), findsNothing);

    service.resetTimer('step-1');
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    await service.dispose();
  });

  testWidgets('a paused timer keeps its time and shows the pause glyph', (
    tester,
  ) async {
    final service = StepTimerService();
    service.startTimer(id: 'step-1', duration: const Duration(minutes: 7));
    service.pauseTimer('step-1');

    await tester.pumpWidget(harness(service, 'step-1'));
    expect(find.text('07:00'), findsOneWidget);
    expect(find.byIcon(ButleryIcons.pause), findsOneWidget);

    service.resetTimer('step-1');
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    await service.dispose();
  });
}
