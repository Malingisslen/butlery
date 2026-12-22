// ignore_for_file: subtype_of_sealed_class
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/repositories/firebase/same_rows.dart';

typedef _Json = Map<String, dynamic>;

class _Row extends Fake implements QueryDocumentSnapshot<_Json> {
  _Row(this.id, this._data);

  @override
  final String id;
  final _Json _data;

  @override
  _Json data() => _data;
}

class _Snapshot extends Fake implements QuerySnapshot<_Json> {
  _Snapshot(List<_Row> rows) : docs = rows;

  @override
  final List<QueryDocumentSnapshot<_Json>> docs;
}

_Snapshot _rows(Map<String, _Json> rows) =>
    _Snapshot([for (final e in rows.entries) _Row(e.key, e.value)]);

void main() {
  _Json milk() => {
    'name': 'mjölk',
    'tags': ['kyl'],
  };

  test('same ids and content, compared deeply, are the same rows', () {
    expect(sameRows(_rows({'a': milk()}), _rows({'a': milk()})), isTrue);
  });

  test('a different number of rows differs, in both directions', () {
    final one = _rows({'a': milk()});
    final two = _rows({'a': milk(), 'b': milk()});

    expect(sameRows(one, two), isFalse);
    expect(sameRows(two, one), isFalse);
  });

  test('another id with the same content differs', () {
    expect(sameRows(_rows({'a': milk()}), _rows({'b': milk()})), isFalse);
  });

  test('a changed value inside a nested list differs', () {
    final changed = milk()..['tags'] = ['frys'];

    expect(sameRows(_rows({'a': milk()}), _rows({'a': changed})), isFalse);
  });

  test('the same rows in another order differ', () {
    final ab = _rows({'a': milk(), 'b': milk()});
    final ba = _rows({'b': milk(), 'a': milk()});

    expect(sameRows(ab, ba), isFalse);
  });
}
