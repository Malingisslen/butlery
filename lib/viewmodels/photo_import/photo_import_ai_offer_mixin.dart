import 'package:flutter/foundation.dart';
import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/services/account/consent_service.dart';
import 'package:butlery/viewmodels/import/ai_consent_mixin.dart';
import 'package:butlery/viewmodels/import_base_viewmodel.dart';

/// Why the photo import is offering to let AI read the photo.
enum PhotoAiOfferReason {
  /// The phone could not read a page.
  phoneCouldNotRead,

  /// The phone read the text but no recipe was found in it.
  noRecipeFound,

  /// Handwriting, which only the AI reading handles.
  handwriting,

  /// The person pressed "Saknas något?" under a recipe the phone did find.
  userAsked,

  /// The phone found fewer recipes than the page seems to hold.
  mayHaveMissedRecipes;

  /// The phone already has a recipe from the photo, so the pages it read are
  /// read again by the AI and declining leaves what it found untouched.
  bool get hasPhoneRecipes => this == userAsked || this == mayHaveMissedRecipes;

  /// Pages the phone read are sent too, not only the ones it could not read.
  bool get readsEveryPage => this == noRecipeFound || hasPhoneRecipes;
}

/// The offer to send a photo to the AI reading (consent variant B, Malin
/// 2026-10-31): the phone reads first, and a photo leaves the device only
/// after the person says yes in the offer. Saying yes is the AI-processing
/// consent, recorded through [ConsentService] before anything is sent.
mixin PhotoImportAiOfferMixin on ImportBaseViewModel, AiConsentMixin {
  PhotoAiOfferReason? _aiOffer;
  bool _aiConsentGiven = false;
  bool _missedOfferMade = false;

  /// The offer the view shows, or null when there is none.
  PhotoAiOfferReason? get aiOffer => _aiOffer;

  /// Whether the person had already consented when the offer was made. The
  /// view then leaves out the consent sentence, but still asks before sending.
  bool get aiConsentAlreadyGiven => _aiConsentGiven;

  @protected
  Future<void> offerAi(PhotoAiOfferReason reason) async {
    _aiConsentGiven = await hasAiConsent();
    if (isDisposed) return;
    _aiOffer = reason;
    notifyListeners();
  }

  /// The offer that the page seems to hold more recipes, made at most once per
  /// photo session and never again after the person declined it.
  @protected
  Future<void> offerMissedRecipesOnce() async {
    if (_missedOfferMade || _aiOffer != null) return;
    _missedOfferMade = true;
    await offerAi(PhotoAiOfferReason.mayHaveMissedRecipes);
  }

  /// A new photo session may make the offer again.
  @protected
  void forgetMissedRecipeOffer() => _missedOfferMade = false;

  /// Takes the pending offer away and returns its reason.
  @protected
  PhotoAiOfferReason? takeAiOffer() {
    final reason = _aiOffer;
    _aiOffer = null;
    notifyListeners();
    return reason;
  }

  @protected
  void clearAiOffer() {
    if (_aiOffer == null) return;
    _aiOffer = null;
    notifyListeners();
  }

  /// Records the AI-processing consent when the offer asked for it. An offer
  /// that did not ask records nothing: the consent it relied on may have been
  /// withdrawn on another device, and the server then refuses the reading. On
  /// failure the error is shown and nothing may be sent.
  @protected
  Future<bool> ensureAiConsent() async {
    if (_aiConsentGiven) return true;
    final granted = await recordAiConsent();
    if (!granted) setError(AppLocale.current.photoAiConsentSaveFailed);
    return granted;
  }
}
