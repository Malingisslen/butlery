import 'package:butlery/services/import/recipe_web_search.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// Reads the page a browser inside the app holds.
class PageMarkup {
  const PageMarkup._();

  static String _script({required bool whenParsed}) =>
      '''
(function () {
  if ($whenParsed && document.readyState === 'loading') return null;
  var html = document.documentElement.outerHTML;
  return typeof html !== 'string' ||
      html.length > ${RecipeWebSearch.maxPageLength}
    ? null
    : [location.href, html];
})()''';

  /// The markup and the address the page itself gives, or null when there is
  /// none to take: an empty page, or one over the size limit. [whenParsed]
  /// also answers null while the markup is still coming in.
  static Future<({String address, String html})?> read(
    InAppWebViewController controller, {
    bool whenParsed = false,
  }) async {
    final answer = await controller.evaluateJavascript(
      source: _script(whenParsed: whenParsed),
    );
    if (answer is! List || answer.length != 2) return null;
    final [address, html] = answer;
    if (address is! String || html is! String || html.isEmpty) return null;
    return (address: address, html: html);
  }

  /// The address the page now standing gives.
  static Future<Uri?> addressOf(InAppWebViewController controller) async {
    final answer = await controller.evaluateJavascript(source: 'location.href');
    return answer is String ? Uri.tryParse(answer) : null;
  }
}
