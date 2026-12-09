// lib/views/recipe_detail/handlers/cooked_finish_flow.dart

import 'package:flutter/widgets.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/viewmodels/recipe_detail_viewmodel.dart';
import 'package:butlery/views/family/who_is_eating_sheet.dart';
import 'package:butlery/views/recipe_detail/handlers/recipe_management_handler.dart';

typedef WhoPicker =
    Future<WhoAteResult?> Function(BuildContext context, String recipeTitle);
typedef PantryOffer =
    Future<void> Function(BuildContext context, Recipe recipe, int? portions);

/// What "Klart" in cooking mode does once cooking mode has closed: ask who
/// ate, record the cook, offer the pantry, and last show a snackbar whose
/// Ångra takes back the cook record only.
class CookedFinishFlow {
  CookedFinishFlow._();

  /// [pickWho] and [offerPantry] default to the production sheet and pantry
  /// offer; they exist so the order of steps can be proven without the
  /// household and pantry services.
  static Future<void> run(
    BuildContext context,
    RecipeDetailViewModel viewModel,
    int? portions, {
    WhoPicker? pickWho,
    PantryOffer? offerPantry,
  }) async {
    if (!context.mounted) return;

    if (viewModel.wasCookedToday) {
      SnackBarUtils.showInfo(context, context.l10n.recipeAlreadyCookedToday);
      return;
    }

    // A picker that cannot load the household must not lose the cook.
    WhoAteResult? who;
    try {
      who = await (pickWho ?? _defaultPicker)(context, viewModel.recipe.title);
    } catch (e, st) {
      AppLogger.error('Vilka åt? failed, recording without diners: $e\n$st');
    }
    if (!context.mounted) return;

    try {
      // A dismissed sheet still records: the cook happened, only the diners
      // are unknown. Never fall back to the whole household.
      final recorded = await viewModel.markAsCooked(
        attendeeMemberIds: who?.attendeeMemberIds ?? const [],
      );
      if (!context.mounted) return;
      if (!recorded) {
        SnackBarUtils.showInfo(context, context.l10n.recipeAlreadyCookedToday);
        return;
      }

      // The pantry offer is a route and routes clear snackbars, so the
      // snackbar with Ångra has to come after it.
      await (offerPantry ?? RecipeManagementHandler.offerCookedPantry)(
        context,
        viewModel.recipe,
        portions,
      );
      if (!context.mounted) return;
      _showRecorded(context, viewModel);
    } catch (e, st) {
      AppLogger.error('Klart flow failed: $e\n$st');
      if (!context.mounted) return;
      SnackBarUtils.showFailure(
        context,
        what: context.l10n.recipeCouldNotMarkAsCooked,
      );
    }
  }

  static Future<WhoAteResult?> _defaultPicker(
    BuildContext context,
    String recipeTitle,
  ) => showWhoIsEatingSheet(context, recipeTitle: recipeTitle);

  static void _showRecorded(
    BuildContext context,
    RecipeDetailViewModel viewModel,
  ) {
    // Offline the record is queued locally; say so instead of implying it
    // reached the server. That notice carries no Ångra.
    if (SnackBarUtils.showPendingSyncIfOffline(context)) return;
    if (viewModel.cookUndoToken == null) {
      SnackBarUtils.showSuccess(context, context.l10n.recipeMarkedAsCooked);
      return;
    }
    // The manager does not guard a second undo, so a repeat tap is ignored
    // while the first is in flight.
    var undoing = false;
    final failedMessage = context.l10n.recipeCookUndoFailed;
    SnackBarUtils.showUndo(
      context,
      context.l10n.recipeMarkedAsCooked,
      onUndo: () async {
        if (undoing) return;
        undoing = true;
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
      },
    );
  }
}
