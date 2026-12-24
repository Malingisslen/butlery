import 'package:flutter/material.dart';

import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/router/photo_part_route.dart';
import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/import/gap_text_reader.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/photo_import_viewmodel.dart';
import 'package:butlery/viewmodels/recipe_form/missing_part_matcher.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';

/// The two ends of reading a missing part from a photo: the recipe form opens
/// the photo screen, and the photo screen hands its answer back.
abstract final class PhotoPartHandback {
  /// Opens the photo screen for [args]; null when the user left without an
  /// answer.
  static Future<PhotoPartOutcome?> open(
    BuildContext context,
    PhotoPartRouteArgs args,
  ) async {
    // No type argument: the route is deferred, and a typed `pushNamed<T>`
    // against it fails on the type at runtime.
    final result = await Navigator.pushNamed(
      context,
      Routes.photoImport,
      arguments: args,
    );
    return result is PhotoPartOutcome ? result : null;
  }

  /// Opens the photo screen to read [gap]; null when the user left without an
  /// answer.
  static Future<PhotoGapOutcome?> openForGap(
    BuildContext context,
    ImportGap gap,
  ) async {
    final result = await Navigator.pushNamed(
      context,
      Routes.photoImport,
      arguments: PhotoGapRouteArgs(gap),
    );
    return result is PhotoGapOutcome ? result : null;
  }

  /// Hands a gap's reading back, asking which recipe when the picture held
  /// several.
  static Future<void> finishGap(
    BuildContext context,
    PhotoImportViewModel viewModel,
    String part,
  ) async {
    final recipes = viewModel.parsedRecipes;
    var chosen = recipes.length == 1 ? recipes.first : null;
    if (recipes.length > 1) {
      chosen = await _choose(
        context,
        context.l10n.importGapPhotoWhich(part),
        recipes,
      );
      if (chosen == null) return;
    }
    if (!context.mounted) return;
    Navigator.pop(
      context,
      PhotoGapRead(recipe: chosen, text: viewModel.ocrText),
    );
  }

  static void writeInGap(BuildContext context) =>
      Navigator.pop(context, const PhotoGapWriteIn());

  /// Hands the page's recipe back. A page with several recipes gives the one
  /// named like the part, and asks when no title settles it; cancelling the
  /// question leaves the photo screen open.
  static Future<void> finish(
    BuildContext context,
    PhotoImportViewModel viewModel,
    PhotoPartRouteArgs args,
  ) async {
    final recipes = viewModel.parsedRecipes;
    if (recipes.isEmpty) {
      writeIn(context);
      return;
    }
    var chosen = recipes.length == 1 ? recipes.first : null;
    if (chosen == null) {
      final named = MissingPartMatcher.candidates(
        EmbeddedPart(
          heading: args.name,
          sourceTitle: args.name,
          status: EmbeddedPartStatus.missing,
        ),
        recipes,
      );
      chosen = named.length == 1
          ? named.first
          : await _choose(
              context,
              context.l10n.missingPartPhotoWhich(args.name),
              named.isEmpty ? recipes : named,
            );
    }
    if (chosen == null || !context.mounted) return;
    Navigator.pop(context, PhotoPartRead(chosen));
  }

  static void writeIn(BuildContext context) =>
      Navigator.pop(context, const PhotoPartWriteIn());

  static Future<Recipe?> _choose(
    BuildContext context,
    String question,
    List<Recipe> recipes,
  ) {
    return showButlerySheet<Recipe>(
      context: context,
      builder: (sheetContext) {
        final cs = Theme.of(sheetContext).colorScheme;
        return Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppDimensions.space16,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  question,
                  style: AppTextStyles.sectionHeader.copyWith(
                    color: cs.onSurface,
                  ),
                ),
                const SizedBox(height: AppDimensions.space8),
                ButlerySheetCard(
                  margin: false,
                  rows: [
                    for (var i = 0; i < recipes.length; i++)
                      ButleryItemRow(
                        key: ValueKey('photo_part_choice_$i'),
                        padded: false,
                        title: recipes[i].title,
                        showChevron: true,
                        onTap: () => Navigator.pop(sheetContext, recipes[i]),
                      ),
                  ],
                ),
                Center(
                  child: ButleryTextButton(
                    key: const ValueKey('photo_part_choice_cancel'),
                    label: sheetContext.l10n.commonCancel,
                    onPressed: () => Navigator.pop(sheetContext),
                  ),
                ),
                const SizedBox(height: AppDimensions.space8),
              ],
            ),
          ),
        );
      },
    );
  }
}
