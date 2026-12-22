import 'package:butlery/models/recipe/recipe_line_limits.dart';

/// [text] cut to what the description field saves: after the last whole
/// sentence that fits, or else after the last whole word.
String clipDescription(String text) {
  const max = RecipeLineLimits.description;
  if (text.length <= max) return text;
  // One past the limit, so a sentence that ends exactly on it is still seen.
  final head = text.substring(0, max + 1);
  final sentence = RegExp(r'[.!?](?=\s)').allMatches(head).lastOrNull;
  if (sentence != null && sentence.end > max ~/ 2) {
    return head.substring(0, sentence.end);
  }
  final room = head.substring(0, max);
  final space = room.lastIndexOf(RegExp(r'\s'));
  return '${room.substring(0, space > 0 ? space : max - 1).trimRight()}…';
}
