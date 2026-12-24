import 'package:butlery/services/import/post_text/post_food_words.dart';
import 'package:butlery/services/import/post_text/post_junk_words.dart';
import 'package:butlery/services/import/post_text/post_lines.dart';

/// Finds the rows under a post that only hand over a link.
abstract final class PostLinkRows {
  /// The rows that hand over a link ("Stekpanna: https://…") and the heading
  /// or the plea over them ("Min köksutrustning:"). A row that names a food
  /// stays, also when the food is said elsewhere, and so does a step.
  static Set<int> of(
    List<String> lines, {
    required bool Function(String) isStep,
  }) {
    bool handsOver(String label) =>
        !PostLines.opensWithAmount.hasMatch(label) &&
        !isStep(label) &&
        (_container.hasMatch(label) ||
            PostFoodWords.foodsIn(label).every(PostJunkWords.tool.hasMatch));
    final rows = {
      for (var i = 0; i < lines.length; i++)
        if (_link.hasMatch(lines[i]) &&
            handsOver(lines[i].replaceAll(_link, ' ')))
          i,
    };
    for (final i in rows.toList()) {
      final above = i == 0 ? '' : lines[i - 1].trim();
      if (lines[i].trim().replaceFirst(_link, '').isEmpty &&
          _pointsAtLink.hasMatch(above) &&
          handsOver(above)) {
        rows.add(i - 1);
      }
    }
    var below = false;
    for (var i = lines.length - 1; i >= 0; i--) {
      final line = lines[i].trim();
      if (line.isEmpty) continue;
      if (rows.contains(i)) {
        below = true;
        continue;
      }
      if (below &&
          line.endsWith(':') &&
          !line.contains(_digit) &&
          !PostLines.isHeading(line) &&
          handsOver(line)) {
        rows.add(i);
      }
      below = false;
    }
    return rows;
  }

  // Only words that ask for a click: any other row may be a food no list here
  // knows.
  static final _pointsAtLink = RegExp(
    r'^[^\p{L}\p{N}]*(?:missa\s+inte|kolla\s+(?:in|även|också)|se\s+(?:även|också)|'
    r'titta\s+(?:även|också)|läs\s+mer|hitta\s+(?:mer|fler)|'
    r"don['’]t\s+miss|check\s+out|watch\s+(?:next|also|more))(?!\p{L})",
    caseSensitive: false,
    unicode: true,
  );

  // "Plastflaska med olja i": what is sold is the bottle.
  static final _container = RegExp(
    r'^[^\p{L}\p{N}]*\p{L}*(?:flaska|kanna|spruta)\s+med\s+(?:olja|vatten)\s+i[^\p{L}\p{N}]*$',
    caseSensitive: false,
    unicode: true,
  );

  static final _link = RegExp(r'https?://\S+|www\.\S+', caseSensitive: false);

  static final _digit = RegExp(r'\p{N}', unicode: true);
}
