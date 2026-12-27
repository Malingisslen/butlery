import 'package:butlery/models/admin/acquisition_tally.dart';

/// How often the app asked whether it understood an allergy or a diet in the
/// week's wish, summed over `analytics/allergyQuestions/daily`.
class AllergyQuestionTally {
  const AllergyQuestionTally({
    required this.asked,
    required this.yes,
    required this.no,
  });

  /// The group `functions/src/analytics/usage-counter.ts` writes to.
  static const String series = 'allergyQuestions';

  final int asked;
  final int yes;
  final int no;

  factory AllergyQuestionTally.fromDays(List<Map<String, dynamic>> days) {
    int sum(String key) => days.fold(0, (total, day) {
      final value = day[key];
      return value is num ? total + value.toInt() : total;
    });
    return AllergyQuestionTally(
      asked: sum('asked'),
      yes: sum('yes'),
      no: sum('no'),
    );
  }

  String get askedLabel => AcquisitionTally.cell(asked);
  String get yesLabel => AcquisitionTally.cell(yes);
  String get noLabel => AcquisitionTally.cell(no);
}
