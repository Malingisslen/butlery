// BUT-2267: a member of a group the owner has marked as household joins the
// household from the group page, so they can then share their own allergens
// with it. Joining is their own act; the owner decides who may, through who is
// in the group. Joining shares nothing: the consent lives behind
// its own dialog (DPIA Annex A), which the joined state points to.

import 'package:flutter/material.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/di/meal_box_feature_from_locator.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/friend_category.dart';
import 'package:butlery/repositories/household_pantry_scope.dart';
import 'package:butlery/repositories/household_week_scope.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/pantry/household_pantry_merge_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/dialogs/base_dialog.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';

/// "Gå med i hushållet" for a non-owner member of a household-marked [group],
/// or "Du är med i hushållet" once they have. Hidden for everyone else, and
/// while the answer is not known.
class GroupHouseholdJoinTile extends StatefulWidget {
  const GroupHouseholdJoinTile({super.key, required this.group});

  final FriendCategory group;

  @override
  State<GroupHouseholdJoinTile> createState() => _GroupHouseholdJoinTileState();
}

class _GroupHouseholdJoinTileState extends State<GroupHouseholdJoinTile> {
  /// Null until the household read answers; the tile stays hidden meanwhile,
  /// and after a failed read, rather than offer a join to someone who is in.
  bool? _joined;
  bool _busy = false;

  /// Read once in [initState]: services are resolved there, never in `build`.
  late final bool _enabled;
  late final String? _userId;
  late final HouseholdRepository? _households;

  bool get _eligible {
    final uid = _userId;
    final group = widget.group;
    return _enabled &&
        uid != null &&
        group.isHousehold &&
        uid != group.ownerId &&
        group.friendUserIds.contains(uid);
  }

  @override
  void initState() {
    super.initState();
    _enabled =
        ServiceLocator.tryGet<FeatureFlagService>()?.isEnabled(
          FeatureFlags.enableHouseholdAllergenSharing,
        ) ??
        false;
    _userId = ServiceLocator.tryGet<PermissionService>()?.currentUserId;
    _households = ServiceLocator.tryGet<HouseholdRepository>();
    _resolve();
  }

  @override
  void didUpdateWidget(GroupHouseholdJoinTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    final before = oldWidget.group;
    final after = widget.group;
    if (before.id != after.id ||
        before.isHousehold != after.isHousehold ||
        before.friendUserIds.length != after.friendUserIds.length) {
      _joined = null;
      _resolve();
    }
  }

  Future<void> _resolve() async {
    if (!_eligible) return;
    final repo = _households;
    final uid = _userId;
    if (repo == null || uid == null) return;
    try {
      final group = widget.group;
      final joined = (await repo.getForUser(uid)).any(
        (h) =>
            h.isLinkedToGroup &&
            h.sourceGroupId == group.id &&
            h.sourceGroupOwnerId == group.ownerId,
      );
      if (mounted) setState(() => _joined = joined);
    } catch (e) {
      AppLogger.warning('Could not read household membership: $e');
    }
  }

  /// Own weeks stay stored when the household week takes over (del 5a-ii).
  bool get _householdWeekOn =>
      ServiceLocator.tryGet<FeatureFlagService>()?.isEnabled(
        FeatureFlags.enableHouseholdWeek,
      ) ??
      false;

  bool get _sharedPantry {
    final flags = ServiceLocator.tryGet<FeatureFlagService>();
    return flags != null &&
        flags.isEnabled(FeatureFlags.enableHouseholdWeek) &&
        flags.isEnabled(FeatureFlags.enableHouseholdList);
  }

  /// Best effort: the Skafferi tab offers the merge again after a failure.
  Future<void> _mergePantry(
    String userId, {
    required VoidCallback onTooLarge,
    required VoidCallback onBoxesTooLarge,
  }) async {
    try {
      await ServiceLocator.tryGet<HouseholdPantryMergeService>()?.merge(userId);
    } on HouseholdPantryTooLargeException {
      onTooLarge();
    } on HouseholdMealBoxesTooLargeException {
      onBoxesTooLarge();
    } catch (e) {
      AppLogger.warning('Could not merge the pantry after joining: $e');
    }
  }

  Future<void> _join() async {
    final l10n = context.l10n;
    final sharedPantry = _sharedPantry;
    final sharingSentence = mealBoxesEnabled()
        ? l10n.householdJoinPantryBoxesSentence
        : l10n.householdJoinPantrySentence;
    final confirmed = await ConfirmationDialog.show(
      context,
      title: l10n.householdJoinTitle,
      message: [
        l10n.householdJoinConfirmBody,
        if (_householdWeekOn) l10n.householdJoinOwnWeeksSentence,
        if (sharedPantry) sharingSentence,
      ].join('\n\n'),
      primaryActionText: l10n.householdJoinAction,
      secondaryActionText: l10n.commonCancel,
    );
    if (confirmed != true || !mounted) return;
    final repo = _households;
    if (repo == null) return;

    setState(() => _busy = true);
    try {
      await repo.joinGroupHousehold(
        ownerId: widget.group.ownerId,
        groupId: widget.group.id,
      );
      // The week menu asks again which week this person plans in (BUT-2561).
      ServiceLocator.tryGet<HouseholdWeekScope>()?.invalidate();
      // With the shared list off too: a remembered "no household" must not
      // outlive the join (BUT-2840).
      ServiceLocator.tryGet<HouseholdPantryScope>()?.invalidate();
      if (mounted) setState(() => _joined = true);
      final uid = _userId;
      if (sharedPantry && uid != null) {
        await _mergePantry(
          uid,
          onTooLarge: () {
            if (mounted) {
              SnackBarUtils.showFailure(
                context,
                what: l10n.pantryMergeTooLarge,
              );
            }
          },
          onBoxesTooLarge: () {
            if (mounted) {
              SnackBarUtils.showFailure(
                context,
                what: l10n.mealBoxMergeTooLarge,
              );
            }
          },
        );
      }
    } catch (e) {
      AppLogger.warning('Could not join the household: $e');
      if (mounted) {
        SnackBarUtils.showFailure(context, what: l10n.householdJoinFailed);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final joined = _joined;
    if (joined == null || !_eligible) return const SizedBox.shrink();

    final cs = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.only(top: AppDimensions.space12),
      child: ButleryItemRow(
        padded: false,
        leading: ButleryIcon(
          ButleryIcons.house,
          color: joined ? cs.onSurface : cs.onSurfaceVariant,
          size: AppDimensions.iconSizeL,
        ),
        title: joined ? l10n.householdJoinedTitle : l10n.householdJoinTitle,
        subtitle: joined
            ? l10n.householdJoinedSubtitle
            : l10n.householdJoinSubtitle,
        trailing: joined
            ? ButleryTextButton(
                label: l10n.householdOpenSettings,
                onPressed: () => Navigator.pushNamed(
                  context,
                  Routes.settingsFamily,
                  arguments: widget.group.name,
                ),
              )
            : ButleryTextButton(
                label: l10n.householdJoinAction,
                busy: _busy,
                onPressed: _join,
              ),
      ),
    );
  }
}
