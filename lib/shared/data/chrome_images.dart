/// The site-chrome image filter, shared by the feed parser and
/// the wiki reader (Part A kept it private in `feed_parser.dart`;
/// Part C extracts it here so both use the same rule, never two
/// copies that drift).
///
/// An image URL that is site chrome, not content — never a cover
/// candidate and never a wiki article header (see the blacklist
/// in `hidden_files/feed-recommendations-blacklist.md`):
///
/// - MailPoet social icons (`.../social-icons/...`, 32x32) and
///   store badges (`Google_Play_Store_badge`, `App_Store_badge`),
///   by path/filename pattern rather than by exact URL, so a
///   renamed newsletter still matches;
/// - the exact known chrome URLs (Furry Refuge logo, the
///   Telegram pngimg icon, the Discord emblem);
/// - `.svg` placeholder/logo images (a scraped site's
///   `placeholders/thumbnail-lg.svg` and friends).
bool isChromeImageUrl(String url) {
  final String lower = url.toLowerCase();
  if (lower.contains('social-icons')) return true;
  // Language flags and inline icons (Canterlot Comics serves a
  // flag before each translation link): chrome, never a cover,
  // and the reader renders them inline-small.
  if (RegExp(r'/(flags?|icons?|emoji)/').hasMatch(lower) ||
      RegExp(r'/(flag|icon)[-_]').hasMatch(lower)) {
    return true;
  }
  if (lower.contains('google_play_store_badge') ||
      lower.contains('app_store_badge')) {
    return true;
  }
  if (knownChromeImageUrls.contains(url)) return true;
  final Uri? uri = Uri.tryParse(url);
  final String path = (uri?.path ?? url).toLowerCase();
  if (path.endsWith('.svg') &&
      (path.contains('placeholder') || path.contains('logo'))) {
    return true;
  }
  return false;
}

/// Exact chrome image URLs found while checking the recommended
/// feeds (2026-12-05) — the Furry Refuge newsletter logo, the
/// Telegram icon and the Discord emblem. The pattern rules in
/// [isChromeImageUrl] cover the MailPoet icons and the store
/// badges, which repeat under different filenames.
const List<String> knownChromeImageUrls = [
  'https://news.furryrefuge.com/wp-content/uploads/2023/05/FURRY_REFUGE-01_2048x2048.png',
  'https://pngimg.com/uploads/telegram/telegram_PNG36.png',
  'https://logos-world.net/wp-content/uploads/2020/12/Discord-Emblem.png',
];

/// §563: display width for a chrome image in an exported
/// document. Newsletter social icons/badges/logos are
/// served at huge source sizes (the Furry Refuge logo is
/// 2048px) but declared tiny in the HTML; stretching every
/// export image to the page width turned them enormous.
/// Icons/emoji/flags travel at icon size, store badges
/// and the site logo at badge size; content images have
/// no cap (null) and keep the full column width.
double? chromeImageExportWidth(String url) {
  if (!isChromeImageUrl(url)) return null;
  final String lower = url.toLowerCase();
  if (lower.contains('google_play_store_badge') ||
      lower.contains('app_store_badge') ||
      lower.contains('furry_refuge-01')) {
    return 180;
  }
  return 48;
}
