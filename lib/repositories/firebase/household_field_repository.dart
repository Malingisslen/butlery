import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/models/household.dart';
import 'package:butlery/repositories/firebase/base_firebase_repository.dart';

/// For a repository that owns one field of `households/{hid}`: members read
/// and update, nobody creates or deletes. `firestore.rules` decides which
/// members may write the field.
abstract class HouseholdFieldRepository
    extends BaseFirebaseRepository<Household> {
  HouseholdFieldRepository({
    super.firestore,
    required super.authRepository,
    super.auditRepository,
  });

  @override
  String get collectionName => FirestoreCollections.households;

  @override
  Household fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) =>
      Household.fromMap(doc.id, doc.data() ?? const {});

  @override
  Map<String, dynamic> toFirestore(Household entity) => entity.toFirestore();

  @override
  String getId(Household entity) => entity.id;

  @override
  Future<bool> validateCreatePermission(
    String userId,
    Household entity,
  ) async => false;

  @override
  Future<bool> validateReadPermission(
    String userId,
    String resourceId,
    Household? entity,
  ) async => entity?.isMember(userId) ?? false;

  @override
  Future<bool> validateUpdatePermission(
    String userId,
    String resourceId,
    Household entity,
  ) async => entity.isMember(userId);

  @override
  Future<bool> validateDeletePermission(
    String userId,
    String resourceId,
  ) async => false;
}
