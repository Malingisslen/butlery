import 'package:butlery/services/tagging/words_beside.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  bool silent(String word, {required bool afterMed}) =>
      WordsBeside.sayNothing(word, afterMed: afterMed);

  test('a word for how a food is cut or packed is silent after "i" only', () {
    for (final word in [
      'bitar',
      'småbitar',
      'skivor',
      'kulor',
      'burk',
      'mix',
    ]) {
      expect(silent(word, afterMed: false), isTrue, reason: word);
      expect(silent(word, afterMed: true), isFalse, reason: word);
      expect(WordsBeside.leavesOpen(word), isTrue, reason: word);
    }
  });

  test('so is what the food lies in', () {
    for (final word in ['pannan', 'gryta', 'såsen']) {
      expect(silent(word, afterMed: false), isTrue, reason: word);
      expect(silent(word, afterMed: true), isFalse, reason: word);
      expect(WordsBeside.leavesOpen(word), isFalse, reason: word);
    }
  });

  test('tools, amounts and qualities are silent after "med" as well', () {
    for (final word in ['kniv', 'fetthalten', 'rumstemperatur', 'lake', 'x']) {
      expect(silent(word, afterMed: true), isTrue, reason: word);
      expect(WordsBeside.leavesOpen(word), isFalse, reason: word);
    }
  });

  test('a food never is', () {
    for (final word in [
      'ål',
      'ost',
      'ostskivor',
      'lökringar',
      'fett',
      'zhoug',
    ]) {
      expect(silent(word, afterMed: false), isFalse, reason: word);
      expect(silent(word, afterMed: true), isFalse, reason: word);
    }
  });
}
