/// Registry for reading a page through the app's hidden WebView
/// (a real browser) when plain HTTP is walled off (403/bot
/// check) — the FurAffinity fallback pattern, shared with
/// db.fursuit.me and Reddit as their last-try transport.
///
/// The data layer cannot import the WebView executor (it lives
/// with the post layer / widget tree), so the host widget
/// registers the reader here.
typedef WebsiteDocumentReader =
    Future<String> Function({required String host, required String url});

WebsiteDocumentReader? websiteDocumentReader;
