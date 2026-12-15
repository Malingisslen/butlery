import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/messaging/poll.dart';
import 'package:butlery/services/messaging_service.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog.dart';
import 'package:butlery/widgets/messaging/poll_creation_dialog.dart';
import 'package:butlery/widgets/messaging/poll_sender.dart';

/// Starts a dish poll in the group's chat from the group week view, with the
/// same dialog and message the chat's own poll button uses. The poll carries
/// no day or meal: the winner lands in the plan where closing a poll puts it, so
/// the view cannot promise a place by starting it from one.
Future<void> startGroupMenuPoll(
  BuildContext context, {
  required String conversationId,
  required String creatorId,
}) async {
  final poll = await showButleryDialog<Poll>(
    context: context,
    builder: (_) => PollCreationDialog(creatorId: creatorId),
  );
  if (poll == null || !context.mounted) return;
  await sendPollToConversation(
    context,
    messagingService: ServiceLocator.get<MessagingService>(),
    conversationId: conversationId,
    pollData: poll.toMap(),
    onSent: () {
      if (context.mounted) {
        SnackBarUtils.showSuccess(context, context.l10n.groupMenuPollSent);
      }
    },
  );
}
