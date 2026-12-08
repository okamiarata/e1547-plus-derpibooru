/// Redacts credential values from error text before it reaches
/// the UI or logs. Database constraint errors embed the whole
/// row (headers JSON with tokens/secrets), and HTTP errors can
/// carry Authorization/Cookie values: neither may ever be
/// shown (SoFurry OAuth duplicate-identity error exposed
/// tokens on device, 2026-12-08).
String redactSecrets(String text) {
  String result = text;
  // Bearer tokens.
  result = result.replaceAllMapped(
    RegExp(r'(Bearer\s+)[A-Za-z0-9._\-+/=]+', caseSensitive: false),
    (match) => '${match.group(1)}<redacted>',
  );
  // key: value / key=value / "key":"value" shapes.
  result = result.replaceAllMapped(
    RegExp(
      r'((?:access[_-]?token|refresh[_-]?token|id[_-]?token|'
      r'client[_-]?secret|api[_-]?key|password|passwd|secret|'
      r'token|authorization|cookie|phpseSSID|session)'
      r'["\x27]?\s*[:=]\s*["\x27]?)([^\s"\x27,;}\]]+)',
      caseSensitive: false,
    ),
    (match) => '${match.group(1)}<redacted>',
  );
  // Long opaque values in headers JSON blobs.
  result = result.replaceAllMapped(
    RegExp(r'("(?:x-[a-z\-]+|cookie)"\s*:\s*")[^"]+(")', caseSensitive: false),
    (match) => '${match.group(1)}<redacted>${match.group(2)}',
  );
  return result;
}

/// [redactSecrets] for any error object.
String redactError(Object error) => redactSecrets(error.toString());
