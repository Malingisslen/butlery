import 'package:collection/collection.dart';
import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/recipe_suggestion_changes.dart';
import 'package:butlery/services/realtime/realtime_types.dart';
import 'package:butlery/services/recipe_suggestion_content.dart';
import 'package:butlery/services/recipe_suggestion_lines.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/views/realtime/conflict_field_label.dart';
import 'package:butlery/widgets/common/diff_field_row.dart';
import 'package:butlery/widgets/common/section_heading.dart';
import 'package:butlery/widgets/image/image_config.dart';
import 'package:butlery/widgets/image/simple_image_widget.dart';

/// One changed field: the recipe as it is now, and then what is suggested.
class SuggestionFieldRow extends StatelessWidget {
  const SuggestionFieldRow({super.key, required this.field});

  final ConflictFieldDiff field;

  static const _lists = {'ingredients', 'instructions'};

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    if (field.fieldKey == RecipeSuggestionChanges.photo) {
      return _photos(context);
    }
    final isList = _lists.contains(field.fieldKey);
    final (now, suggested) = isList
        ? changedLines(
            _linesOf(field, suggested: false),
            _linesOf(field, suggested: true),
            removed: l10n.recipeSuggestionLineRemoved,
            headingRemoved: l10n.recipeSuggestionHeadingRemoved,
          )
        : (field.remoteText, field.localText);
    final isEmptied = field.localText.orEmpty().isEmpty;
    return DiffFieldRow(
      title: switch (field.fieldKey) {
        'instructions' => l10n.recipeMethodHeading,
        RecipeSuggestionChanges.source => l10n.recipeSuggestionSource,
        RecipeSuggestionContent.tagsField => l10n.recipeTags,
        final key => conflictFieldLabel(l10n, key),
      },
      // At most one side of a changed field is empty.
      emptyText: switch (field.fieldKey) {
        RecipeSuggestionChanges.source => l10n.recipeSuggestionNoSource,
        _ when isEmptied => l10n.recipeSuggestionRemoved,
        // The recipe has other rows; only these are new.
        _ when isList && field.remoteText.orEmpty().isNotEmpty =>
          l10n.recipeSuggestionNotThere,
        _ => l10n.conflictDiffEmptyValue,
      },
      versions: [
        DiffVersion(
          name: l10n.recipeSuggestionCurrentLabel,
          text: now,
          marker: Theme.of(context).colorScheme.onSurface,
        ),
        DiffVersion(
          name: l10n.recipeSuggestionSuggestedLabel,
          text: suggested,
          marker: context.modeColors.textAccent,
        ),
      ],
    );
  }

  static List<SuggestionLine> _linesOf(
    ConflictFieldDiff field, {
    required bool suggested,
  }) {
    if (field is SuggestionLinesDiff) {
      return suggested ? field.suggested : field.now;
    }
    final text = (suggested ? field.localText : field.remoteText).orEmpty();
    return [
      for (final line in text.split('\n'))
        if (line.trim().isNotEmpty) (heading: '', text: line),
    ];
  }

  /// The lines of a list that are not in the other version, under their
  /// headings. What goes with nothing in its place is said by [removed] and
  /// [headingRemoved] after the suggested ones. Both lists whole when lines
  /// that stay change order, which the differing ones alone would not show.
  static (String, String) changedLines(
    List<SuggestionLine> now,
    List<SuggestionLine> suggested, {
    required String Function(String line) removed,
    required String Function(String heading) headingRemoved,
  }) {
    final (kept: staysNow, only: gone) = _split(now, suggested);
    final (kept: staysThen, only: fresh) = _split(suggested, now);
    final isReordered = !const ListEquality<SuggestionLine>().equals(
      staysNow,
      staysThen,
    );

    // A line that only changes heading is its own replacement.
    final replacements = [...fresh];
    final lostHeadings = <String>{};
    final rewritten = <SuggestionLine>[];
    for (final line in gone) {
      final same = replacements.indexWhere((r) => r.text == line.text);
      if (same < 0) {
        rewritten.add(line);
      } else if (replacements.removeAt(same).heading.isEmpty) {
        lostHeadings.add(line.heading);
      }
    }
    final words = [for (final r in replacements) r.text];
    return (
      SuggestionLinesDiff.textOf(isReordered ? now : gone),
      [
        if (isReordered || fresh.isNotEmpty)
          SuggestionLinesDiff.textOf(isReordered ? suggested : fresh),
        for (final heading in lostHeadings) headingRemoved(heading),
        for (final line in rewritten)
          if (!_takeReplacement(line.text, words)) removed(line.text),
      ].join('\n'),
    );
  }

  static ({List<SuggestionLine> kept, List<SuggestionLine> only}) _split(
    List<SuggestionLine> lines,
    List<SuggestionLine> other,
  ) {
    final left = [...other];
    final kept = <SuggestionLine>[];
    final only = <SuggestionLine>[];
    for (final line in lines) {
      (left.remove(line) ? kept : only).add(line);
    }
    return (kept: kept, only: only);
  }

  /// Takes the line of [among] that reads as [line] rewritten: the two share
  /// at least half the words of the shorter one. "mjölk" is in "havremjölk".
  static bool _takeReplacement(String line, List<String> among) {
    var best = -1;
    var bestShare = 0.5;
    for (var i = 0; i < among.length; i++) {
      final share = _shared(_words(line), _words(among[i]));
      if (best < 0 ? share >= bestShare : share > bestShare) {
        best = i;
        bestShare = share;
      }
    }
    if (best < 0) return false;
    among.removeAt(best);
    return true;
  }

  static double _shared(List<String> a, List<String> b) {
    final (short, long) = a.length <= b.length ? (a, b) : (b, a);
    if (short.isEmpty) return 0;
    final met = short.where(
      (w) => long.any((o) => o.contains(w) || w.contains(o)),
    );
    return met.length / short.length;
  }

  static List<String> _words(String line) => [
    for (final m in RegExp(r'\p{L}{3,}', unicode: true).allMatches(line))
      m.group(0)!.toLowerCase(),
  ];

  Widget _photos(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeading(l10n.commonImage),
        const SizedBox(height: AppDimensions.space8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _photo(
                context,
                l10n.recipeSuggestionCurrentLabel,
                l10n.a11yRecipeSuggestionPhotoNow,
                field.remoteText,
              ),
            ),
            const SizedBox(width: AppDimensions.space12),
            Expanded(
              child: _photo(
                context,
                l10n.recipeSuggestionSuggestedLabel,
                l10n.a11yRecipeSuggestionPhotoNew,
                field.localText,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _photo(
    BuildContext context,
    String name,
    String semanticLabel,
    String? url,
  ) {
    final secondary = AppTextStyles.labelMediumBold.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(name, style: secondary),
        const SizedBox(height: AppDimensions.space4),
        if (url == null || url.isEmpty)
          Text(context.l10n.recipeSuggestionNoPhoto, style: secondary)
        else
          Semantics(
            image: true,
            label: semanticLabel,
            child: AspectRatio(
              aspectRatio: 4 / 3,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppDimensions.radiusCard),
                child: SimpleImageWidget(
                  imageUrl: url,
                  config: ImageConfig.thumbnail(),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
