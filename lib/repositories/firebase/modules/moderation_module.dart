import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/repositories/firestore_repository.dart';
import 'package:butlery/repositories/firebase/firebase_pages.dart';
import 'package:butlery/models/social/content_report.dart';
import 'package:butlery/models/social/report_evidence.dart';

class ModerationModule {
  ModerationModule(this._firestore);
  final FirestoreRepository _firestore;
  Stream<bool> admin(String userId) => _firestore
      .collection('admins')
      .doc(userId)
      .snapshots()
      .map((snap) => snap.exists);
  Stream<List<ContentReport>> watchOpenReports() {
    return FirebasePages.watch(
      _firestore
          .collection(FirestoreCollections.reports)
          .where('status', whereIn: ['new', 'in_review', 'actioned'])
          .orderBy('createdAt', descending: true),
    ).map(
      (rows) => rows
          .map(ContentReport.fromFirestore)
          .whereType<ContentReport>()
          .toList(),
    );
  }

  Future<ReportEvidence?> evidence(String reportId) async {
    final snap = await _firestore
        .collection(FirestoreCollections.reportEvidence)
        .doc(reportId)
        .get();
    return ReportEvidence.fromFirestore(snap);
  }

  Stream<List<ReportEvidence>> watchFrozenEvidence() {
    return _firestore
        .collection(FirestoreCollections.reportEvidence)
        .where(
          'frozen.until',
          isGreaterThan: Timestamp.fromMillisecondsSinceEpoch(0),
        )
        .orderBy('frozen.until')
        .limit(100)
        .snapshots()
        .map(
          (snap) => snap.docs
              .map(ReportEvidence.fromFirestore)
              .whereType<ReportEvidence>()
              .toList(),
        );
  }

  Future<bool> isMinor(String userId) async {
    final snap = await _firestore
        .collection(FirestoreCollections.users)
        .doc(userId)
        .get();
    return snap.data()?['isMinor'] == true;
  }

  Future<void> setStatus(
    String id,
    String status, {
    String? motivation,
    bool removeAction = false,
  }) => _firestore.collection(FirestoreCollections.reports).doc(id).update({
    'status': status,
    'motivation': ?motivation,
    if (removeAction) 'moderatorAction': FieldValue.delete(),
  });
}
