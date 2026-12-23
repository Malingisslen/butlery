import 'package:flutter/material.dart';
import 'package:butlery/core/extensions/localization_extension.dart';

// Import focused components
import 'package:butlery/widgets/common/state/state_enums.dart';
import 'package:butlery/widgets/common/state/loading_states.dart';
import 'package:butlery/widgets/common/state/empty_states.dart';
import 'package:butlery/widgets/common/state/message_states.dart';

export 'state/state_enums.dart';

/// Universal state widget facade. Delegates to specialized state modules.
class StateWidget extends StatelessWidget {
  final StateType type;
  final String? title;
  final String? subtitle;
  final String? message;

  /// Vad som bevarades. Bara i fellaget, och bara nar nagot stod pa spel.
  final String? preserved;
  final IconData? icon;
  final String? actionLabel;
  final VoidCallback? onAction;
  final String? secondaryActionLabel;
  final VoidCallback? onSecondaryAction;
  final Widget? customAction;
  final EmptyStateVariant? emptyVariant;
  final LoadingVariant? loadingVariant;
  final int? skeletonItemCount;
  final Color? iconColor;
  final double? iconSize;
  final EdgeInsets? padding;

  const StateWidget({
    super.key,
    required this.type,
    this.title,
    this.subtitle,
    this.message,
    this.preserved,
    this.icon,
    this.actionLabel,
    this.onAction,
    this.secondaryActionLabel,
    this.onSecondaryAction,
    this.customAction,
    this.emptyVariant,
    this.loadingVariant,
    this.skeletonItemCount,
    this.iconColor,
    this.iconSize,
    this.padding,
  });

  /// Laddning: tallrikslinje + text
  ///
  /// [message] säger vad som hämtas, till exempel "Hämtar veckomenyn …"
  /// (ellipsen är tecknet … med mellanslag före, content-style-guide.md:63).
  /// Den är obligatorisk: en linje utan ord säger bara att appen är upptagen,
  /// och regeln är "tallrikslinje med text som säger vad som hämtas".
  /// Förvalet är tallrikslinjen; ärtbaljan var förval tidigare och är ingen
  /// laddningsindikator.
  factory StateWidget.loading({
    required String message,
    LoadingVariant variant = LoadingVariant.plateLine,
    int itemCount = 5,
  }) {
    return StateWidget(
      type: StateType.loading,
      message: message,
      loadingVariant: variant,
      skeletonItemCount: itemCount,
    );
  }

  /// Skeleton loading for recipe list.
  factory StateWidget.skeletonRecipeList({int itemCount = 5}) {
    return StateWidget(
      type: StateType.loading,
      loadingVariant: LoadingVariant.skeletonRecipeList,
      skeletonItemCount: itemCount,
    );
  }

  /// Skeleton loading for single recipe card.
  factory StateWidget.skeletonRecipeCard() {
    return const StateWidget(
      type: StateType.loading,
      loadingVariant: LoadingVariant.skeletonRecipeCard,
    );
  }

  /// Empty state for "no recipes".
  factory StateWidget.noRecipes({String? actionLabel, VoidCallback? onAction}) {
    return StateWidget(
      type: StateType.empty,
      emptyVariant: EmptyStateVariant.noRecipes,
      actionLabel: actionLabel,
      onAction: onAction,
    );
  }

  /// Empty state for "no search results".
  /// [subtitle] replaces "Prova att söka på något annat".
  factory StateWidget.noSearchResults({
    String? subtitle,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    return StateWidget(
      type: StateType.empty,
      emptyVariant: EmptyStateVariant.noSearchResults,
      subtitle: subtitle,
      actionLabel: actionLabel,
      onAction: onAction,
    );
  }

  /// Empty state for "no friends found".
  factory StateWidget.noFriendsSearchResults({
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    return StateWidget(
      type: StateType.empty,
      emptyVariant: EmptyStateVariant.noFriendsSearchResults,
      actionLabel: actionLabel,
      onAction: onAction,
    );
  }

  /// Empty state for "no groups found".
  factory StateWidget.noGroupsSearchResults({
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    return StateWidget(
      type: StateType.empty,
      emptyVariant: EmptyStateVariant.noGroupsSearchResults,
      actionLabel: actionLabel,
      onAction: onAction,
    );
  }

  /// Empty state for "no menu".
  factory StateWidget.noMenu({String? actionLabel, VoidCallback? onAction}) {
    return StateWidget(
      type: StateType.empty,
      emptyVariant: EmptyStateVariant.noMenu,
      actionLabel: actionLabel,
      onAction: onAction,
    );
  }

  /// Empty state for "no shopping list".
  factory StateWidget.noShoppingList({
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    return StateWidget(
      type: StateType.empty,
      emptyVariant: EmptyStateVariant.noShoppingList,
      actionLabel: actionLabel,
      onAction: onAction,
    );
  }

  /// Empty state for "no friends".
  factory StateWidget.noFriends({String? actionLabel, VoidCallback? onAction}) {
    return StateWidget(
      type: StateType.empty,
      emptyVariant: EmptyStateVariant.noFriends,
      actionLabel: actionLabel,
      onAction: onAction,
    );
  }

  /// Error state.
  ///
  /// Tre delar, i ordning (content-style-guide.md § Felmeddelandets struktur):
  /// [message] säger **vad som hände**, [preserved] säger **vad som bevarades**
  /// och lämnas utelämnad när ingenting stod på spel, och [actionLabel] med
  /// [onAction] säger **vad du kan göra**.
  factory StateWidget.error({
    required String message,
    String? preserved,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    return StateWidget(
      type: StateType.error,
      message: message,
      preserved: preserved,
      actionLabel: actionLabel,
      onAction: onAction,
    );
  }

  /// Success state with confirmation.
  factory StateWidget.success({
    required String message,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    return StateWidget(
      type: StateType.success,
      message: message,
      actionLabel: actionLabel,
      onAction: onAction,
    );
  }

  /// Informational banner (neutral notice, not an error or success).
  factory StateWidget.info({
    required String message,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    return StateWidget(
      type: StateType.info,
      message: message,
      actionLabel: actionLabel,
      onAction: onAction,
    );
  }

  /// Empty state with custom content. [variant] decides illustration or icon
  /// (and supplies title and subtitle when they are not given); a secondary
  /// action is drawn as a text button under the primary one.
  factory StateWidget.empty({
    Key? key,
    String? title,
    String? subtitle,
    IconData? icon,
    String? actionLabel,
    VoidCallback? onAction,
    String? secondaryActionLabel,
    VoidCallback? onSecondaryAction,
    Widget? customAction,
    EmptyStateVariant variant = EmptyStateVariant.generic,
  }) {
    return StateWidget(
      key: key,
      type: StateType.empty,
      title: title,
      subtitle: subtitle,
      icon: icon,
      actionLabel: actionLabel,
      onAction: onAction,
      secondaryActionLabel: secondaryActionLabel,
      onSecondaryAction: onSecondaryAction,
      customAction: customAction,
      emptyVariant: variant,
    );
  }

  /// BUT-986: branded empty state for notifications. Uses the peaPod
  /// illustration via [EmptyStateVariant.noNotifications].
  factory StateWidget.noNotifications({
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    return StateWidget(
      type: StateType.empty,
      actionLabel: actionLabel,
      onAction: onAction,
      emptyVariant: EmptyStateVariant.noNotifications,
    );
  }

  /// BUT-986: empty state for comment threads.
  factory StateWidget.noComments({
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    return StateWidget(
      type: StateType.empty,
      actionLabel: actionLabel,
      onAction: onAction,
      emptyVariant: EmptyStateVariant.noComments,
    );
  }

  /// BUT-979: branded empty state for the groups tab. Uses the peaPod
  /// illustration via [EmptyStateVariant.noGroups]. Pass [onCreateGroup]
  /// to wire the "Create group" CTA — when null the action button is
  /// omitted (display-only mode).
  factory StateWidget.noGroups({
    String? actionLabel,
    VoidCallback? onCreateGroup,
  }) {
    return StateWidget(
      type: StateType.empty,
      actionLabel: actionLabel,
      onAction: onCreateGroup,
      emptyVariant: EmptyStateVariant.noGroups,
    );
  }

  @override
  Widget build(BuildContext context) {
    switch (type) {
      case StateType.loading:
        return _buildLoadingState(context);
      case StateType.skeleton:
        return _buildSkeletonState(context);
      case StateType.empty:
        return _buildEmptyState(context);
      case StateType.error:
        return _buildErrorState(context);
      case StateType.success:
        return _buildSuccessState(context);
      case StateType.info:
        return _buildInfoState(context);
      case StateType.warning:
        return _buildWarningState(context);
    }
  }

  Widget _buildLoadingState(BuildContext context) {
    // LoadingStates owns its own per-variant centering; the state facade adds
    // no centering of its own here.
    return LoadingStates.buildLoadingState(
      context,
      variant: loadingVariant,
      message: message,
      skeletonItemCount: skeletonItemCount,
    );
  }

  Widget _buildSkeletonState(BuildContext context) {
    return _buildLoadingState(context);
  }

  Widget _buildEmptyState(BuildContext context) {
    // Resolve null actionLabel to l10n defaults for known variants
    final resolvedActionLabel = actionLabel ?? _defaultActionLabel(context);
    return EmptyStates.buildEmptyState(
      context,
      variant: emptyVariant,
      title: title,
      subtitle: subtitle,
      icon: icon,
      actionLabel: resolvedActionLabel,
      onAction: onAction,
      secondaryActionLabel: secondaryActionLabel,
      onSecondaryAction: onSecondaryAction,
      customAction: customAction,
      iconColor: iconColor,
      iconSize: iconSize,
      padding: padding,
    );
  }

  Widget _buildErrorState(BuildContext context) {
    return MessageStates.buildErrorState(
      context,
      title: title,
      message: message,
      preserved: preserved,
      icon: icon,
      actionLabel:
          actionLabel ?? (onAction != null ? context.l10n.commonRetry : null),
      onAction: onAction,
      iconColor: iconColor,
      iconSize: iconSize,
      padding: padding,
    );
  }

  Widget _buildSuccessState(BuildContext context) {
    return MessageStates.buildSuccessState(
      context,
      title: title,
      message: message,
      icon: icon,
      actionLabel: actionLabel,
      onAction: onAction,
      iconColor: iconColor,
      iconSize: iconSize,
      padding: padding,
    );
  }

  Widget _buildInfoState(BuildContext context) {
    return MessageStates.buildInfoState(
      context,
      title: title,
      message: message,
      icon: icon,
      actionLabel: actionLabel,
      onAction: onAction,
      iconColor: iconColor,
      iconSize: iconSize,
      padding: padding,
    );
  }

  Widget _buildWarningState(BuildContext context) {
    return MessageStates.buildWarningState(
      context,
      title: title,
      message: message,
      icon: icon,
      actionLabel: actionLabel,
      onAction: onAction,
      iconColor: iconColor,
      iconSize: iconSize,
      padding: padding,
    );
  }

  /// Resolve default action label for known empty state variants via l10n
  String? _defaultActionLabel(BuildContext context) {
    if (onAction == null) return null;
    switch (emptyVariant) {
      case EmptyStateVariant.noRecipes:
        return context.l10n.stateAddRecipes;
      case EmptyStateVariant.noMenu:
        return context.l10n.menuGenerate;
      case EmptyStateVariant.noShoppingList:
        return context.l10n.stateCreateWeeklyMenu;
      case EmptyStateVariant.noFriends:
        return context.l10n.shareAddFriends;
      default:
        return null;
    }
  }
}
