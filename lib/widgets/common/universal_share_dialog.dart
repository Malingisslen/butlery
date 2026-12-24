// lib/widgets/common/universal_share_dialog.dart - FACADE PATTERN

import 'package:flutter/material.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/services/feature_flags/recipe_invitations_gate.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/universal_share_dialog_viewmodel.dart';

// Import focused components
import 'package:butlery/widgets/common/share_dialog/share_dialog_header.dart';
import 'package:butlery/widgets/common/share_dialog/share_mode_selection.dart';
import 'package:butlery/widgets/common/share_dialog/share_message_input.dart';
import 'package:butlery/widgets/common/share_dialog/share_target_selection_enhanced.dart';
import 'package:butlery/models/friend_category.dart';
import 'package:butlery/widgets/common/share_dialog/share_dialog_states.dart';
import 'package:butlery/widgets/common/share_dialog/share_dialog_actions.dart';
import 'package:butlery/widgets/common/share_dialog/share_dialog_helpers.dart';
import 'package:butlery/widgets/common/feedback/inline_error.dart';

/// Type of content that can be shared
enum ShareContentType {
  recipe,
  menu,
  shoppingList,
  personalTag,
}

/// Sharing method
enum ShareMode {
  staticCopy,
  realtime, // Realtime sharing (for recipes/menus)
}

/// Universell delningsdialog som hanterar alla content-typer
class UniversalShareDialog extends StatefulWidget {
  // Generisk content - kan vara Recipe, Map<String, List<Recipe>>, eller UnifiedShoppingList
  // For bulk sharing: List<Recipe>
  final Object content;
  final ShareContentType contentType;
  final String? initialMessage;
  final List<UserProfile>? availableFriends;
  final List<FriendCategory>? availableGroups;
  final UniversalShareDialogViewModel viewModel;
  final bool isBulkSharing; // Indicates if this is bulk sharing
  final String? menuName; // Optional menu name for menu sharing

  /// Groups ticked when the dialog opens, e.g. the group whose page it was
  /// opened from (BUT-2271).
  final List<String> initialGroupIds;

  const UniversalShareDialog({
    super.key,
    required this.content,
    required this.contentType,
    required this.viewModel,
    this.initialMessage,
    this.availableFriends,
    this.availableGroups,
    this.isBulkSharing = false,
    this.menuName,
    this.initialGroupIds = const [],
  });

  /// Factory constructors for type safety
  factory UniversalShareDialog.recipe({
    required Recipe recipe,
    required UniversalShareDialogViewModel viewModel,
    String? initialMessage,
    List<UserProfile>? availableFriends,
    List<FriendCategory>? availableGroups,
  }) {
    return UniversalShareDialog(
      content: recipe,
      contentType: ShareContentType.recipe,
      viewModel: viewModel,
      initialMessage: initialMessage,
      availableFriends: availableFriends,
      availableGroups: availableGroups,
    );
  }

  factory UniversalShareDialog.menu({
    required Map<String, List<Recipe>> menu,
    required UniversalShareDialogViewModel viewModel,
    String? menuName,
    String? initialMessage,
    List<UserProfile>? availableFriends,
    List<FriendCategory>? availableGroups,
    List<String> initialGroupIds = const [],
  }) {
    return UniversalShareDialog(
      content: menu,
      contentType: ShareContentType.menu,
      viewModel: viewModel,
      menuName: menuName,
      initialMessage: initialMessage,
      availableFriends: availableFriends,
      availableGroups: availableGroups,
      initialGroupIds: initialGroupIds,
    );
  }

  factory UniversalShareDialog.shoppingList({
    required UnifiedShoppingList shoppingList,
    required UniversalShareDialogViewModel viewModel,
    String? initialMessage,
    List<UserProfile>? availableFriends,
    List<FriendCategory>? availableGroups,
    List<String> initialGroupIds = const [],
  }) {
    return UniversalShareDialog(
      content: shoppingList,
      contentType: ShareContentType.shoppingList,
      viewModel: viewModel,
      initialMessage: initialMessage,
      availableFriends: availableFriends,
      availableGroups: availableGroups,
      initialGroupIds: initialGroupIds,
    );
  }

  /// Several recipes in one sheet; each is shared on its own (BUT-2152).
  factory UniversalShareDialog.recipes({
    required List<Recipe> recipes,
    required UniversalShareDialogViewModel viewModel,
    String? initialMessage,
    List<UserProfile>? availableFriends,
    List<FriendCategory>? availableGroups,
  }) {
    return UniversalShareDialog(
      content: recipes,
      contentType: ShareContentType.recipe,
      viewModel: viewModel,
      initialMessage: initialMessage,
      availableFriends: availableFriends,
      availableGroups: availableGroups,
      isBulkSharing: true,
    );
  }

  /// Factory constructor for sharing a personal tag definition
  factory UniversalShareDialog.personalTag({
    required String tagId,
    required String tagName,
    required UniversalShareDialogViewModel viewModel,
    String? initialMessage,
    List<UserProfile>? availableFriends,
    List<FriendCategory>? availableGroups,
  }) {
    return UniversalShareDialog(
      content: {'tagId': tagId, 'tagName': tagName},
      contentType: ShareContentType.personalTag,
      viewModel: viewModel,
      initialMessage: initialMessage,
      availableFriends: availableFriends,
      availableGroups: availableGroups,
    );
  }

  @override
  State<UniversalShareDialog> createState() => _UniversalShareDialogState();
}

class _UniversalShareDialogState extends State<UniversalShareDialog> {
  // Controllers och state
  late final TextEditingController _messageController;
  late final bool _supportsRealtimeSharing;

  /// Recipes are shared as copies only while invitations are on (BUT-2660).
  late final bool _sharesCopies;
  late final bool _hasFriends;

  // Delningsstate
  late ShareMode _selectedMode;
  ShareTargetType _selectedTab = ShareTargetType.friends;
  final Set<String> _selectedFriendIds = {};
  final Set<String> _selectedGroupIds = {};
  String _searchQuery = '';

  /// What went wrong with the last share, shown in the sheet itself: the
  /// sheet stays open, so a snackbar would sit under its barrier.
  String? _failure;

  /// The bulk recipes still to share. After a partial failure only the
  /// recipes that failed stay, so Dela retries just those (BUT-2152).
  late List<Recipe> _unsharedRecipes;

  /// The sheet does not listen to the view model, so it holds its own
  /// in-flight flag to stop a second tap starting a second round.
  bool _sending = false;

  @override
  void initState() {
    super.initState();

    // Initiera controllers
    _messageController = TextEditingController(
      text: widget.initialMessage.orEmpty(),
    );

    // Determine if realtime sharing is supported
    _sharesCopies =
        widget.contentType == ShareContentType.recipe &&
        (ServiceLocator.tryGet<RecipeInvitationsGate>()?.isOn ?? false);
    _supportsRealtimeSharing =
        !_sharesCopies &&
        ShareDialogHelpers.supportsRealtimeSharing(widget.contentType);

    // Set default share mode - collaborative for shopping lists, static copy for others
    _selectedMode =
        (widget.contentType == ShareContentType.shoppingList &&
            _supportsRealtimeSharing)
        ? ShareMode.realtime
        : ShareMode.staticCopy;

    // Check if we have friends or groups
    _hasFriends =
        (widget.availableFriends?.isNotEmpty ?? false) ||
        (widget.availableGroups?.isNotEmpty ?? false);

    _unsharedRecipes = widget.isBulkSharing
        ? List.of(widget.content as List<Recipe>)
        : const [];

    _selectedGroupIds.addAll(widget.initialGroupIds);
    if (widget.initialGroupIds.isNotEmpty) {
      _selectedTab = ShareTargetType.groups;
    }
  }

  @override
  void dispose() {
    _messageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // A sheet body (showUniversalShareSheet): the sheet route draws the
    // surface and the handle. The keyboard inset pads the whole column so the
    // actions stay above the keyboard.
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    final maxHeight =
        (MediaQuery.sizeOf(context).height - inset) *
        AppDimensions.sheetMaxHeightFraction;
    return Padding(
      padding: EdgeInsets.only(bottom: inset),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildHeader(),
            Flexible(
              child: SingleChildScrollView(
                physics: const ClampingScrollPhysics(),
                child: _buildScrollableContent(),
              ),
            ),
            // Action buttons outside scroll view to fix web hit-testing (BUG-019)
            if (_hasFriends) _buildActionButtons(),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return ShareDialogHeader.build(
      context,
      widget.contentType,
      widget.isBulkSharing ? _unsharedRecipes : widget.content,
    );
  }

  Widget _buildScrollableContent() {
    if (!_hasFriends) {
      return ShareDialogStates.buildNoFriendsState(context, widget.contentType);
    }

    return Padding(
      padding: const EdgeInsets.all(AppDimensions.space16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Share mode selection
          // BUT-2399: a list is only ever shared as an invitation, so there is
          // no choice of mode to show.
          if (_supportsRealtimeSharing &&
              widget.contentType != ShareContentType.shoppingList)
            _buildShareModeSelection(),
          if (_sharesCopies)
            Padding(
              padding: const EdgeInsets.only(bottom: AppDimensions.space16),
              child: Text(
                context.l10n.recipeShareModeCopyHint,
                style: AppTextStyles.bodySmall,
              ),
            ),

          // Message input
          _buildMessageInput(),

          // Target selection
          _buildTargetSelection(),
          // Note: Action buttons moved outside scroll view (BUG-019 fix)
        ],
      ),
    );
  }

  Widget _buildShareModeSelection() {
    return ShareModeSelection.build(
      context,
      _selectedMode,
      widget.contentType,
      _supportsRealtimeSharing,
      (mode) => setState(() => _selectedMode = mode),
    );
  }

  Widget _buildMessageInput() {
    return ShareMessageInput.build(
      context,
      _messageController,
      widget.initialMessage,
    );
  }

  Widget _buildTargetSelection() {
    // PHASE 2: Get existing collaborators if this is a shopping list
    Set<String>? existingCollaborators;
    if (widget.contentType == ShareContentType.shoppingList &&
        widget.content is UnifiedShoppingList) {
      final shoppingList = widget.content as UnifiedShoppingList;
      existingCollaborators = shoppingList.collaborators
          .toSet(); // Get current collaborators
    }

    return ShareTargetSelectionEnhanced.build(
      context,
      _selectedTab,
      widget.availableFriends ?? [],
      widget.availableGroups ?? [],
      _selectedFriendIds,
      _selectedGroupIds,
      _searchQuery,
      (tab) {
        if (mounted) {
          setState(() {
            _selectedTab = tab;
            _searchQuery = ''; // Clear search when switching tabs
          });
        }
      },
      (query) => setState(() => _searchQuery = query),
      (friendId) => _toggle(_selectedFriendIds, friendId),
      (groupId) => _toggle(_selectedGroupIds, groupId),
      existingCollaborators:
          existingCollaborators, // PHASE 2: Pass existing collaborators info
    );
  }

  void _toggle(Set<String> ids, String id) {
    if (!mounted) return;
    setState(() {
      if (!ids.remove(id)) ids.add(id);
    });
  }

  Widget _buildActionButtons() {
    return Column(
      children: [
        // content-style-guide.md:87-97: what happened, and that the message
        // and the chosen recipients are still here (:92). The share button
        // below is how to try again, so the error carries no button of its
        // own (Q-P7-09).
        if (_failure != null)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppDimensions.space16,
              vertical: AppDimensions.space8,
            ),
            child: InlineError(
              what: _failure!,
              preserved: widget.isBulkSharing
                  ? context.l10n.shareRecipesRetryOnlyFailed
                  : context.l10n.errorPreservedForm,
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppDimensions.space16,
          ),
          child: ShareDialogActions.buildSelectionSummary(
            context,
            _selectedFriendIds.length + _selectedGroupIds.length,
            ShareDialogHelpers.getContentTypeName(context, widget.contentType),
          ),
        ),
        const SizedBox(height: AppDimensions.space32),
        ShareDialogActions.buildActionButtons(
          context,
          widget.contentType,
          _selectedMode,
          _supportsRealtimeSharing,
          _selectedFriendIds.isNotEmpty || _selectedGroupIds.isNotEmpty,
          _sending || widget.viewModel.isSharing,
          () => Navigator.pop(context),
          _handleShare,
        ),
      ],
    );
  }

  // Share action
  Future<void> _handleShare() async {
    if (_sending || (_selectedFriendIds.isEmpty && _selectedGroupIds.isEmpty)) {
      return;
    }
    setState(() {
      _failure = null;
      _sending = true;
    });

    try {
      bool shareResult = false;
      final message = _messageController.text.trim();
      final friendIds = _selectedFriendIds.toList();
      final groupIds = _selectedGroupIds.toList();
      final allowCollaboration = _selectedMode == ShareMode.realtime;

      switch (widget.contentType) {
        case ShareContentType.recipe when widget.isBulkSharing:
          final notShared = await widget.viewModel.shareRecipes(
            recipes: _unsharedRecipes,
            friendUserIds: friendIds,
            groupIds: groupIds,
            message: message.isNotEmpty ? message : null,
            allowCollaboration: allowCollaboration,
          );
          shareResult = notShared.isEmpty;
          if (!shareResult && mounted) {
            setState(() {
              _unsharedRecipes = notShared;
              _failure = context.l10n.shareRecipesNotShared(
                notShared.length,
                notShared.map((recipe) => recipe.title).join(', '),
              );
            });
            return;
          }
        case ShareContentType.recipe:
          shareResult = await widget.viewModel.shareRecipe(
            recipe: widget.content as Recipe,
            friendUserIds: friendIds,
            groupIds: groupIds,
            message: message.isNotEmpty ? message : null,
            allowCollaboration: allowCollaboration,
          );
        case ShareContentType.menu:
          shareResult = await widget.viewModel.shareMenu(
            menu: widget.content as Map<String, List<Recipe>>,
            menuName: widget.menuName, // Pass user-provided menu name
            friendUserIds: friendIds,
            groupIds: groupIds,
            message: message.isNotEmpty ? message : null,
            allowCollaboration: allowCollaboration,
          );
        case ShareContentType.shoppingList:
          shareResult = await widget.viewModel.shareShoppingList(
            shoppingList: widget.content as UnifiedShoppingList,
            friendUserIds: friendIds,
            groupIds: groupIds,
            message: message.isNotEmpty ? message : null,
          );
        case ShareContentType.personalTag:
          final tagData = widget.content as Map<String, String>;
          shareResult = await widget.viewModel.sharePersonalTag(
            tagId: tagData['tagId']!,
            tagName: tagData['tagName']!,
            friendUserIds: friendIds,
            groupIds: groupIds,
            message: message.isNotEmpty ? message : null,
          );
      }

      if (shareResult && mounted) {
        // A share that landed can still carry a notice, such as a friend the
        // invitation did not reach; it is shown instead of the receipt.
        final notice = widget.viewModel.errorMessage;
        final reached = widget.isBulkSharing
            ? null
            : widget.viewModel.copiesReached;
        final successMessage = reached != null
            ? context.l10n.shareSuccessMessage(reached)
            : ShareDialogHelpers.getSuccessMessage(
                context,
                friendCount: _selectedFriendIds.length,
                groupCount: _selectedGroupIds.length,
                shareMode: _selectedMode,
                sharedList: widget.content,
              );

        // Show success and close the sheet
        Navigator.pop(context, true);

        if (notice != null) {
          SnackBarUtils.showWarning(context, notice);
        } else {
          SnackBarUtils.showSuccess(context, successMessage);
        }
      } else if (widget.viewModel.hasError && mounted) {
        // PHASE 2: the specific validation error from the ViewModel.
        setState(() => _failure = widget.viewModel.errorMessage);
      }
    } catch (e) {
      // Never the exception's own text (content-style-guide.md:95).
      AppLogger.error('Share failed', e);
      if (mounted) {
        setState(() => _failure = context.l10n.shareCouldNotComplete);
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }
}
