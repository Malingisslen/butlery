import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/services/search/recipe_search_matcher.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/common/layout/tinted_note.dart';
import 'package:flutter/material.dart';

/// Says above a list of recipes what the search did to find any: which word it
/// corrected and which it left out. Without it the list would look like the
/// answer to all that was typed. Nothing when the recipes meet all of it.
class SearchNoteRow extends StatelessWidget {
  const SearchNoteRow(this.query, {super.key});

  final String query;

  /// More words than this are a sentence, and naming them all says less.
  static const _mostNamed = 2;

  @override
  Widget build(BuildContext context) {
    final note = RecipeSearchMatcher.noteFor(query);
    if (note == null) return const SizedBox.shrink();
    final l10n = context.l10n;
    final skipped = note.skipped;
    final text = [
      if (note.corrected.isNotEmpty)
        l10n.searchNoteCorrected(note.corrected.join(', ')),
      if (skipped.isNotEmpty)
        skipped.length > _mostNamed
            ? l10n.searchNoteClosest
            : l10n.searchNoteSkipped(skipped.join(', ')),
    ].join(' ');
    if (text.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppDimensions.space16,
        vertical: AppDimensions.space8,
      ),
      child: Semantics(
        liveRegion: true,
        child: TintedNote(
          child: Text(text, style: TintedNote.textStyle(context)),
        ),
      ),
    );
  }
}
