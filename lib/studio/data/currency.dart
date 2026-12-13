/// The currencies a template, request or material price can be
/// priced in (round 24, D3/E).
///
/// Only the ISO code is stored in the database; the symbol is
/// display-only. Several currencies share the `$` symbol, so the
/// UI always shows symbol + code (e.g. `$ 45.00 MXN`) — the code
/// is what disambiguates them. Amounts are never converted: a
/// price in one currency stays in that currency (see
/// `StudioQuote.totalsByCurrency` for how mixed currencies are
/// totalled).
enum StudioCurrency {
  mxn('MXN', r'$'),
  usd('USD', r'$'),
  cop('COP', r'$'),
  eur('EUR', '€'),
  gbp('GBP', '£'),
  brl('BRL', r'R$'),
  ars('ARS', r'$'),
  clp('CLP', r'$'),
  pen('PEN', 'S/'),
  jpy('JPY', '¥'),
  cad('CAD', r'$'),
  aud('AUD', r'$'),
  cny('CNY', '¥');

  const StudioCurrency(this.code, this.symbol);

  final String code;

  final String symbol;

  /// `symbol + code`, e.g. `$ MXN` — the label shown next to a
  /// currency picker.
  String get displayLabel => '$symbol $code';

  static StudioCurrency fromCode(String? code) =>
      StudioCurrency.values.firstWhere(
        (currency) => currency.code == code,
        orElse: () => StudioCurrency.usd,
      );

  /// The code stored on a row, or `null` when the row predates
  /// the currency columns (schema v16): those rows read as USD,
  /// the currency templates and quotes used before (see
  /// `StudioTemplate.fromRow` / `StudioWork.fromRow`).
  static StudioCurrency? fromStoredCode(String? code) =>
      code == null || code.isEmpty ? null : fromCode(code);
}

/// Formats an amount with its currency's symbol and ISO code —
/// `$ 45.00 MXN`. The currency is a label only; nothing is
/// converted. An unknown or empty code falls back to USD.
String formatCurrencyAmount(double amount, String? code) {
  final StudioCurrency currency = StudioCurrency.fromCode(code);
  return '${currency.symbol} ${amount.toStringAsFixed(2)} ${currency.code}';
}
