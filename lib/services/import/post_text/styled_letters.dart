/// Turns the styled letters of a post ("𝐈𝐧𝐠𝐫𝐞𝐝𝐢𝐞𝐧𝐬𝐞𝐫", "ＲＥＣＥＰＴ") into plain
/// ones. They are signs of their own in Unicode, so no rule here knows a
/// heading or a food written in them.
abstract final class StyledLetters {
  static final _styled = RegExp(
    r'[\u{1D400}-\u{1D6A3}\u{1D7CE}-\u{1D7FF}\u{FF01}-\u{FF5E}'
    r'\u{2102}\u{210A}-\u{210E}\u{2110}-\u{2112}\u{2115}\u{2119}-\u{211D}'
    r'\u{2124}\u{2128}\u{212C}\u{212D}\u{212F}-\u{2131}\u{2133}\u{2134}]',
    unicode: true,
  );

  static String plain(String text) => text.replaceAllMapped(
    _styled,
    (m) => _plainOf(m[0]!.runes.first) ?? m[0]!,
  );

  static const _alphabet =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz';

  static String? _plainOf(int sign) {
    if (sign >= 0x1D7CE) return '${(sign - 0x1D7CE) % 10}';
    if (sign >= 0x1D400) return _alphabet[(sign - 0x1D400) % 52];
    if (sign >= 0xFF01) return String.fromCharCode(sign - 0xFF01 + 0x21);
    return _olderSigns[sign];
  }

  // The letters that had a sign before the alphabets above were added.
  static const _olderSigns = {
    0x2102: 'C', 0x210A: 'g', 0x210B: 'H', 0x210C: 'H', 0x210D: 'H', //
    0x210E: 'h', 0x2110: 'I', 0x2111: 'I', 0x2112: 'L', 0x2115: 'N',
    0x2119: 'P', 0x211A: 'Q', 0x211B: 'R', 0x211C: 'R', 0x211D: 'R',
    0x2124: 'Z', 0x2128: 'Z', 0x212C: 'B', 0x212D: 'C', 0x212F: 'e',
    0x2130: 'E', 0x2131: 'F', 0x2133: 'M', 0x2134: 'o',
  };
}
