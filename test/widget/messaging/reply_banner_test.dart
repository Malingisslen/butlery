// The reply banner above the chat input: who is being answered, the quoted
// text, and a close button that drops the reply.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/messaging/message.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/messaging/reply_banner.dart';

import '../../infrastructure/helpers/widget_test_app.dart';

void main() {
  final message = Message(
    id: 'm1',
    conversationId: 'c1',
    senderId: 'u2',
    senderDisplayName: 'Erik',
    content: 'Ska vi ta pannkakor?',
    type: MessageType.text,
    status: MessageStatus.sent,
    sentAt: DateTime(2026, 10, 17, 12),
  );

  testWidgets('draws the quote edge on its left side', (tester) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: ReplyBanner(message: message, onCancelReply: () {}),
      ),
    );

    final box = tester.widget<Container>(
      find
          .descendant(
            of: find.byType(ReplyBanner),
            matching: find.byType(Container),
          )
          .first,
    );
    final border = (box.decoration! as BoxDecoration).border! as Border;
    expect(border.left.width, AppDimensions.borderWidthAccentEdge);
  });

  testWidgets('names the sender, quotes the message and cancels on close', (
    tester,
  ) async {
    var cancelled = 0;
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: ReplyBanner(message: message, onCancelReply: () => cancelled++),
      ),
    );

    expect(find.textContaining('Erik'), findsOneWidget);
    expect(find.text('Ska vi ta pannkakor?'), findsOneWidget);

    await tester.tap(find.byTooltip('Avbryt svar'));
    await tester.pump();

    expect(cancelled, 1);
  });
}
