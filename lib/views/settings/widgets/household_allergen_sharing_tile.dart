// BUT-1693: share your OWN allergen list with your household, so the weekly
// menu stops substituting a guessed four-allergen floor for you.
//
// Direction A of the design preview, chosen whole by Malin 2026-08-12: a second
// switch row directly under the household-allergen filter, the
// TITLE saying what you can do and the SUBTITLE saying what the household sees
// right now. Turning it ON opens the Art. 9(2)(a) consent copy as a dialog;
// turning it OFF has no dialog at all, because withdrawing a consent must never
// be harder than giving it (Art. 7(3)). The row is hidden entirely when there is
// no household to share with — not shown disabled with an explanation.

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:butlery/core/di/household_links_from_locator.dart';
import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/household_allergen_share.dart';
import 'package:butlery/models/profile_lookup.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/repositories/interfaces/household_allergen_share_repository.dart';
import 'package:butlery/services/family/household_allergen_sharing_state.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/widgets/common/dialogs/base_dialog.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/layout/butlery_divider.dart';
import 'package:butlery/widgets/common/list/card_row.dart';

/// Settings toggle: share your own allergen list with your household.
///
/// Public (not `_...`) so widget tests can render it, mirroring
/// [HouseholdAllergenFilterTile].
class HouseholdAllergenSharingTile extends StatefulWidget {
  const HouseholdAllergenSharingTile({this.dividerAbove = false, super.key});

  /// As [MealAllergenScopeTile.dividerAbove].
  final bool dividerAbove;

  @override
  State<HouseholdAllergenSharingTile> createState() =>
      _HouseholdAllergenSharingTileState();
}

class _HouseholdAllergenSharingTileState
    extends State<HouseholdAllergenSharingTile> {
  /// The household this member would share into, resolved once. Null means
  /// there is nothing to share with — the row stays hidden rather than
  /// offering a switch whose result nobody could read.
  String? _householdId;

  /// Whether a share document already exists for this member. Null while the
  /// first read is in flight; the row stays hidden until it answers, because a
  /// switch that flips under the user's eyes is worse than a beat of nothing.
  bool? _isSharing;

  bool _busy = false;

  /// Shares under a wording that does not show the member's name (v1, v2).
  /// Still a valid consent where its wording reaches; the name waits for the
  /// member to approve the current text (samtycke-namn).
  bool _needsRenewal = false;

  /// Shares a list with no allergens without having said there are none
  /// (BUT-2606).
  bool _allergensUnanswered = false;

  /// Read once in [initState] — the widgets layer resolves services there, not
  /// in `build`.
  late final bool _featureEnabled;

  @override
  void initState() {
    super.initState();
    _featureEnabled =
        ServiceLocator.tryGet<FeatureFlagService>()?.isEnabled(
          FeatureFlags.enableHouseholdAllergenSharing,
        ) ??
        false;
    _resolve();
  }

  /// Resolved once per mount. A failed read leaves the row hidden until the
  /// member returns to Settings — there is deliberately no in-place retry: the
  /// hidden branch of [build] returns before touching any inherited widget, so
  /// this element registers no dependency and nothing could wake it. Recovery
  /// is a remount, which leaving and re-entering the screen performs.
  Future<void> _resolve() async {
    if (!_featureEnabled) return;
    final state = await resolveHouseholdAllergenSharingState(
      householdLinksFromLocator(),
    );
    if (state == null) return;
    if (!mounted) return;
    setState(() {
      _householdId = state.householdId;
      _isSharing = state.isSharing;
      _needsRenewal = state.needsRenewal;
      _allergensUnanswered = state.allergensUnanswered;
    });
  }

  Future<void> _onChanged(bool value) async {
    if (_busy) return;
    if (value) {
      final consented = await _confirmShare();
      if (consented != true) return; // the switch never moved
      if (!mounted) return; // the screen left while the dialog was up
      await _grant();
      return;
    }
    // Withdrawal is one tap, by design (Art. 7(3)).
    await _revoke();
  }

  Future<bool?> _confirmShare() {
    final l10n = context.l10n;
    return ConfirmationDialog.show(
      context,
      title: l10n.householdAllergenShareConfirmTitle,
      message: l10n.householdAllergenShareConfirmBody,
      primaryActionText: l10n.householdAllergenShareConfirmAction,
      secondaryActionText: l10n.commonCancel,
    );
  }

  /// Only a yes may tell the household "no allergies": an empty list also
  /// comes from someone who never filled theirs in.
  Future<bool> _confirmNoAllergies() async {
    final l10n = context.l10n;
    final answer = await ConfirmationDialog.show(
      context,
      title: l10n.householdAllergenNoneTitle,
      message: l10n.householdAllergenNoneBody,
      primaryActionText: l10n.householdAllergenNoneYes,
      secondaryActionText: l10n.householdAllergenNoneNo,
    );
    return answer == true;
  }

  Future<void> _declareNoAllergies() async {
    final householdId = _householdId;
    final shares = ServiceLocator.tryGet<HouseholdAllergenShareRepository>();
    if (_busy || householdId == null || shares == null) return;
    setState(() => _busy = true);
    try {
      if (!await _confirmNoAllergies()) return;
      await shares.declareNoAllergies(householdId);
      if (mounted) setState(() => _allergensUnanswered = false);
    } catch (e) {
      AppLogger.warning('Could not save the no-allergies answer: $e');
      if (mounted) {
        SnackBarUtils.showFailure(
          context,
          what: context.l10n.householdAllergenShareFailed,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// A sharer under an older wording approving the current one. A consent
  /// record is never re-dated by an edit, so the new one is a new grant:
  /// revoke, then create. If the create fails the member is no longer
  /// sharing, and the row says so.
  Future<void> _renew() async {
    if (_busy) return;
    final consented = await _confirmShare();
    if (consented != true || !mounted) return;
    await _grant(replacing: true);
  }

  Future<void> _grant({bool replacing = false}) async {
    final householdId = _householdId;
    final shares = ServiceLocator.tryGet<HouseholdAllergenShareRepository>();
    final userId = ServiceLocator.tryGet<PermissionService>()?.currentUserId;
    // The PROFILE, never `UserService.allergenPreferences`: that getter falls
    // back to `UserAllergenPreferences.defaults` — four allergens AND two
    // diets — for anyone who has never opened the allergen screen. Sharing
    // that would store a declaration the member never made, and because a
    // tracked diet is a HARD menu requirement it would plan the whole
    // household's menu vegan. The read side refuses exactly this substitution
    // (HouseholdAllergenShare.fromMap); the write side must too.
    final userService = ServiceLocator.tryGet<UserService>();
    if (householdId == null || shares == null || userId == null) return;

    // Set once the old share is gone in the replace branch: a failure after
    // that leaves the member sharing nothing, and the message must say so.
    var oldShareRemoved = false;

    // Latched BEFORE the first await, not just before the write: the profile
    // re-read below is an await too, and leaving the switch live across it lets
    // a second tap re-open the consent dialog and race a second create — whose
    // `ValidationException` would then route into the replace branch and revoke
    // a live allergen share for a moment. Every exit below is inside the try,
    // so the latch always clears.
    setState(() => _busy = true);
    try {
      var profile = userService?.currentUserProfile;
      if (profile != null && !profile.settingsMerged) {
        // `currentUserProfile` is a snapshot from sign-in, and `settingsMerged`
        // is written by `fetchProfile` alone — no settings screen re-runs it.
        // So a member whose settings sub-doc blipped once at login would be
        // refused for the whole session, and no instruction we could print
        // would clear it. `lookupUserProfile` re-reads for self whenever the
        // flag is false (it deliberately never caches an unmerged self
        // profile), which is what makes "try again" a real remedy.
        final lookup = await userService!.lookupUserProfile(userId);
        if (!mounted) return;
        // `found` means the READ succeeded, not that the settings came with
        // it — for anyone but the signed-in user it carries an unmerged
        // profile by design. For THIS call site the status check is dead
        // (`userId` is always self, so an unmerged read arrives as
        // `foundSettingsUnavailable`); it is kept as defence in depth for a
        // future non-self caller, and the `settingsMerged` re-check below is
        // what actually decides.
        profile = lookup.status == ProfileLookupStatus.found
            ? lookup.profile
            : null;
      }
      // `profile.uid != userId` is the account-switch window, and NOTHING
      // downstream can close it: the id is `PermissionService.currentUserId`
      // and the repository compares the share against `requireCurrentUserId()`
      // — both read live auth, so they agree with each other while the
      // ALLERGENS still come from a `UserService` profile left behind by the
      // previous account. Rules see the same two live values. This line is the
      // only thing standing between one person's Art. 9 list and another
      // person's declaration, so do not delete it as redundant.
      if (profile == null || !profile.settingsMerged || profile.uid != userId) {
        // We cannot read this member's own settings, so there is nothing
        // truthful to share. Refuse rather than invent.
        SnackBarUtils.showFailure(
          context,
          what: context.l10n.householdAllergenShareSettingsUnread,
        );
        return;
      }
      // A member who entered nothing shares an EMPTY list, not the
      // defaults: `UserAllergenPreferences.defaults` names four allergens.
      final shared =
          profile.allergenPreferences ?? UserAllergenPreferences.none;
      final noAllergies =
          shared.trackedAllergens.isEmpty && await _confirmNoAllergies();
      if (!mounted) return;
      if (shared.trackedAllergens.isEmpty && !noAllergies) {
        if (!replacing) {
          SnackBarUtils.showInfo(
            context,
            context.l10n.householdAllergenNoneNotShared,
          );
        }
        return;
      }

      // One construction site: two copies drifted once already, and two
      // separate `clock.now()` calls can straddle a tick, leaving the consent
      // timestamp and the mirror timestamp disagreeing about the same act.
      HouseholdAllergenShare buildShare() {
        final now = clock.now();
        return HouseholdAllergenShare(
          householdId: householdId,
          userId: userId,
          trackedAllergens: shared.trackedAllergens,
          trackedDietary: shared.trackedDietary,
          includeUnknownInMenu: shared.includeUnknownInMenu,
          noAllergies: noAllergies,
          consentGranted: true,
          consentVersion: HouseholdAllergenShare.currentConsentVersion,
          consentGrantedAt: now,
          updatedAt: now,
        );
      }

      // The nested try keeps the replace branch inside the scope that owns
      // `buildShare`; the outer one owns the busy latch.
      try {
        if (replacing) {
          await shares.revoke(householdId);
          oldShareRemoved = true;
          if (mounted) setState(() => _isSharing = false);
        }
        // The consent record is written HERE, in the same act as the list —
        // the timestamp is the moment the member said yes, and the version is
        // the wording they were shown.
        await shares.create(buildShare());
        if (mounted) {
          setState(() {
            _isSharing = true;
            _needsRenewal = false;
            _allergensUnanswered = false;
          });
        }
      } on ValidationException {
        // M4: a document already sits there that `getOwn` refused to hand back
        // (its consent record is unreadable), so the switch showed OFF while
        // the member's allergens were in a household-readable collection — and
        // granting could never succeed. The member is consenting right now, so
        // replace it: revoke, then write a fresh record.
        await shares.revoke(householdId);
        await shares.create(buildShare());
        if (mounted) {
          setState(() {
            _isSharing = true;
            _needsRenewal = false;
            _allergensUnanswered = false;
          });
        }
      }
    } catch (e) {
      AppLogger.warning('Could not share the allergen list: $e');
      if (mounted) {
        SnackBarUtils.showFailure(
          context,
          what: oldShareRemoved
              ? context.l10n.householdAllergenShareRenewFailed
              : context.l10n.householdAllergenShareFailed,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _revoke() async {
    final householdId = _householdId;
    final shares = ServiceLocator.tryGet<HouseholdAllergenShareRepository>();
    if (householdId == null || shares == null) return;

    setState(() => _busy = true);
    try {
      await shares.revoke(householdId);
      if (!mounted) return;
      setState(() => _isSharing = false);
      SnackBarUtils.showSuccess(
        context,
        context.l10n.householdAllergenShareStopped,
      );
    } catch (e) {
      AppLogger.warning('Could not stop sharing the allergen list: $e');
      if (mounted) {
        SnackBarUtils.showFailure(
          context,
          what: context.l10n.householdAllergenShareFailed,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sharing = _isSharing;
    // Hidden until we know all three: the feature is on, there is a household
    // to share with, and whether this member already shares. Malin's call —
    // no disabled row with an explanation.
    if (!_featureEnabled || _householdId == null || sharing == null) {
      return const SizedBox.shrink();
    }

    final l10n = context.l10n;
    final renew = sharing && _needsRenewal;
    final unanswered = sharing && !renew && _allergensUnanswered;
    final row = ButleryListRow.toggle(
      label: l10n.householdAllergenShareTitle,
      subtitle: renew
          ? l10n.householdAllergenShareRenewSubtitle
          : unanswered
          ? l10n.householdAllergenNoneSubtitle
          : (sharing
                ? l10n.householdAllergenShareSubtitleOn
                : l10n.householdAllergenShareSubtitleOff),
      checked: sharing,
      onChanged: _onChanged,
    );
    if (!widget.dividerAbove && !renew && !unanswered) return row;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.dividerAbove)
          ButleryDivider(
            spacing: 1,
            indent: ButleryRowInset.of(context),
            endIndent: ButleryRowInset.of(context),
          ),
        row,
        if (renew)
          ButleryListRow(
            label: l10n.householdAllergenShareRenewAction,
            onTap: _renew,
          ),
        if (unanswered)
          ButleryListRow(
            label: l10n.householdAllergenNoneAction,
            onTap: _declareNoAllergies,
          ),
      ],
    );
  }
}
