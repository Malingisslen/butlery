// lib/widgets/realtime/conflict_opener.dart
//
// What "Se" does on a recipe conflict, shared by every surface that offers it
// (the conflict banner and the recipe page's waiting sheet) so the two never
// resolve a conflict differently.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/recipe_suggestion.dart';
import 'package:butlery/services/realtime/realtime_types.dart';
import 'package:butlery/services/realtime_sync_service.dart';
import 'package:butlery/services/recipe_suggestion_service.dart';
import 'package:butlery/views/realtime/conflict_diff_view.dart';
import 'package:butlery/views/realtime/recipe_suggestion_view.dart';

class ConflictOpener {
  const ConflictOpener._();

  /// Opens the suggester's own suggestion [suggestionId] on [recipeId], as the
  /// conflict banner's "Se ditt förslag" does. Found by id in the suggester's
  /// own list; a suggestion that is no longer kept says so.
  static Future<void> openMine(
    BuildContext context, {
    required String recipeId,
    required String suggestionId,
  }) async {
    final svc = ServiceLocator.tryGet<RecipeSuggestionService>();
    if (svc == null) return;
    RecipeSuggestion? found;
    try {
      final mine = await svc.watchMine(recipeId).first;
      found = mine.where((s) => s.id == suggestionId).firstOrNull;
    } catch (e) {
      AppLogger.error('Could not read the suggestion', e);
    }
    if (!context.mounted) return;
    if (found == null) {
      SnackBarUtils.showFailure(
        context,
        what: context.l10n.recipeSuggestionLoadFailed,
      );
      return;
    }
    await RecipeSuggestionView.show(context, found, asOwner: false);
  }

  /// Opens the suggestion when the edit was kept as one (P5-U27b), otherwise
  /// the two-column choice. [onResolved] runs once the notice for [event] is
  /// settled: a choice was made, or the service no longer holds the queued
  /// notice.
  static void open(
    BuildContext context,
    ConflictEvent event, {
    required VoidCallback onResolved,
  }) {
    final suggestionId = event.suggestionId;
    if (suggestionId != null) {
      openMine(
        context,
        recipeId: event.docId,
        suggestionId: suggestionId,
      );
      return;
    }
    unawaited(
      ConflictDiffView.show(context, event).then((exit) {
        if (!context.mounted) return;
        if (exit == ConflictDiffExit.keptMine ||
            exit == ConflictDiffExit.usedTheirs) {
          onResolved();
          return;
        }
        // A choice made there clears the service's notice; then this one goes.
        if (event.origin != ConflictOrigin.queue) return;
        final svc = ServiceLocator.tryGet<RealtimeSyncService>();
        if (svc != null && svc.pendingQueuedConflict(event.docId) == null) {
          onResolved();
        }
      }),
    );
  }
}
