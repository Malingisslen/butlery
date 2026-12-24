import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/recipe/received_recipe_invitation.dart';
import 'package:butlery/models/social/content_type.dart';
import 'package:butlery/services/feature_flags/recipe_invitations_gate.dart';
import 'package:butlery/viewmodels/friends_viewmodel.dart';
import 'package:butlery/viewmodels/recipe_invitations_viewmodel.dart';
import 'package:butlery/widgets/recipe/recipe_invitation_card.dart';
import 'package:butlery/widgets/social/block_user_action.dart';
import 'package:butlery/widgets/social/report_content_dialog.dart';

/// Hands [builder] a card for every recipe invitation that waits, with the
/// answering wired up (BUT-2660). While recipe invitations are off it hands
/// over none and asks for nothing.
class RecipeInvitationsHost extends StatefulWidget {
  const RecipeInvitationsHost({
    required this.builder,
    this.viewModel,
    this.friendsViewModel,
    super.key,
  });

  final Widget Function(BuildContext context, List<Widget> cards) builder;

  /// Injected by tests; otherwise resolved from the service locator.
  final RecipeInvitationsViewModel? viewModel;
  final FriendsViewModel? friendsViewModel;

  @override
  State<RecipeInvitationsHost> createState() => _RecipeInvitationsHostState();
}

class _RecipeInvitationsHostState extends State<RecipeInvitationsHost> {
  RecipeInvitationsViewModel? _vm;
  FriendsViewModel? _friends;
  bool _ownsVm = false;

  @override
  void initState() {
    super.initState();
    _vm = widget.viewModel;
    if (_vm == null &&
        (ServiceLocator.tryGet<RecipeInvitationsGate>()?.isOn ?? false)) {
      _vm = RecipeInvitationsViewModel.fromServices();
      _ownsVm = _vm != null;
    }
  }

  @override
  void dispose() {
    if (_ownsVm) _vm?.dispose();
    if (widget.friendsViewModel == null) _friends?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vm = _vm;
    if (vm == null) return widget.builder(context, const []);
    return ListenableBuilder(
      listenable: vm,
      builder: (context, _) => widget.builder(context, [
        for (final invitation in vm.invitations)
          RecipeInvitationCard(
            key: ValueKey('recipe-invitation-${invitation.id}'),
            invitation: invitation,
            busy: vm.isAnswering(invitation.id),
            onAccept: () => _accept(vm, invitation),
            onDecline: () => _decline(vm, invitation),
            onReport: () => _report(invitation),
            onBlock: () => _block(vm, invitation),
          ),
      ]),
    );
  }

  Future<void> _accept(
    RecipeInvitationsViewModel vm,
    ReceivedRecipeInvitation invitation,
  ) async {
    final outcome = await vm.accept(invitation);
    if (!mounted) return;
    if (outcome == RecipeInvitationOutcome.accepted) {
      SnackBarUtils.showSuccess(
        context,
        context.l10n.recipeInvitationAccepted,
      );
    } else {
      _showFailure(outcome);
    }
  }

  Future<void> _decline(
    RecipeInvitationsViewModel vm,
    ReceivedRecipeInvitation invitation,
  ) async {
    final outcome = await vm.decline(invitation);
    if (!mounted) return;
    if (outcome == RecipeInvitationOutcome.declined) {
      SnackBarUtils.showSuccess(
        context,
        context.l10n.recipeInvitationDeclined,
      );
    } else {
      _showFailure(outcome);
    }
  }

  void _showFailure(RecipeInvitationOutcome outcome) {
    final l10n = context.l10n;
    SnackBarUtils.showFailure(
      context,
      what: switch (outcome) {
        RecipeInvitationOutcome.offline => l10n.errorNetwork,
        RecipeInvitationOutcome.notAvailable =>
          l10n.recipeInvitationNoLongerValid,
        _ => l10n.recipeInvitationFailed,
      },
    );
  }

  void _report(ReceivedRecipeInvitation invitation) {
    ReportContentDialog.show(
      context: context,
      contentType: ContentType.recipe,
      contentId: invitation.recipeId,
      contentOwnerId: invitation.ownerId,
    );
  }

  Future<void> _block(
    RecipeInvitationsViewModel vm,
    ReceivedRecipeInvitation invitation,
  ) async {
    // Built on first use: the friends view model loads the whole friend list.
    final friends = _friends ??=
        widget.friendsViewModel ?? ServiceLocator.get<FriendsViewModel>();
    final blocked = await BlockUserAction.confirmAndBlock(
      context,
      userId: invitation.ownerId,
      displayName: RecipeInvitationCard.ownerNameOf(context, invitation),
      viewModel: friends,
    );
    if (blocked) vm.dismissFrom(invitation.ownerId);
  }
}
