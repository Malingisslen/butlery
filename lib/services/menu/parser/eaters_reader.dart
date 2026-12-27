/// Reads every party and eater count of a wish, in the order its readers must
/// run (BUT-2767). Pure: no I/O.
library;

import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/parser/eater_count_extractor.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/party_reader.dart';
import 'package:butlery/services/menu/parser/sentence_ends.dart';

typedef _Eaters = ({
  String left,
  List<EaterCountPin> pins,
  List<TraceEntry> understood,
});

/// Reads who eats out of [text], which has lost the full stops of [typed],
/// into [pins] and gives back what is left of it.
///
/// Only who eats is read with the sentences apart. What is given back is
/// always what the whole wish, read as one run of words, leaves: every dish,
/// allergy and diet is read from it, so where a sentence ends can change none
/// of them.
String readEaters(
  String text,
  String typed,
  Lexicon lexicon,
  List<EaterCountPin> pins,
  List<TraceEntry> understood, {
  required bool readsParties,
}) {
  _Eaters read(String marked) {
    final pins = <EaterCountPin>[];
    final understood = <TraceEntry>[];
    var left = marked;
    if (readsParties) left = extractParties(left, lexicon, pins, understood);
    left = extractEaterCounts(left, lexicon, pins, understood);
    left = extractSpokenCounts(left, lexicon, pins, understood);
    return (left: left, pins: pins, understood: understood);
  }

  final whole = read(text);
  final decimals = withDecimalPoints(text, typed);
  final sentences = withSentenceEnds(text, typed);
  var eaters = decimals == text ? whole : read(decimals);
  if (sentences != decimals) {
    final bySentence = read(sentences);
    if (_saysMore(bySentence.pins, eaters.pins)) eaters = bySentence;
  }
  pins.addAll(eaters.pins);
  understood.addAll(eaters.understood);
  return whole.left;
}

/// Whether [pins] say something else than [than] and miss no number of it, as
/// they would where a line is broken inside "8\npersoner".
bool _saysMore(List<EaterCountPin> pins, List<EaterCountPin> than) {
  final said = {for (final pin in pins) _said(pin)};
  final before = {for (final pin in than) _said(pin)};
  if (said.length == before.length && said.containsAll(before)) return false;
  bool isAnsweredFor(EaterCountPin b) => pins.any(
    (p) =>
        p.weekdayIndex == b.weekdayIndex &&
        p.mealType == b.mealType &&
        (b.count == null || p.count != null) &&
        (!b.isParty || p.isParty),
  );
  // "Gäster på lördag, 4 st. Fisk på fredag": as one run the four go to
  // Friday and the party has no number. They may go back to the party.
  bool wentToItsParty(EaterCountPin b) =>
      !b.isParty &&
      than.any(
        (party) =>
            party.isParty &&
            party.count == null &&
            pins.any(
              (p) =>
                  p.isParty &&
                  p.weekdayIndex == party.weekdayIndex &&
                  p.count == b.count,
            ),
      );
  return than.every((b) => isAnsweredFor(b) || wentToItsParty(b));
}

(int, String, int?, bool, bool) _said(EaterCountPin pin) => (
  pin.weekdayIndex,
  pin.mealType,
  pin.count,
  pin.isParty,
  pin.besideHousehold,
);
