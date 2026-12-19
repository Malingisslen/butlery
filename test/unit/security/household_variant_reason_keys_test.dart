// H-56/H-57: a choice row on a household week may only name its reason with
// an allergen or diet key (`_householdVariantRowOk` in firestore.rules), so a
// key added to the tagging configs without the rule would make every week
// save holding it fail with permission-denied.
import 'dart:io';

import 'package:butlery/services/tagging/config/allergen_config.dart';
import 'package:butlery/services/tagging/config/dietary_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'the household week reasonKey pattern equals the allergen and diet keys',
    () {
      final rules = File('firestore.rules').readAsStringSync();
      final fn = RegExp(
        r'function _householdVariantRowOk\(r\) \{([\s\S]*?)\n    \}',
      ).firstMatch(rules);
      expect(fn, isNotNull, reason: '_householdVariantRowOk is gone');
      final pattern = RegExp(
        r"r\.get\('reasonKey', ''\)\.matches\('\^\(([^)]*)\)\$'\)",
      ).firstMatch(fn!.group(1)!);
      expect(pattern, isNotNull, reason: 'the reasonKey pattern is gone');

      final inRules = pattern!.group(1)!.split('|').toSet();
      final configured = {
        ...AllergenConfig.all.map((a) => a.key),
        ...DietaryConfig.allKeys,
      };
      expect(inRules, configured);
    },
  );
}
