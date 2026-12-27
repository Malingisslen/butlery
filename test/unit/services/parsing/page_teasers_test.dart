import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/services/parsing/recipe_page_content.dart';

const _recipe =
    '<h1>Linsgryta</h1><h3>Ingredienser</h3><ul><li>2 dl linser</li></ul>'
    '<h3>Gör så här</h3><p>Koka linserna.</p>';

String _html(String around) {
  final page =
      '<html><head><title>Linsgryta - Matbloggen</title></head>'
      '<body><div><div>$_recipe</div>$around</div></body></html>';
  return readRecipePage(page).html ?? page;
}

String _card(String headline, {String href = '/nyhet', String below = ''}) =>
    '<article><a href="$href"><h3>$headline</h3></a>$below</article>';

void main() {
  test('cards that lead to other articles go, with their date', () {
    final html = _html(
      _card('Ny skatt väcker ilska i norr', below: '<p>08 dec. 2026</p>') +
          _card('Så rik måste du vara', below: '<p>07 dec. 2026</p>'),
    );

    expect(html, contains('2 dl linser'));
    for (final gone in ['skatt', 'rik', 'dec.']) {
      expect(html, isNot(contains(gone)));
    }
  });

  test('a headline that counts things goes, and the heading over them', () {
    final html = _html(
      '<section><h2>Relaterat</h2><ul>'
      '<li>${_card('5 oväntade saker du kan göra med olivolja')}</li>'
      '<li>${_card('8 problem du kan lösa med citron')}</li></ul></section>',
    );

    for (final gone in ['olivolja', 'citron', 'Relaterat']) {
      expect(html, isNot(contains(gone)));
    }
  });

  test('a card with a short name goes among many', () {
    final html = _html(
      _card('Ny skatt väcker ilska i norr') * 3 + _card('Pistagebitar'),
    );

    expect(html, isNot(contains('Pistagebitar')));
  });

  test('headlines that are links go', () {
    final html = _html(
      '<h3><a href="/a">Veckans fråga: var äter du lunch?</a></h3>'
      '<h3><a href="/b">Viner till en mustig gryta</a></h3>',
    );

    expect(html, isNot(contains('Veckans fråga')));
    expect(html, isNot(contains('Viner')));
  });

  test('food without an amount stays in a box under a linked heading', () {
    const box =
        '<div><h3><a href="/t">Goda tillbehör att servera med</a></h3>'
        '<p>Jordnötter</p><p>Räkor</p></div>';
    final html = _html(box + _card('Ny skatt väcker ilska i norr') * 2);

    expect(html, contains('Jordnötter'));
    expect(html, contains('Räkor'));
    expect(html, isNot(contains('skatt')));
  });

  test('the post alone is freed of them too', () {
    final post = recipePostHtml(
      '<html><head><title>Linsgryta</title></head><body>'
      '<div class="entry-content">$_recipe'
      '${_card('Ny skatt väcker ilska i norr') * 2}</div></body></html>',
    );

    expect(post, contains('2 dl linser'));
    expect(post, isNot(contains('skatt')));
  });

  for (final (what, around) in [
    ('one card alone', _card('Så gör du egen currypasta')),
    (
      'a card with rows',
      _card(
            'Så gör du egen currypasta',
            below: '<ul><li>2 dl grädde</li></ul>',
          ) *
          2,
    ),
    (
      'a heading that links down the page',
      _card('Så gör du egen currypasta', href: '#pasta') * 2,
    ),
    (
      'a linked part over a list of food',
      '<h3><a href="/s">Egen currypasta med lime och chili</a></h3>'
          '<ul><li>lime</li></ul>${_card('Ny skatt väcker ilska i norr') * 2}',
    ),
    (
      'a linked part over bare food',
      '<h3><a href="/s">Egen currypasta med lime och chili</a></h3>'
          '<p>Räkor</p>${_card('Ny skatt väcker ilska i norr') * 2}',
    ),
    (
      'a card with one measured row',
      _card(
            'Så gör du egen currypasta',
            below: '<p>2 dl grädde från Arla Köket</p>',
          ) *
          2,
    ),
    ('an amount', _card('2 dl röd currypasta på burk') * 2),
    ('a short linked name', _card('Egen currypasta') * 2),
  ]) {
    test('$what stays', () {
      expect(_html(around), contains('currypasta'));
    });
  }
}
