/// Cleans an imported description/synopsis (EPUB metadata,
/// fanfic sources, wiki imports) to plain readable text:
/// HTML tags/entities/BBCode never reach the Card.
String cleanImportedDescription(String? input) {
  if (input == null) return '';
  String text = input.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  text = text.replaceAll(
    RegExp(
      r'<(script|style)[^>]*>.*?</\1>',
      caseSensitive: false,
      dotAll: true,
    ),
    ' ',
  );
  text = text.replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n');
  text = text.replaceAll(
    RegExp(r'</(p|div|li|h[1-6]|blockquote|tr)>', caseSensitive: false),
    '\n\n',
  );
  text = text.replaceAll(RegExp(r'<li[^>]*>', caseSensitive: false), '• ');
  text = text.replaceAll(RegExp(r'<[^>]+>'), ' ');
  const Map<String, String> entities = {
    '&amp;': '&',
    '&lt;': '<',
    '&gt;': '>',
    '&quot;': '"',
    '&#39;': "'",
    '&apos;': "'",
    '&nbsp;': ' ',
    '&hellip;': '…',
    '&mdash;': '—',
    '&ndash;': '–',
    '&lsquo;': '‘',
    '&rsquo;': '’',
    '&ldquo;': '“',
    '&rdquo;': '”',
  };
  entities.forEach((from, to) => text = text.replaceAll(from, to));
  text = text.replaceAllMapped(RegExp(r'&#(\d+);'), (match) {
    final int? code = int.tryParse(match.group(1)!);
    return code == null ? '' : String.fromCharCode(code);
  });
  text = text.replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (match) {
    final int? code = int.tryParse(match.group(1)!, radix: 16);
    return code == null ? '' : String.fromCharCode(code);
  });
  // BBCode (Fimfiction).
  text = text.replaceAllMapped(
    RegExp(r'\[url=[^\]]*\](.*?)\[/url\]', dotAll: true),
    (match) => match.group(1) ?? '',
  );
  text = text.replaceAll(RegExp(r'\[/?[a-zA-Z][^\]]*\]'), '');
  text = text
      .split('\n')
      .map((line) => line.replaceAll(RegExp(r'[ \t]+'), ' ').trim())
      .join('\n');
  text = text.replaceAll(RegExp(r'\n{3,}'), '\n\n');
  return text.trim();
}
