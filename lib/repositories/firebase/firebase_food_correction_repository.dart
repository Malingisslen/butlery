/// Firebase implementation of [FoodCorrectionRepository] (BUT-2483).
///
/// The documents are admin-read-only in firestore.rules and written only by
/// Cloud Functions; removing one goes through `resolveFoodCorrection`, which
/// checks that the caller is an admin.
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/models/admin/food_correction.dart';
import 'package:butlery/repositories/firebase/base_firebase_repository.dart';
import 'package:butlery/repositories/interfaces/food_correction_repository.dart';

class FirebaseFoodCorrectionRepository
    extends BaseFirebaseRepository<FoodCorrection>
    implements FoodCorrectionRepository {
  FirebaseFoodCorrectionRepository({
    super.firestore,
    required super.authRepository,
    FirebaseFunctions? functions,
  }) : _injectedFunctions = functions;

  final FirebaseFunctions? _injectedFunctions;

  late final FirebaseFunctions _functions =
      _injectedFunctions ??
      FirebaseFunctions.instanceFor(region: 'europe-west1');

  @override
  String get collectionName => FirestoreCollections.foodCorrections;

  @override
  FoodCorrection fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) =>
      FoodCorrection.tryParse(doc.id, doc.data() ?? const {}) ??
      (throw FormatException('Not a food correction: ${doc.id}'));

  @override
  Map<String, dynamic> toFirestore(FoodCorrection entity) =>
      throw UnsupportedError('Only the server writes corrections');

  @override
  String getId(FoodCorrection entity) => entity.id;

  @override
  Future<bool> validateCreatePermission(
    String userId,
    FoodCorrection entity,
  ) async => false;

  @override
  Future<bool> validateReadPermission(
    String userId,
    String resourceId,
    FoodCorrection? entity,
  ) async => userId == requireCurrentUserId();

  @override
  Future<bool> validateUpdatePermission(
    String userId,
    String resourceId,
    FoodCorrection entity,
  ) async => false;

  @override
  Future<bool> validateDeletePermission(
    String userId,
    String resourceId,
  ) async => false;

  @override
  Future<List<FoodCorrection>> fetchQueue() async {
    requireCurrentUserId();
    final snapshot = await collection
        .where(
          'count',
          isGreaterThanOrEqualTo: FoodCorrectionRepository.minCount,
        )
        .orderBy('count', descending: true)
        .limit(FoodCorrectionRepository.maxShown)
        .get();
    return [
      for (final doc in snapshot.docs)
        ?FoodCorrection.tryParse(doc.id, doc.data()),
    ];
  }

  @override
  Future<void> resolve(String id) async {
    requireCurrentUserId();
    await _functions.httpsCallable('resolveFoodCorrection').call<void>({
      'id': id,
    });
  }
}
