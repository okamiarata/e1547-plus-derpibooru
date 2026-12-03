import 'dart:convert';

/// One named line of a price quote — a service/add-on or a
/// material — with its own cost. JSON-encoded inside
/// `StudioQuote` (`services` / `materials` columns).
class QuoteLine {
  const QuoteLine({this.label = '', this.amount = 0});

  factory QuoteLine.fromJson(Map<String, dynamic> json) => QuoteLine(
    label: json['label'] as String? ?? '',
    amount: (json['amount'] as num?)?.toDouble() ?? 0,
  );

  final String label;

  final double amount;

  Map<String, dynamic> toJson() => {'label': label, 'amount': amount};

  QuoteLine copyWith({String? label, double? amount}) =>
      QuoteLine(label: label ?? this.label, amount: amount ?? this.amount);
}

/// One saved price calculation — the price calculator's estimate
/// for a request or a project.
///
/// [kind] is `'request'` or `'project'`: a request quote attaches
/// its [total] as the work's price, a project quote as the
/// project's budget. [currency] is a plain editable label
/// (default `'USD'`) — not a converter, amounts are never
/// converted. [rushType] is `'flat'` (a fixed amount) or
/// `'percent'` (a percentage of the subtotal).
///
/// Stored locally in the app's Drift database
/// (`studio_quotes_table`, raw SQL — no generated table code; see
/// StudioRepository). [workId] is null for a standalone quote.
class StudioQuote {
  StudioQuote({
    this.id,
    this.workId,
    this.kind = 'request',
    this.currency = 'USD',
    this.baseLabel = '',
    this.baseAmount = 0,
    this.services = const [],
    this.materials = const [],
    this.rushType = 'flat',
    this.rushValue = 0,
    this.shipping = 0,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) : createdAt = createdAt ?? _epoch,
       updatedAt = updatedAt ?? _epoch;

  /// Builds a quote from a `studio_quotes_table` row
  /// (`QueryRow.data`).
  factory StudioQuote.fromRow(Map<String, Object?> row) {
    DateTime parseDate(Object? value) {
      if (value is String && value.isNotEmpty) {
        return DateTime.tryParse(value) ?? _epoch;
      }
      return _epoch;
    }

    List<QuoteLine> lines(Object? value) {
      if (value is String && value.isNotEmpty) {
        try {
          final Object? decoded = jsonDecode(value);
          if (decoded is List) {
            return decoded
                .whereType<Map<String, dynamic>>()
                .map(QuoteLine.fromJson)
                .toList();
          }
        } on FormatException {
          return [];
        }
      }
      return [];
    }

    return StudioQuote(
      id: row['id'] as int?,
      workId: row['work_id'] as int?,
      kind: row['kind'] as String? ?? 'request',
      currency: row['currency'] as String? ?? 'USD',
      baseLabel: row['base_label'] as String? ?? '',
      baseAmount: (row['base_amount'] as num?)?.toDouble() ?? 0,
      services: lines(row['services']),
      materials: lines(row['materials']),
      rushType: row['rush_type'] as String? ?? 'flat',
      rushValue: (row['rush_value'] as num?)?.toDouble() ?? 0,
      shipping: (row['shipping'] as num?)?.toDouble() ?? 0,
      createdAt: parseDate(row['created_at']),
      updatedAt: parseDate(row['updated_at']),
    );
  }

  factory StudioQuote.fromJson(Map<String, dynamic> json) =>
      StudioQuote.fromRow(json);

  static final DateTime _epoch = DateTime.fromMillisecondsSinceEpoch(0);

  final int? id;

  final int? workId;

  /// `'request'` or `'project'`.
  final String kind;

  /// Plain currency label (default `'USD'`); never converted.
  final String currency;

  final String baseLabel;

  final double baseAmount;

  final List<QuoteLine> services;

  final List<QuoteLine> materials;

  /// `'flat'` or `'percent'`.
  final String rushType;

  final double rushValue;

  final double shipping;

  final DateTime createdAt;

  final DateTime updatedAt;

  /// True when this quote is a project's budget estimate.
  bool get isProject => kind == 'project';

  /// Base + services + materials, before rush and shipping.
  double get subtotal =>
      baseAmount +
      services.fold(0.0, (sum, line) => sum + line.amount) +
      materials.fold(0.0, (sum, line) => sum + line.amount);

  /// The rush/urgent fee: the flat amount, or [rushValue] percent
  /// of the subtotal.
  double get rushAmount =>
      rushType == 'percent' ? subtotal * rushValue / 100 : rushValue;

  /// Base + services + materials + rush + shipping.
  double get total => subtotal + rushAmount + shipping;

  Map<String, dynamic> toJson() => {
    'id': id,
    'work_id': workId,
    'kind': kind,
    'currency': currency,
    'base_label': baseLabel,
    'base_amount': baseAmount,
    'services': jsonEncode(services.map((line) => line.toJson()).toList()),
    'materials': jsonEncode(materials.map((line) => line.toJson()).toList()),
    'rush_type': rushType,
    'rush_value': rushValue,
    'shipping': shipping,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  StudioQuote copyWith({
    int? id,
    int? workId,
    String? kind,
    String? currency,
    String? baseLabel,
    double? baseAmount,
    List<QuoteLine>? services,
    List<QuoteLine>? materials,
    String? rushType,
    double? rushValue,
    double? shipping,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => StudioQuote(
    id: id ?? this.id,
    workId: workId ?? this.workId,
    kind: kind ?? this.kind,
    currency: currency ?? this.currency,
    baseLabel: baseLabel ?? this.baseLabel,
    baseAmount: baseAmount ?? this.baseAmount,
    services: services ?? this.services,
    materials: materials ?? this.materials,
    rushType: rushType ?? this.rushType,
    rushValue: rushValue ?? this.rushValue,
    shipping: shipping ?? this.shipping,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}

/// Formats an amount with its currency label — `USD 12.50`.
/// The currency is a label only; nothing is converted.
String formatAmount(double amount, String currency) {
  final String label = currency.trim().isEmpty ? 'USD' : currency.trim();
  return '$label ${amount.toStringAsFixed(2)}';
}
