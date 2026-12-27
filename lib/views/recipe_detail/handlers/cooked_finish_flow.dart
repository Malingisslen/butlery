// lib/views/recipe_detail/handlers/cooked_finish_flow.dart

import 'dart:async';

import 'package:flutter/widgets.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/guest_needs.dart';
import 'package:butlery/models/recipe/cooked_amount.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/cook_snap_service.dart';
import 'package:butlery/viewmodels/cook_snap_viewmodel.dart';
import 'package:butlery/viewmodels/family/family_rating_entry_viewmodel.dart';
import 'package:butlery/viewmodels/recipe_detail_viewmodel.dart';
import 'package:butlery/views/family/who_is_eating_sheet.dart';
import 'package:butlery/views/recipe_detail/cook_details_sheet.dart';
import 'package:butlery/views/recipe_detail/handlers/recipe_management_handler.dart';
import 'package:butlery/widgets/common/layout/detail_pane.dart';

typedef WhoPicker =
    Future<WhoAteResult?> Function(BuildContext context, String recipeTitle);
typedef CookDetailsPicker =
    Future<CookDetails?> Function(
      BuildContext context,
      Recipe recipe,
      FamilyRatingEntryViewModel? diners,
    );
typedef DinersFactory =
    FamilyRatingEntryViewModel Function(String recipeId, List<String> ids);
typedef SnapAdder =
    Future<CookSnapAddOutcome> Function(Recipe recipe, CookDetails details);
typedef PantryOffer =
    Future<void> Function(
      BuildContext context,
      Recipe recipe,
      CookedAmount amount,
    );

/// How a [CookedFinishFlow.run] ended: [undoWindowClosed] completes when Ångra
/// can no longer be used. It is a field of a record because an async function
/// would wait for a returned future instead of handing it over.
typedef CookedFlowEnd = ({Future<void> undoWindowClosed});

enum _AfterCookProblem { details, photo }

/// What finishing a cook does, from cooking mode's "Klart", the "Lagat idag"
/// chip, Hem and Lagade recept: ask who ate, record the cook, show the one "Hur blev det?"
/// sheet, offer the pantry, and last show a snackbar whose Ångra takes back
/// the cook record only.
class CookedFinishFlow {
  CookedFinishFlow._();

  /// Cooks [recipe], as the week's dish with [variants] when it is one (null
  /// when the week did not open it), from a
  /// list that has no recipe page behind it, in [portions] when the week
  /// cooks it for more than one evening: opens
  /// cooking mode and, after "Klart", runs [run]. [onCooksChanged] is called
  /// when the cook is recorded and again if Ångra takes it back. The other
  /// ways on from cooking mode (a recipe without steps offers "Skriv stegen"
  /// and "Till inköpslistan") live on the recipe page, so they open it. The
  /// household week's mark lands on its own time, so [onCooksChanged] is
  /// called once more when it has.
  static Future<void> cook(
    BuildContext context,
    Recipe recipe, {
    List<EntryVariant>? variants = const [],
    int? portions,
    GuestNeeds? guestNeeds,
    VoidCallback? onCooksChanged,
  }) async {
    final navigator = Navigator.of(
      context,
      rootNavigator: DetailPane.isInside(context),
    );
    final exit = await navigator.pushNamed<Object?>(
      Routes.cookingMode,
      arguments: {
        'recipe': recipe,
        'weekVariants': ?variants,
        'presentServings': ?portions,
        'guestNeeds': ?guestNeeds,
      },
    );
    if (exit == null || !context.mounted) return;
    if (exit is! CookedAmount) {
      // A page opened without the week finds the guests' needs itself.
      final plain =
          variants == null ||
          (variants.isEmpty && portions == null && guestNeeds == null);
      await navigator.pushNamed<Object?>(
        Routes.recipeDetail,
        arguments: plain
            ? recipe
            : {
                'recipe': recipe,
                'weekVariants': variants,
                'cookedPortions': ?portions,
                'guestNeeds': ?guestNeeds,
              },
      );
      return;
    }
    final viewModel = RecipeDetailViewModel(
      recipe: recipe,
      logView: false,
      weekVariants: variants,
    );
    void cooksChanged() {
      onCooksChanged?.call();
      unawaited(
        viewModel.weekMarkChange.then((marked) {
          if (marked) onCooksChanged?.call();
        }),
      );
    }

    try {
      final end = await run(context, viewModel, exit);
      final recorded = viewModel.cookUndoToken != null;
      if (recorded) cooksChanged();
      await end.undoWindowClosed;
      if (recorded && viewModel.cookUndoToken == null) cooksChanged();
    } finally {
      viewModel.dispose();
    }
  }

  /// [cookedWith] is the choices cooking mode opened with, where the page may
  /// have followed its dish to others since.
  ///
  /// The remaining parameters default to the production sheets and services;
  /// they exist so the order of steps can be proven without the household,
  /// pantry and photo services.
  ///
  /// A caller that owns [viewModel] disposes it once
  /// [CookedFlowEnd.undoWindowClosed] completes (the snackbar closed and a
  /// started undo finished).
  static Future<CookedFlowEnd> run(
    BuildContext context,
    RecipeDetailViewModel viewModel,
    CookedAmount amount, {
    List<EntryVariant>? cookedWith,
    WhoPicker? pickWho,
    PantryOffer? offerPantry,
    CookDetailsPicker? showDetails,
    DinersFactory? makeDiners,
    SnapAdder? addSnap,
  }) async {
    if (!context.mounted) return _end(_done);

    if (viewModel.wasCookedToday) {
      SnackBarUtils.showInfo(context, context.l10n.recipeAlreadyCookedToday);
      return _end(_done);
    }

    // A picker that cannot load the household must not lose the cook.
    WhoAteResult? who;
    try {
      who = await (pickWho ?? _defaultPicker)(context, viewModel.recipe.title);
    } catch (e, st) {
      AppLogger.error('Vilka åt? failed, recording without diners: $e\n$st');
    }
    if (!context.mounted) return _end(_done);

    try {
      // A dismissed sheet still records: the cook happened, only the diners
      // are unknown. Never fall back to the whole household.
      final recorded = await viewModel.markAsCooked(
        attendeeMemberIds: who?.attendeeMemberIds ?? const [],
      );
      if (!context.mounted) return _end(_done);
      if (!recorded) {
        SnackBarUtils.showInfo(context, context.l10n.recipeAlreadyCookedToday);
        return _end(_done);
      }

      final problem = await _afterCookSheet(
        context,
        viewModel,
        who,
        showDetails: showDetails,
        makeDiners: makeDiners,
        addSnap: addSnap,
      );
      if (!context.mounted) return _end(_done);

      // The pantry offer is a route and routes clear snackbars, so the
      // snackbar with Ångra has to come after it.
      if (offerPantry != null) {
        await offerPantry(context, viewModel.recipe, amount);
      } else {
        await RecipeManagementHandler.offerCookedPantry(
          context,
          viewModel.recipe,
          amount,
          variants: cookedWith ?? viewModel.weekVariants ?? const [],
        );
      }
      if (!context.mounted) return _end(_done);
      // The recorded cook stands either way. A failure message takes the
      // snackbar's place because snackbars replace each other.
      if (problem != null) {
        SnackBarUtils.showFailure(
          context,
          what: problem == _AfterCookProblem.photo
              ? context.l10n.cookSnapErrorUpload
              : context.l10n.cookDetailsSaveFailed,
        );
        return _end(_done);
      }
      return _showRecorded(context, viewModel);
    } catch (e, st) {
      AppLogger.error('Klart flow failed: $e\n$st');
      if (!context.mounted) return _end(_done);
      SnackBarUtils.showFailure(
        context,
        what: context.l10n.recipeCouldNotMarkAsCooked,
      );
    }
    return _end(_done);
  }

  /// Shows the sheet and saves what it returns: ratings, then the note, then
  /// the photo. Returns the message for what could not be saved, or null.
  /// Nothing here may throw: the cook is already recorded.
  static Future<_AfterCookProblem?> _afterCookSheet(
    BuildContext context,
    RecipeDetailViewModel viewModel,
    WhoAteResult? who, {
    CookDetailsPicker? showDetails,
    DinersFactory? makeDiners,
    SnapAdder? addSnap,
  }) async {
    final recipe = viewModel.recipe;
    FamilyRatingEntryViewModel? diners;
    try {
      final ids = who?.attendeeMemberIds ?? const <String>[];
      if (ids.isNotEmpty) {
        diners = (makeDiners ?? _defaultDiners)(recipe.id, ids);
        await diners.load();
        // A roster that did not load leaves the single rating row instead.
        if (diners.error != null || diners.present.isEmpty) {
          diners.dispose();
          diners = null;
        }
      }
      if (!context.mounted) return null;

      final details = showDetails != null
          ? await showDetails(context, recipe, diners)
          : await showCookDetailsSheet(
              context,
              recipe: recipe,
              diners: diners,
              photoOnlyMe: viewModel.cookPhotoOnlyMe,
            );
      if (details == null || details.isEmpty) return null;

      var saved = true;
      if (diners != null && details.starsByMember.isNotEmpty) {
        saved = await diners.save();
      }
      if (details.rating != null || details.note != null) {
        final ok = await viewModel.saveCookDetails(
          rating: details.rating,
          note: details.note,
        );
        saved = saved && ok;
      }

      var photoSaved = true;
      if (details.photoSource != null) {
        final outcome = await (addSnap ?? _defaultAddSnap)(recipe, details);
        photoSaved = outcome != CookSnapAddOutcome.notAdded;
        if (outcome == CookSnapAddOutcome.queuedOffline && context.mounted) {
          SnackBarUtils.showInfo(context, context.l10n.cookSnapQueuedOffline);
        }
      }

      if (!saved) return _AfterCookProblem.details;
      if (!photoSaved) return _AfterCookProblem.photo;
      return null;
    } catch (e, st) {
      AppLogger.error('After-cook sheet failed: $e\n$st');
      return _AfterCookProblem.details;
    } finally {
      diners?.dispose();
    }
  }

  static FamilyRatingEntryViewModel _defaultDiners(
    String recipeId,
    List<String> ids,
  ) => FamilyRatingEntryViewModel(recipeId: recipeId, presentMemberIds: ids);

  static Future<CookSnapAddOutcome> _defaultAddSnap(
    Recipe recipe,
    CookDetails details,
  ) async {
    final snaps = CookSnapViewModel(
      service: ServiceLocator.get<CookSnapService>(),
      recipeId: recipe.id,
      recipeAuthorId: recipe.createdBy.orEmpty(),
      recipeName: recipe.core.title,
    );
    try {
      return await snaps.addSnap(
        source: details.photoSource!,
        visibility: details.visibility,
      );
    } finally {
      snaps.dispose();
    }
  }

  static Future<WhoAteResult?> _defaultPicker(
    BuildContext context,
    String recipeTitle,
  ) => showWhoIsEatingSheet(context, recipeTitle: recipeTitle);

  static CookedFlowEnd _end(Future<void> closed) => (undoWindowClosed: closed);

  static final Future<void> _done = Future<void>.value();

  static CookedFlowEnd _showRecorded(
    BuildContext context,
    RecipeDetailViewModel viewModel,
  ) {
    // Offline the record is queued locally; say so instead of implying it
    // reached the server. That notice carries no Ångra.
    if (SnackBarUtils.showPendingSyncIfOffline(context)) return _end(_done);
    if (viewModel.cookUndoToken == null) {
      SnackBarUtils.showSuccess(context, context.l10n.recipeMarkedAsCooked);
      return _end(_done);
    }
    // The manager does not guard a second undo, so a repeat tap is ignored
    // while the first is in flight.
    var undoing = false;
    Future<void> undoRun = _done;
    final failedMessage = context.l10n.recipeCookUndoFailed;
    final controller = SnackBarUtils.showUndo(
      context,
      context.l10n.recipeMarkedAsCooked,
      onUndo: () {
        if (undoing) return;
        undoing = true;
        undoRun = () async {
          try {
            final undone = await viewModel.undoMarkAsCooked();
            if (!undone && context.mounted) {
              SnackBarUtils.showFailure(context, what: failedMessage);
            }
          } catch (e, st) {
            AppLogger.error('Ångra of Klart failed: $e\n$st');
            if (context.mounted) {
              SnackBarUtils.showFailure(context, what: failedMessage);
            }
          }
        }();
      },
    );
    if (controller == null) return _end(_done);
    // The undo starts after the snackbar has begun to close, so the closing is
    // awaited first and the undo that may have started is awaited second.
    return _end(controller.closed.then((_) => undoRun));
  }
}
