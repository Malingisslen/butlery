/// Nuclear Action Handler Component - Chat Actions Logic
/// Focused component handling ALL chat action logic that was previously
/// scattered throughout the massive ChatView. Implements clean separation
/// of concerns with proper error handling and user feedback.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:butlery/models/messaging/message.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/services/messaging_service.dart';
import 'package:butlery/services/messaging_media_service.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/storage_service.dart';
import 'package:butlery/services/upload/image_upload_service.dart';
import 'package:butlery/repositories/interfaces/recipe_repository.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/widgets/common/dialogs/destructive_confirmation_dialog.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/dialogs/recipe_selection/menu_recipe_selection_dialog.dart';
import 'package:butlery/widgets/common/dialogs/share_selection/menu_week_selection_dialog.dart';
import 'package:butlery/widgets/common/dialogs/share_selection/shopping_list_selection_dialog.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/views/group_weekly_menu_view.dart';
import 'package:butlery/core/keyboard/app_actions.dart'
    show mainTabSwitchRequest;
import 'package:butlery/models/messaging/conversation.dart';
import 'package:butlery/repositories/household_week_scope.dart';
import 'package:butlery/widgets/common/layout/layout_scaffolds.dart'
    show LayoutScaffolds;
import 'package:butlery/views/messaging/conversation_group_detail_view.dart';
import 'package:butlery/views/messaging/chat_view/chat_message_menu.dart';
import 'package:butlery/repositories/interfaces/chat_group_repository.dart';
import 'package:butlery/core/errors/chat_group_error_mapper.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/models/social/content_type.dart';
import 'package:butlery/widgets/social/report_content_dialog.dart';
import 'package:butlery/widgets/social/block_user_action.dart';
import 'package:butlery/widgets/messaging/dialogs/block_group_member_dialog.dart';
import 'package:butlery/viewmodels/friends_viewmodel.dart';
import 'package:butlery/core/utils/log_sanitizer.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/widgets/common/input/styled_input.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog.dart';
import 'package:butlery/widgets/common/dialogs/dialog_cancel_button.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:image_picker/image_picker.dart';

/// Centralized chat action handler with clean interfaces
class ChatActionHandler {
  final String conversationId;
  final BuildContext context;
  final MessagingService _messagingService;
  final MessagingMediaService _mediaService;
  final Function(Message)? onReplyToMessage;

  ChatActionHandler({
    required this.conversationId,
    required this.context,
    this.onReplyToMessage,
  }) : _messagingService = ServiceLocator.get<MessagingService>(),
       _mediaService = MessagingMediaService(
         messagingService: ServiceLocator.get(),
         authRepository: ServiceLocator.get(),
         offlineService: () => ServiceLocator.tryGet<OfflineService>(),
         uploadService: ImageUploadService(
           storageService: ServiceLocator.get<StorageService>(),
         ),
       );

  /// Handle menu actions from chat app bar
  Future<void> handleMenuAction(String action) async {
    switch (action) {
      case 'info':
        await _showConversationInfo();
        break;
      case 'mute':
        await _toggleMute();
        break;
      case 'leave':
        await _leaveConversation();
        break;
      case 'weekly_menu':
        await _openGroupWeeklyMenu();
        break;
      case 'block':
        await _blockFromConversation();
        break;
      default:
        AppLogger.warning('Unknown menu action: $action');
    }
  }

  /// Handle message-specific actions (reply, edit, delete, copy)
  Future<void> handleMessageAction(Message message, String action) async {
    switch (action) {
      case 'reply':
        await _replyToMessage(message);
        break;
      case 'edit':
        await _editMessage(message);
        break;
      case 'delete':
        await _deleteMessage(message);
        break;
      case 'copy':
        await _copyMessage(message);
        break;
      case 'menu':
        await _showMessageMenu(message);
        break;
      case 'report':
        ReportContentDialog.show(
          context: context,
          contentType: ContentType.message,
          contentId: message.id,
          contentOwnerId: message.senderId,
        );
        break;
      default:
        AppLogger.warning('Unknown message action: $action');
    }
  }

  /// Handle sending new messages
  Future<void> handleSendMessage(
    String content, {
    MessageType type = MessageType.text,
  }) async {
    try {
      if (content.trim().isEmpty) {
        AppLogger.warning(
          '📤 [ChatActionHandler] Empty content, aborting send',
        );
        return;
      }

      AppLogger.info('📤 [ChatActionHandler] Received send request');
      AppLogger.debug('📤 [ChatActionHandler] Content: "$content"');
      AppLogger.debug('📤 [ChatActionHandler] Type: $type');
      AppLogger.debug(
        '📤 [ChatActionHandler] Conversation ID: ${conversationId.maskedConversationId}',
      );

      // Send based on message type
      if (type == MessageType.text) {
        AppLogger.debug(
          '📤 [ChatActionHandler] Calling MessagingService.sendTextMessage...',
        );
        await _messagingService.sendTextMessage(
          conversationId: conversationId,
          content: content,
        );
        AppLogger.success(
          '✅ [ChatActionHandler] MessagingService.sendTextMessage completed',
        );
      } else if (type == MessageType.image) {
        AppLogger.debug('📤 [ChatActionHandler] Sending image message...');
        // For images, content would be the path - in production this would upload first
        await _messagingService.sendTextMessage(
          conversationId: conversationId,
          content: '[Image: $content]',
        );
        AppLogger.success('✅ [ChatActionHandler] Image message sent');
      } else {
        AppLogger.debug('📤 [ChatActionHandler] Sending other message type...');
        // For other types, send as text with type prefix
        await _messagingService.sendTextMessage(
          conversationId: conversationId,
          content: content,
        );
        AppLogger.success('✅ [ChatActionHandler] Other type message sent');
      }
      AppLogger.success(
        '✅ [ChatActionHandler] Message send operation completed successfully',
      );
    } catch (e, stackTrace) {
      AppLogger.error('❌ [ChatActionHandler] Failed to send message', e);
      AppLogger.error('❌ [ChatActionHandler] Stack trace: $stackTrace');
      // No SnackBar here, deliberately (BUT-1903). This method's ONLY consumer
      // is ChatInputSection, via `onSendMessage` in chat_view_facade.dart, and
      // that catch shows its own error — so one failed send used to raise two
      // toasts with two different wordings. The rethrow is what carries the
      // failure to the one place that can name the cause.
      rethrow;
    }
  }

  /// Handle swipe-to-reply action directly on a message
  void handleSwipeToReply(Message message) {
    AppLogger.debug('Swipe-to-reply triggered for message: ${message.id}');
    onReplyToMessage?.call(message);
  }

  /// Handle attachment actions
  Future<void> handleAttachment(String attachmentType) async {
    // Check if it's a photo attachment with source
    if (attachmentType.startsWith('photo:')) {
      final sourceName = attachmentType.split(':')[1];
      final source = sourceName == 'camera'
          ? ImageSource.camera
          : ImageSource.gallery;
      await _sharePhoto(source: source);
      return;
    }

    switch (attachmentType) {
      case 'recipe':
        await _shareRecipe();
        break;
      case 'menu':
        await _shareMenu();
        break;
      case 'shopping_list':
        await _shareShoppingList();
        break;
      case 'photo':
        await _sharePhoto();
        break;
      default:
        AppLogger.warning('Unknown attachment type: $attachmentType');
    }
  }

  /// Handle poll creation from the input section. Receives the serialized
  /// poll built by [PollCreationDialog] and sends it as a poll message.
  Future<void> handlePollCreate(Map<String, dynamic> pollData) async {
    AppLogger.info('Creating poll');
    try {
      await _messagingService.sendPollMessage(
        conversationId: conversationId,
        pollData: pollData,
      );
    } catch (e) {
      AppLogger.error('Failed to create poll', e);
      if (!context.mounted) return;
      // P5-U03: names what failed; Försök igen sends the same poll again.
      _showErrorSnackBar(
        context.l10n.chatPollCouldNotBeCreated,
        onRetry: () => handlePollCreate(pollData),
      );
    }
  }

  // Private action implementations
  Future<void> _showConversationInfo() async {
    AppLogger.info('Showing conversation info');

    try {
      if (!context.mounted) return;

      // Get conversation to check if it's a group
      final conversation = await _messagingService.getConversation(
        conversationId,
      );

      if (!context.mounted) return;

      // `groupId`, not `isGroup`: the detail view reads the `chat_groups`
      // document, and only `groupId` says one exists. `Conversation.groupId`'s
      // own doc says not to substitute `isGroup` for it.
      if (conversation != null && conversation.groupId != null) {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (context) => ConversationGroupDetailView(
              conversationId: conversationId,
            ),
          ),
        );
      } else {
        // For direct conversations, show simple info dialog
        final l10n = context.l10n;
        await showButleryDialog<void>(
          context: context,
          builder: (dialogContext) => ButleryDialog.notice(
            title: l10n.chatConversationInfo,
            scrollable: false,
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.chatTypeDirectMessage),
                if (conversation != null) ...[
                  const SizedBox(height: AppDimensions.space8),
                  Text(
                    l10n.chatCreatedAt(
                      conversation.createdAt.toLocal().toString().split('.')[0],
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      }
    } catch (e) {
      AppLogger.error('Failed to show conversation info', e);
    }
  }

  Future<void> _showMessageMenu(Message message) async {
    final userId = ServiceLocator.get<PermissionService>().currentUserId;
    final choice = await showChatMessageMenu(
      context,
      message: message,
      isOwn: userId != null && message.isFromCurrentUser(userId),
    );
    if (choice == null || !context.mounted) return;
    final reaction = choice.reaction;
    if (reaction != null) {
      await _toggleReaction(message, reaction);
      return;
    }
    switch (choice.action!) {
      case ChatMessageAction.reply:
        await handleMessageAction(message, 'reply');
      case ChatMessageAction.copy:
        await handleMessageAction(message, 'copy');
      case ChatMessageAction.edit:
        await handleMessageAction(message, 'edit');
      case ChatMessageAction.delete:
        await handleMessageAction(message, 'delete');
      case ChatMessageAction.report:
        await handleMessageAction(message, 'report');
    }
  }

  Future<void> _toggleReaction(Message message, String emoji) async {
    try {
      await _messagingService.toggleReaction(
        messageId: message.id,
        conversationId: conversationId,
        emoji: emoji,
      );
    } catch (e) {
      AppLogger.error('Failed to toggle reaction', e);
      if (!context.mounted) return;
      _showErrorSnackBar(context.l10n.chatReactionFailed);
    }
  }

  Future<void> _toggleMute() async {
    AppLogger.info('Toggling conversation mute');
    try {
      final conversation = await _messagingService.getConversation(
        conversationId,
      );
      final wasMuted = conversation?.isMuted ?? false;
      if (wasMuted) {
        await _messagingService.unmuteConversation(conversationId);
      } else {
        await _messagingService.muteConversation(conversationId);
      }
      if (!context.mounted) return;
      _showInfoSnackBar(
        wasMuted ? context.l10n.chatUnmuted : context.l10n.chatMuted,
      );
    } catch (e) {
      AppLogger.error('Failed to toggle mute', e);
      if (!context.mounted) return;
      _showErrorSnackBar(context.l10n.chatCouldNotChangeNotifications);
    }
  }

  /// Open the group's weekly menu.
  ///
  /// The plan is keyed by the CONVERSATION id, not by `conversation.groupId` —
  /// `MessagingService.closePoll` writes `groupId: conversation.id`, so reading
  /// with the chat-group id would look at a document nobody writes.
  Future<void> _openGroupWeeklyMenu() async {
    final userId = ServiceLocator.get<PermissionService>().currentUserId;
    if (userId == null) return;

    final conversation = await _messagingService.getConversation(
      conversationId,
    );
    if (!context.mounted) return;
    if (await _isOwnHouseholdChat(conversation, userId)) {
      if (!context.mounted) return;
      // A household's chat plans in the household's week, which is the week
      // the menu tab shows (BUT-2561): open that tab in the shell the user is
      // already in rather than the group week, which no poll here writes.
      mainTabSwitchRequest.value = LayoutScaffolds.menuTab;
      Navigator.of(context).popUntil((route) => route.isFirst);
      return;
    }
    if (!context.mounted) return;

    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => GroupWeeklyMenuView(
          groupId: conversationId,
          groupName: conversation?.title ?? context.l10n.groupMenuUntitledGroup,
          currentUserId: userId,
          chatGroupId: conversation?.groupId,
          participantIds: conversation?.participantIds ?? const [],
          // Starting a poll lives in the chat this was opened from, so the
          // empty state's call to action simply returns there.
          onStartPoll: () => Navigator.of(context).pop(),
        ),
      ),
    );
  }

  /// Whether [conversation] is the chat of the household whose week [userId]
  /// plans in. A scope that cannot answer (offline with no cached household)
  /// also opens the menu tab, which shows the week's own read failure, rather
  /// than a group week the household no longer uses. Any other failure opens
  /// the group week, as before the household week existed.
  Future<bool> _isOwnHouseholdChat(
    Conversation? conversation,
    String userId,
  ) async {
    final householdId = conversation?.householdId;
    final scope = ServiceLocator.tryGet<HouseholdWeekScope>();
    if (householdId == null || scope == null) return false;
    try {
      return await scope.householdIdFor(userId) == householdId;
    } on HouseholdWeekScopeUnknownException {
      return true;
    } catch (e) {
      AppLogger.warning('Household week scope unreadable from chat: $e');
      return false;
    }
  }

  Future<void> _leaveConversation() async {
    AppLogger.info('Leaving conversation');

    try {
      final l10n = context.l10n;
      final conversation = await _messagingService.getConversation(
        conversationId,
      );
      final groupId = conversation?.groupId;
      if (groupId == null || !context.mounted) return;
      final confirmed =
          await DestructiveConfirmationDialog.show(
            context,
            title: l10n.chatLeaveConversation,
            message: l10n.chatLeaveConversationConfirm,
            primaryActionText: l10n.messagingLeave,
            primaryActionIcon: ButleryIcons.logOut,
          ) ??
          false;
      if (!confirmed) return;

      try {
        await ServiceLocator.get<ChatGroupRepository>().removeMember(
          groupId: groupId,
        );
      } catch (e) {
        AppLogger.error('Failed to leave group', e);
        if (!context.mounted) return;
        _showErrorSnackBar(
          ChatGroupErrorMapper.map(
            e,
            genericFallback: l10n.chatCouldNotLeaveConversation,
          ),
        );
        return;
      }
      if (!context.mounted) return;
      _showSuccessSnackBar(l10n.messagingLeftGroup);
      Navigator.of(context).pop();
    } catch (e) {
      AppLogger.error('Failed to leave conversation', e);
      if (!context.mounted) return;
      _showErrorSnackBar(context.l10n.chatCouldNotLeaveConversation);
    }
  }

  /// A DM has one counterparty, so it blocks straight away; a group asks which
  /// member first. Only a DM pops the chat — the group survives the block.
  Future<void> _blockFromConversation() async {
    try {
      final conversation = await _messagingService.getConversation(
        conversationId,
      );
      if (!context.mounted) return;

      if (conversation == null) {
        _showErrorSnackBar(context.l10n.socialCouldNotBlockUser);
        return;
      }

      final currentUserId =
          ServiceLocator.get<PermissionService>().currentUserId;
      if (currentUserId == null) {
        _showErrorSnackBar(context.l10n.socialCouldNotBlockUser);
        return;
      }

      // Registered as a factory, so this instance is ours to dispose.
      final friendsViewModel = ServiceLocator.get<FriendsViewModel>();
      try {
        if (conversation.groupId != null) {
          final member = await BlockGroupMemberDialog.show(
            context,
            participantIds: conversation.participantIds,
            friendsViewModel: friendsViewModel,
          );
          if (member == null || !context.mounted) return;

          await BlockUserAction.confirmAndBlock(
            context,
            userId: member.uid,
            displayName: member.displayName,
            viewModel: friendsViewModel,
            staysInGroup: true,
          );
          return;
        }

        final counterpartId = conversation.participantIds.firstWhere(
          (id) => id != currentUserId,
          orElse: () => '',
        );
        if (counterpartId.isEmpty) {
          _showErrorSnackBar(context.l10n.socialCouldNotBlockUser);
          return;
        }

        // NOT `conversation.title` — a direct conversation is written with an
        // empty title (`conversation_mutation_module`), so the name lives in
        // `participantDisplayNames`, which is what `getDisplayTitle` reads.
        final displayName = conversation.getDisplayTitle(currentUserId);

        // The app bar offers Blockera unconditionally — it has no ViewModel to
        // ask — so this branch is where an already-blocked counterparty is
        // caught. The picker's group branch filters the same case out of its
        // list instead.
        // isBlocked, not getFriendshipStatus — see BUT-2022: the enum
        // answers `friends` first, so this guard would miss an
        // already-blocked counterparty whose cleanup did not finish.
        if (friendsViewModel.isBlocked(counterpartId)) {
          SnackBarUtils.showSuccess(
            context,
            context.l10n.socialUserBlocked(displayName),
          );
          Navigator.of(context).pop();
          return;
        }

        final blocked = await BlockUserAction.confirmAndBlock(
          context,
          userId: counterpartId,
          displayName: displayName,
          viewModel: friendsViewModel,
        );
        if (blocked && context.mounted) Navigator.of(context).pop();
      } finally {
        friendsViewModel.dispose();
      }
    } catch (e) {
      AppLogger.error('Failed to block from conversation', e);
      if (!context.mounted) return;
      _showErrorSnackBar(context.l10n.socialCouldNotBlockUser);
    }
  }

  Future<void> _replyToMessage(Message message) async {
    AppLogger.info('Replying to message: ${message.id}');
    // Notify viewmodel about reply action
    onReplyToMessage?.call(message);
  }

  Future<void> _editMessage(Message message) async {
    AppLogger.info('Editing message: ${message.id}');

    // The dialog owns its controller: disposing it here, right after the
    // pop, broke the dialog's own exit animation, which still builds the
    // field.
    final edited = await showButleryDialog<String>(
      context: context,
      builder: (_) => _EditMessageDialog(initial: message.content),
    );

    if (edited != null &&
        edited.trim().isNotEmpty &&
        edited != message.content) {
      await _saveEdit(message, edited);
    }
  }

  /// Saves [edited] as [message]'s new text. On failure the snackbar says
  /// the message is unchanged, and Försök igen saves the same edit again, so
  /// the typed text is never lost (content-style-guide.md:90-93).
  Future<void> _saveEdit(Message message, String edited) async {
    try {
      await _messagingService.editMessage(
        messageId: message.id,
        newContent: edited,
      );
      AppLogger.success('Message edited');
    } catch (e) {
      AppLogger.error('Failed to edit message', e);
      if (!context.mounted) return;
      _showErrorSnackBar(
        context.l10n.chatEditCouldNotBeSaved,
        preserved: context.l10n.chatEditOriginalKept,
        onRetry: () => _saveEdit(message, edited),
      );
    }
  }

  Future<void> _deleteMessage(Message message) async {
    try {
      final confirmed = await _showDeleteConfirmation();
      if (confirmed) {
        AppLogger.debug('Deleting message: ${message.id}');
        await _messagingService.deleteMessage(message.id);
        AppLogger.success('Message deleted');
      }
    } catch (e) {
      AppLogger.error('Failed to delete message', e);
      if (!context.mounted) return;
      _showErrorSnackBar(context.l10n.chatCouldNotDeleteMessage);
    }
  }

  Future<void> _copyMessage(Message message) async {
    AppLogger.info('Copying message: ${message.content}');

    try {
      await Clipboard.setData(ClipboardData(text: message.content));
      if (!context.mounted) return;
      _showSuccessSnackBar(context.l10n.chatMessageCopied);
    } catch (e) {
      AppLogger.error('Failed to copy message', e);
      if (!context.mounted) return;
      _showErrorSnackBar(context.l10n.chatCouldNotCopyMessage);
    }
  }

  Future<void> _shareRecipe() async {
    AppLogger.info('Sharing recipe');

    try {
      final l10n = context.l10n;
      final selectedRecipes = await showButleryDialog<List<String>>(
        context: context,
        builder: (dialogContext) => MenuRecipeSelectionDialog(
          categoryName: l10n.chatYourRecipes,
        ),
      );

      if (selectedRecipes != null && selectedRecipes.isNotEmpty) {
        final recipeId = selectedRecipes.first;
        // Look up the real title so the share card shows the recipe name
        // (read() is user-scoped; falls back to a generic label if null).
        final recipe = await ServiceLocator.get<RecipeRepository>().read(
          recipeId,
        );
        if (!context.mounted) return;
        await _messagingService.sendRecipeShare(
          conversationId: conversationId,
          recipeId: recipeId,
          recipeTitle: recipe?.title ?? l10n.chatSharedRecipe,
          message: l10n.chatCheckOutRecipe,
        );
      }
    } catch (e) {
      AppLogger.error('Failed to share recipe', e);
      if (!context.mounted) return;
      _showErrorSnackBar(context.l10n.chatCouldNotShareRecipe);
    }
  }

  Future<void> _shareMenu() async {
    AppLogger.info('Sharing menu');

    try {
      // Weekly menus are keyed by ISO week — pick which week to share.
      final weekStart = await showButleryDialog<DateTime>(
        context: context,
        builder: (_) => const MenuWeekSelectionDialog(),
      );
      if (weekStart == null) return;

      final read = await ServiceLocator.get<WeeklyMenuPlanService>().readWeek(
        weekStart,
      );
      if (!context.mounted) return;

      // BUT-1962: `getWeek` reported a failed read as an empty plan, so the
      // branch below told the user the week held no menu when what we had was
      // no answer. The two deserve different messages — one is a fact about
      // their menu, the other is a fault they can retry.
      if (read.readFailed) {
        _showErrorSnackBar(weeklyPlanReadFailedMessage);
        return;
      }
      final plan = read.plan;

      if (plan.isEmpty) {
        _showInfoSnackBar(context.l10n.chatNoMenuForWeek);
        return;
      }

      final weekNum = IsoWeekUtils.isoWeekNumber(weekStart);
      await _messagingService.sendMenuShare(
        conversationId: conversationId,
        menuId: plan.id,
        menuTitle: context.l10n.chatMenuShareTitle(weekNum),
        message: context.l10n.chatCheckOutMenu,
      );
    } catch (e) {
      AppLogger.error('Failed to share menu', e);
      if (!context.mounted) return;
      _showErrorSnackBar(context.l10n.chatCouldNotShareMenu);
    }
  }

  Future<void> _shareShoppingList() async {
    AppLogger.info('Sharing shopping list');

    try {
      final list = await showButleryDialog<UnifiedShoppingList>(
        context: context,
        builder: (_) => const ShoppingListSelectionDialog(),
      );
      if (list == null || !context.mounted) return;

      await _messagingService.sendShoppingListShare(
        conversationId: conversationId,
        listId: list.id,
        listTitle: list.name,
        message: context.l10n.chatCheckOutShoppingList,
      );
    } catch (e) {
      AppLogger.error('Failed to share shopping list', e);
      if (!context.mounted) return;
      _showErrorSnackBar(context.l10n.chatCouldNotShareShoppingList);
    }
  }

  Future<void> _sharePhoto({ImageSource source = ImageSource.gallery}) async {
    AppLogger.info(
      'Sharing photo from ${source == ImageSource.camera ? "camera" : "gallery"}',
    );

    try {
      final l10n = context.l10n;
      // Show loading indicator
      _showInfoSnackBar(l10n.chatLoadingImage);

      // Use MediaService to pick and send image
      final outcome = await _mediaService.pickAndSendImage(
        conversationId: conversationId,
        source: source,
        onProgress: (progress) {
          // Could update UI with progress here
          AppLogger.debug(
            'Upload progress: ${(progress * 100).toStringAsFixed(0)}%',
          );
        },
      );

      switch (outcome) {
        case ImageSendOutcome.sent:
          _showSuccessSnackBar(l10n.chatImageSent);
        case ImageSendOutcome.queued:
          _showInfoSnackBar(l10n.chatImageQueuedOffline);
        case ImageSendOutcome.notSent:
          _showErrorSnackBar(l10n.chatNoImageSelected);
      }
    } catch (e) {
      AppLogger.error('Failed to share photo', e);
      if (!context.mounted) return;
      _showErrorSnackBar(context.l10n.chatCouldNotSharePhoto);
    }
  }

  Future<bool> _showDeleteConfirmation() async {
    final l10n = context.l10n;
    return await DestructiveConfirmationDialog.show(
          context,
          title: l10n.chatDeleteMessageTitle,
          primaryActionText: l10n.chatDeleteMessage,
        ) ??
        false;
  }

  // BUT-2025: through `SnackBarUtils`. The raw `ScaffoldMessenger` this
  // replaced painted `colorScheme.error`, so `socialCouldNotBlockUser` —
  // reachable from here AND from `block_user_action.dart`, which already used
  // the shared helper — arrived in two different colours inside one blocking
  // flow.
  //
  // P5-U03: every chat failure is the three-part failure snackbar
  // (content-style-guide.md:87-97): what happened, what was kept when typed
  // content is at stake, and Försök igen when there is something to retry,
  // else Stäng. Never OK.
  void _showErrorSnackBar(
    String message, {
    String? preserved,
    VoidCallback? onRetry,
  }) {
    SnackBarUtils.showFailure(
      context,
      what: message,
      preserved: preserved,
      action: onRetry == null ? null : FailureAction.retry(onRetry),
    );
  }

  void _showSuccessSnackBar(String message) {
    SnackBarUtils.showSuccess(context, message);
  }

  void _showInfoSnackBar(String message) {
    SnackBarUtils.showInfo(
      context,
      message,
      duration: const Duration(seconds: 2),
    );
  }

  void dispose() {
    // Clean up any resources
  }
}

/// The edit dialog for one message. It owns its text controller, so the
/// controller lives exactly as long as the dialog, exit animation included.
class _EditMessageDialog extends StatefulWidget {
  const _EditMessageDialog({required this.initial});

  final String initial;

  @override
  State<_EditMessageDialog> createState() => _EditMessageDialogState();
}

class _EditMessageDialogState extends State<_EditMessageDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ButleryDialog(
      title: l10n.chatEditMessage,
      scrollable: false,
      content: StyledInput(
        controller: _controller,
        hint: l10n.chatWriteYourMessage,
        maxLines: null,
        maxLength: 5000,
      ),
      actions: [
        const DialogCancelButton(),
        ButleryTextButton(
          label: l10n.commonSave,
          onPressed: () => Navigator.of(context).pop(_controller.text),
        ),
      ],
    );
  }
}
