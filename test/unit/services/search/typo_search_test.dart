import 'package:butlery/services/search/typo_search.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const names = ['Anna Lindqvist', 'Johan Berg', 'Åsa Holm', 'Annika Ek'];

  List<String> find(String query) => TypoSearch.filter<String>(
    names,
    query,
    exact: (n) => n.toLowerCase().contains(query.toLowerCase()),
    texts: (n) => [n],
  );

  test('a query spelled right gets the plain hits and nothing near', () {
    expect(find('ann'), ['Anna Lindqvist', 'Annika Ek']);
    expect(find(''), names);
  });

  test('a neighbour key, a swap, a dropped and a doubled letter', () {
    expect(find('Johsn'), ['Johan Berg']);
    expect(find('Jhoan'), ['Johan Berg']);
    expect(find('Lindqist'), ['Anna Lindqvist']);
    expect(find('Bergg'), ['Johan Berg']);
  });

  test('the first letter may be the key beside it, but no other letter', () {
    expect(find('Hohan'), ['Johan Berg']);
    expect(find('Rohan'), isEmpty);
  });

  test('every word has to be met', () {
    expect(find('anna lindqvsit'), ['Anna Lindqvist']);
    expect(find('anna zzzzz'), isEmpty);
  });

  test('short words and unrelated words find nothing', () {
    expect(find('abc'), isEmpty);
    expect(find('Gustavsson'), isEmpty);
  });

  test('a no or a -fri word is never guessed at', () {
    const foods = ['Sojafärs', 'Uran'];
    for (final query in ['sojafri', 'utan']) {
      expect(TypoSearch.nearest(foods, query, (f) => [f]), isEmpty);
    }
  });

  test('å typed as a finds the name', () {
    expect(find('asa'), ['Åsa Holm']);
  });
}
