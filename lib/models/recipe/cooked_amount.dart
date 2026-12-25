/// How much of a recipe was cooked.
library;

import 'package:flutter/foundation.dart';

import 'package:butlery/models/recipe/batch_size.dart';

@immutable
class CookedAmount {
  const CookedAmount({this.portions, this.batch = BatchSize.one});

  /// Null, zero or below means the recipe's own count.
  final int? portions;

  /// Counts only for a recipe without portions.
  final BatchSize batch;

  @override
  bool operator ==(Object other) =>
      other is CookedAmount &&
      other.portions == portions &&
      other.batch == batch;

  @override
  int get hashCode => Object.hash(portions, batch);

  @override
  String toString() => 'CookedAmount($portions portions, ${batch.name})';
}
