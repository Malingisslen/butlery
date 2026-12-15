import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/messaging/message.dart';
import 'package:butlery/views/messaging/chat_view/chat_input_section.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/messaging/image_picker_dialog.dart';
import 'package:butlery/widgets/messaging/poll_creation_dialog.dart';

import '../../infrastructure/helpers/widget_test_app.dart';

/// The write row is one plus, a field and send; everything that can be
/// attached sits in the panel the plus opens (Malin, "A Bara plus").
void main() {
  Widget subject({
    List<String>? attached,
    void Function(Map<String, dynamic>)? onPollCreate,
  }) {
    return createLocalizedTestApp(
      child: ChatInputSection(
        conversationId: 'conv-1',
        onSendMessage: (String _, {MessageType type = MessageType.text}) {},
        onAttachment: (String type) async => attached?.add(type),
        onPollCreate: onPollCreate,
        currentUserId: 'me',
      ),
    );
  }

  testWidgets('the row holds one plus and no loose image, poll or clip', (
    tester,
  ) async {
    await tester.pumpWidget(subject(onPollCreate: (_) {}));

    expect(find.byIcon(ButleryIcons.plus), findsOneWidget);
    expect(find.byIcon(ButleryIcons.image), findsNothing);
    expect(find.byIcon(ButleryIcons.vote), findsNothing);
    expect(find.byIcon(ButleryIcons.paperclip), findsNothing);
    expect(find.byIcon(ButleryIcons.send), findsOneWidget);
  });

  testWidgets('the plus opens a panel with all five ways to attach', (
    tester,
  ) async {
    await tester.pumpWidget(subject(onPollCreate: (_) {}));

    await tester.tap(find.byIcon(ButleryIcons.plus));
    await tester.pumpAndSettle();

    for (final label in [
      'Recept',
      'Meny',
      'Inköpslista',
      'Foto',
      'Skapa omröstning',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    // The plus turns into a close while the panel is open.
    expect(find.byIcon(ButleryIcons.plus), findsNothing);
    expect(find.byIcon(ButleryIcons.x), findsOneWidget);
  });

  testWidgets('without a poll handler the panel offers no poll', (
    tester,
  ) async {
    await tester.pumpWidget(subject());

    await tester.tap(find.byIcon(ButleryIcons.plus));
    await tester.pumpAndSettle();

    expect(find.text('Recept'), findsOneWidget);
    expect(find.text('Skapa omröstning'), findsNothing);
  });

  testWidgets('choosing Recept hands the type on and closes the panel', (
    tester,
  ) async {
    final attached = <String>[];
    await tester.pumpWidget(subject(attached: attached));

    await tester.tap(find.byIcon(ButleryIcons.plus));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(ButleryIcons.utensils));
    await tester.pumpAndSettle();

    expect(attached, ['recipe']);
    expect(find.text('Recept'), findsNothing);
  });

  testWidgets('Meny and Inköpslista hand on their own types', (tester) async {
    final attached = <String>[];
    await tester.pumpWidget(subject(attached: attached));

    await tester.tap(find.byIcon(ButleryIcons.plus));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(ButleryIcons.calendar));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(ButleryIcons.plus));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(ButleryIcons.shoppingCart));
    await tester.pumpAndSettle();

    expect(attached, ['menu', 'shopping_list']);
  });

  testWidgets('Foto opens the image source sheet, not onAttachment', (
    tester,
  ) async {
    final attached = <String>[];
    await tester.pumpWidget(subject(attached: attached));

    await tester.tap(find.byIcon(ButleryIcons.plus));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(ButleryIcons.image));
    await tester.pumpAndSettle();

    expect(find.byType(ImagePickerDialog), findsOneWidget);
    expect(attached, isEmpty);
  });

  testWidgets('Skapa omröstning opens the poll dialog, not onAttachment', (
    tester,
  ) async {
    final attached = <String>[];
    await tester.pumpWidget(subject(attached: attached, onPollCreate: (_) {}));

    await tester.tap(find.byIcon(ButleryIcons.plus));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(ButleryIcons.vote));
    await tester.pumpAndSettle();

    expect(find.byType(PollCreationDialog), findsOneWidget);
    expect(attached, isEmpty);
  });
}
