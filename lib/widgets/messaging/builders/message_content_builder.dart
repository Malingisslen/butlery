// lib/widgets/messaging/builders/message_content_builder.dart

import 'package:flutter/material.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:butlery/core/utils/firebase_url_utils.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/messaging/message.dart';
import 'package:butlery/models/messaging/pending_image_status.dart';
import 'package:butlery/widgets/messaging/pending_image_bubble.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/image/fullscreen_image_viewer.dart';
import 'package:butlery/widgets/messaging/poll_message_widget.dart';
import 'package:butlery/models/messaging/poll.dart';

/// Builds message content widgets based on message type.
class MessageContentBuilder {
  MessageContentBuilder._();

  /// Build content widget based on message type.
  static Widget build({
    required BuildContext context,
    required Message message,
    required bool isFromCurrentUser,
    String? currentUserId,
    void Function(String optionId)? onPollVote,
    VoidCallback? onPollClose,
  }) {
    switch (message.type) {
      case MessageType.text:
        return _buildTextContent(context, message, isFromCurrentUser);
      case MessageType.recipeShare:
        return _buildRecipeShareContent(context, message, isFromCurrentUser);
      case MessageType.menuShare:
        return _buildMenuShareContent(context, message, isFromCurrentUser);
      case MessageType.shoppingListShare:
        return _buildShoppingListShareContent(
          context,
          message,
          isFromCurrentUser,
        );
      case MessageType.image:
        return _buildImageContent(context, message, isFromCurrentUser);
      case MessageType.voice:
        return _buildVoiceContent(context, message, isFromCurrentUser);
      case MessageType.system:
        return _buildTextContent(context, message, isFromCurrentUser);
      case MessageType.duplicateBlocked:
        // BUT-1904. `MessageBubble.build` returns its own centred row for a
        // blocked message before it ever calls this builder, so drawing
        // anything here would be a second copy of that row rather than a
        // fallback. Present because the switch is exhaustive.
        return const SizedBox.shrink();
      case MessageType.poll:
        return _buildPollContent(
          context,
          message,
          isFromCurrentUser,
          currentUserId: currentUserId.orEmpty(),
          onVote: onPollVote,
          onClose: onPollClose,
        );
    }
  }

  static Widget _buildTextContent(
    BuildContext context,
    Message message,
    bool isFromCurrentUser,
  ) {
    final cs = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          message.content,
          style: AppTextStyles.bodyMedium.copyWith(
            color: isFromCurrentUser ? cs.onPrimary : cs.onSurface,
          ),
        ),
        if (message.isEdited)
          Padding(
            padding: const EdgeInsets.only(top: AppDimensions.space4),
            child: Text(
              context.l10n.messagingEdited,
              style: AppTextStyles.labelSmall.copyWith(
                color: isFromCurrentUser
                    ? AppModeColors.textSecondaryOnInk()
                    : cs.onSurfaceVariant,
                fontStyle: FontStyle.italic,
              ),
            ),
          ),
      ],
    );
  }

  static Widget _buildRecipeShareContent(
    BuildContext context,
    Message message,
    bool isFromCurrentUser,
  ) {
    final recipeTitle =
        message.metadata?['recipeTitle'] ?? context.l10n.messagingUnknownRecipe;
    return _buildShareCard(
      context: context,
      isFromCurrentUser: isFromCurrentUser,
      icon: ButleryIcons.utensils,
      label: context.l10n.messagingRecipeShared,
      title: recipeTitle,
      subtitle:
          message.content.isNotEmpty &&
              message.content != 'Delade ett recept: $recipeTitle' &&
              message.content !=
                  context.l10n.chatSharedRecipeLine('$recipeTitle')
          ? message.content
          : null,
    );
  }

  static Widget _buildMenuShareContent(
    BuildContext context,
    Message message,
    bool isFromCurrentUser,
  ) {
    final menuTitle =
        message.metadata?['menuTitle'] ?? context.l10n.messagingUnknownMenu;
    return _buildShareCard(
      context: context,
      isFromCurrentUser: isFromCurrentUser,
      icon: ButleryIcons.utensils,
      label: context.l10n.messagingMenuShared,
      title: menuTitle,
    );
  }

  static Widget _buildShoppingListShareContent(
    BuildContext context,
    Message message,
    bool isFromCurrentUser,
  ) {
    final listTitle =
        message.metadata?['listTitle'] ??
        context.l10n.messagingUnknownShoppingList;
    return _buildShareCard(
      context: context,
      isFromCurrentUser: isFromCurrentUser,
      icon: ButleryIcons.shoppingCart,
      label: context.l10n.messagingShoppingListShared,
      title: listTitle,
    );
  }

  static Widget _buildShareCard({
    required BuildContext context,
    required bool isFromCurrentUser,
    required IconData icon,
    required String label,
    required String title,
    String? subtitle,
  }) {
    final cs = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.all(AppDimensions.space8),
      decoration: BoxDecoration(
        color: isFromCurrentUser
            ? AppModeColors.surfaceRaisedOnInk()
            : cs.surface,
        borderRadius: BorderRadius.circular(AppDimensions.radiusControl),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(AppDimensions.space8),
            decoration: BoxDecoration(
              color: isFromCurrentUser
                  ? cs.primary
                  : cs.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(AppDimensions.radiusControl),
            ),
            child: ButleryIcon(
              icon,
              color: isFromCurrentUser ? cs.onPrimary : cs.onSurface,
              size: AppDimensions.iconSizeM,
            ),
          ),
          const SizedBox(width: AppDimensions.space8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: AppTextStyles.labelMedium.copyWith(
                    color: isFromCurrentUser ? cs.onPrimary : cs.onSurface,
                  ),
                ),
                Text(
                  title,
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: isFromCurrentUser ? cs.onPrimary : cs.onSurface,
                  ),
                ),
                if (subtitle != null)
                  Text(
                    subtitle,
                    style: AppTextStyles.labelSmall.copyWith(
                      color: isFromCurrentUser
                          ? AppModeColors.textSecondaryOnInk()
                          : cs.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static Widget _buildImageContent(
    BuildContext context,
    Message message,
    bool isFromCurrentUser,
  ) {
    final cs = Theme.of(context).colorScheme;
    final imageUrl = (message.metadata?['imageUrl'] as String?).orEmpty();

    if (imageUrl.isEmpty &&
        message.metadata?[pendingImageMetadataKey] == true) {
      return PendingImageBubble(
        message: message,
        isFromCurrentUser: isFromCurrentUser,
      );
    }

    if (imageUrl.isEmpty) {
      return Text(
        context.l10n.messagingImageLoadFailed,
        style: AppTextStyles.bodyMedium.copyWith(
          color: isFromCurrentUser ? cs.onPrimary : cs.onSurface,
          fontStyle: FontStyle.italic,
        ),
      );
    }

    return Container(
      constraints: const BoxConstraints(
        maxWidth: AppDimensions.messageAttachmentMaxWidth,
        maxHeight: AppDimensions.chatImageMaxHeight,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            label: context.l10n.a11yImageMessageTap,
            button: true,
            child: GestureDetector(
              onTap: () => FullscreenImageViewer.open(
                context,
                [imageUrl],
                caption: message.content.isNotEmpty ? message.content : null,
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(
                  AppDimensions.radiusControl,
                ),
                child: CachedNetworkImage(
                  imageUrl: imageUrl,
                  cacheKey: FirebaseUrlUtils.stableCacheKey(imageUrl),
                  fit: BoxFit.cover,
                  placeholder: (context, url) => _buildImagePlaceholder(
                    context: context,
                    isFromCurrentUser: isFromCurrentUser,
                    isLoading: true,
                  ),
                  errorWidget: (context, url, error) => _buildImagePlaceholder(
                    context: context,
                    isFromCurrentUser: isFromCurrentUser,
                    isLoading: false,
                  ),
                ),
              ),
            ),
          ),
          if (message.content.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: AppDimensions.space8),
              child: Text(
                message.content,
                style: AppTextStyles.bodyMedium.copyWith(
                  color: isFromCurrentUser ? cs.onPrimary : cs.onSurface,
                ),
              ),
            ),
        ],
      ),
    );
  }

  static Widget _buildImagePlaceholder({
    required BuildContext context,
    required bool isFromCurrentUser,
    required bool isLoading,
  }) {
    final cs = Theme.of(context).colorScheme;

    return Container(
      height: 150,
      color: isFromCurrentUser
          ? AppModeColors.surfaceRaisedOnInk()
          : cs.surface,
      child: Center(
        // An image that loads is a still plate, never a spinner
        // (B-18; same as the recipe images in P4-U05).
        // The plate carries what is loading for the screen reader.
        child: isLoading
            ? Semantics(
                label: context.l10n.loadingImage,
                child: const SizedBox.expand(),
              )
            : Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ButleryIcon(
                    ButleryIcons.imageOff,
                    size: AppDimensions.iconSizeXxl,
                    color: isFromCurrentUser
                        ? AppModeColors.textSecondaryOnInk()
                        : cs.onSurfaceVariant,
                  ),
                  const SizedBox(height: AppDimensions.space4),
                  Text(
                    context.l10n.messagingImageLoadError,
                    style: AppTextStyles.labelSmall.copyWith(
                      color: isFromCurrentUser
                          ? AppModeColors.textSecondaryOnInk()
                          : cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  static Widget _buildVoiceContent(
    BuildContext context,
    Message message,
    bool isFromCurrentUser,
  ) {
    final cs = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.all(AppDimensions.space8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ButleryIcon(
            ButleryIcons.playOutline,
            color: isFromCurrentUser ? cs.onPrimary : cs.onSurface,
          ),
          const SizedBox(width: AppDimensions.space8),
          Text(
            context.l10n.messagingVoiceMessage,
            style: AppTextStyles.bodyMedium.copyWith(
              color: isFromCurrentUser ? cs.onPrimary : cs.onSurface,
            ),
          ),
        ],
      ),
    );
  }

  static Widget _buildPollContent(
    BuildContext context,
    Message message,
    bool isFromCurrentUser, {
    required String currentUserId,
    void Function(String optionId)? onVote,
    VoidCallback? onClose,
  }) {
    final cs = Theme.of(context).colorScheme;
    final pollData = message.metadata?['poll'] as Map<String, dynamic>?;
    if (pollData == null) {
      return Text(
        context.l10n.messagingPoll,
        style: AppTextStyles.bodyMedium.copyWith(
          color: isFromCurrentUser ? cs.onPrimary : cs.onSurface,
          fontStyle: FontStyle.italic,
        ),
      );
    }

    final poll = Poll.fromMap(pollData);
    return PollMessageWidget(
      poll: poll,
      currentUserId: currentUserId,
      isFromCurrentUser: isFromCurrentUser,
      onVote: onVote,
      onClose: onClose,
      // BUT-1908. Read off the message's metadata, a SIBLING of `poll` — the
      // repository stamps it during hydration and it never round-trips to
      // Firestore. Without it the widget cannot tell "0 röster" from "the votes
      // were never fetched", and draws an active close button over the latter.
      voteHydration: PollVoteHydration.fromMetadata(message.metadata),
    );
  }
}
