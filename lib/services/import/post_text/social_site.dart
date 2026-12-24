import 'package:butlery/core/extensions/default_value_extensions.dart';

/// The sites whose posts often do not hold the recipe itself (BUT-2484). A
/// YouTube video has its own page for that.
enum SocialSite {
  instagram('Instagram', ['instagram.com', 'instagr.am']),
  tiktok('TikTok', ['tiktok.com']),
  facebook('Facebook', ['facebook.com', 'fb.com', 'fb.watch']);

  const SocialSite(this.label, this._domains);

  /// The site's own name, which is not translated.
  final String label;
  final List<String> _domains;

  /// The site [link] is on, or null. A link without its scheme counts.
  static SocialSite? of(String? link) {
    final text = (link?.trim()).orEmpty();
    if (text.isEmpty || text.contains(RegExp(r'\s'))) return null;
    final uri = Uri.tryParse(text.contains('://') ? text : 'https://$text');
    final host = (uri?.host.toLowerCase()).orEmpty();
    for (final site in values) {
      for (final domain in site._domains) {
        if (host == domain || host.endsWith('.$domain')) return site;
      }
    }
    return null;
  }
}
