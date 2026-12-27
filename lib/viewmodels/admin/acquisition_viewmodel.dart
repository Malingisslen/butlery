import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/admin/acquisition_tally.dart';
import 'package:butlery/models/admin/allergy_question_tally.dart';
import 'package:butlery/repositories/daily_snapshot_repository.dart';
import 'package:butlery/viewmodels/base_viewmodel.dart';

/// Admin channel tab: the last 30 days of `analytics/acquisition/daily` and of
/// the allergy question's count. One read per day and series on load and on
/// refresh, nothing on a timer.
class AcquisitionViewModel extends BaseViewModel {
  static const int windowDays = 30;

  final DailySnapshotRepository _repository;
  AcquisitionTally? _tally;
  AllergyQuestionTally? _allergyQuestions;

  AcquisitionViewModel({DailySnapshotRepository? repository})
    : _repository = repository ?? ServiceLocator.get<DailySnapshotRepository>();

  AcquisitionTally? get tally => _tally;

  /// Null when the count could not be read.
  AllergyQuestionTally? get allergyQuestions => _allergyQuestions;

  Future<void> load() async {
    await executeAsyncVoid(
      () async {
        final days = await _repository.getRecent(
          'acquisition',
          days: windowDays,
        );
        _allergyQuestions = await _loadAllergyQuestions();
        _tally = AcquisitionTally.fromDays(days);
      },
      errorPrefix: AppLocale.current.adminAcquisitionLoadFailed,
    );
  }

  /// A failure here must not take the channel table with it. The repository
  /// has logged it.
  Future<AllergyQuestionTally?> _loadAllergyQuestions() async {
    try {
      return AllergyQuestionTally.fromDays(
        await _repository.getRecent(
          AllergyQuestionTally.series,
          days: windowDays,
        ),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> refresh() => load();
}
