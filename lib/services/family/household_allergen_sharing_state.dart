import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/household_allergen_share.dart';
import 'package:butlery/services/family/household_links.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';

/// Whether the member's household-allergen-sharing switch is shown, and how,
/// as `HouseholdAllergenSharingTile` draws it (BUT-1693).
class HouseholdAllergenSharingState {
  const HouseholdAllergenSharingState({
    required this.householdId,
    required this.isSharing,
    required this.needsRenewal,
    this.allergensUnanswered = false,
  });

  /// The household this member would share into.
  final String householdId;

  /// A share of their own exists, or a row of their own that `getOwn` refused
  /// as corrupt.
  final bool isSharing;

  /// Shares under a wording that does not show the member's name (v1, v2).
  /// Still a valid consent where its wording reaches; the name waits for the
  /// member to approve the current text (samtycke-namn).
  final bool needsRenewal;

  /// Shares a list with no allergens without having said there are none, so
  /// the household still counts common allergens for them (BUT-2606).
  final bool allergensUnanswered;
}

/// Null wherever the sharing row stays hidden: the feature is off, a
/// collaborator is not registered, there is no household, a solo household
/// with no share of their own, or a read failed.
Future<HouseholdAllergenSharingState?> resolveHouseholdAllergenSharingState(
  HouseholdLinks links,
) async {
  final featureEnabled =
      links.featureFlags()?.isEnabled(
        FeatureFlags.enableHouseholdAllergenSharing,
      ) ??
      false;
  if (!featureEnabled) return null;
  try {
    final households = links.households();
    final shares = links.allergenShares();
    // The PERMISSION handle: `getForUser` refuses a caller that is not the
    // named user, so this is an auth question, not a profile one.
    final userId = links.currentUserId();
    if (households == null || shares == null || userId == null) return null;

    // The same household the menu reads shares from (BUT-2267).
    final household = await households.getActiveForUser(userId);
    if (household == null) return null; // no household → the row stays hidden
    final householdId = household.id;
    HouseholdAllergenShare? own;
    var corrupt = false;
    try {
      own = await shares.getOwn(householdId);
    } on FormatException catch (e) {
      // A row of their own whose body disagrees with its path. `getOwn`
      // refuses it, rightly, but hiding the row would leave this member no
      // way to withdraw it (DPIA R7, seventh gate). Shown ON: switching it
      // off revokes by path, which a corrupt row does not stop.
      AppLogger.warning('Own allergen share is unreadable: $e');
      corrupt = true;
    }

    // A household DOCUMENT is not somebody to share with. `ensureForUser`
    // creates a solo `households/{id}` the first time anyone opens Min
    // familj, the family rating or who's-eating, so a person living alone
    // has one — and the row's subtitle would then tell them "Hushållet
    // gissar just nu åt dig" when nobody is guessing anything.
    //
    // It hides the OFFER, never a withdrawal `getOwn` can see. (A share
    // whose consent record is unusable comes back null; the replace branch
    // on grant handles that one.) Hiding the row from someone who HAS shared
    // would make taking a consent back impossible, which is precisely what
    // Art. 7(3) forbids. A roster can
    // shrink under a live share: the account-deletion cascade removes a
    // departing member and leaves the household standing.
    //
    // `toSet()` because a duplicated self row would otherwise re-open the
    // offer; the sibling FriendCategory roster has needed that dedupe
    // (BUT-1663).
    if (own == null && !corrupt && household.memberUserIds.toSet().length < 2) {
      return null;
    }
    return HouseholdAllergenSharingState(
      householdId: householdId,
      isSharing: own != null || corrupt,
      needsRenewal: own != null && !own.showsMemberName,
      allergensUnanswered: own?.allergensUnanswered ?? false,
    );
  } catch (e) {
    // Leaving the row hidden is the honest outcome: we cannot say whether
    // this member is sharing, and a switch drawn in the wrong position would
    // tell them something false about their own health data.
    AppLogger.warning('Could not resolve the allergen-sharing state: $e');
    return null;
  }
}
