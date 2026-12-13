import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/studio/data/studio_task.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

/// §305 (Okami 2026-12-13): importing conventions/events
/// from furryguides.com into Tasks / Events.
///
/// The public calendar page (`/conventions`, guest read,
/// no session or cookies) lists every convention with an
/// ISO date range, venue and ticket prices — structured
/// as JSON-LD `Event` entries and rendered as an Events
/// list (name / When / Where / prices). Both shapes are
/// parsed; nothing is saved until the user picks events
/// in the import dialog, and re-importing dedupes by
/// [FurryGuidesEvent.externalUid] through the same
/// `importCalendarTasks` path as .ics imports. Every
/// imported event keeps its FurryGuides link as source.
const String furryGuidesConventionsUrl = 'https://furryguides.com/conventions';

class FurryGuidesException implements Exception {
  const FurryGuidesException(this.message);
  final String message;
  @override
  String toString() => message;
}

class FurryGuidesEvent {
  const FurryGuidesEvent({
    required this.name,
    required this.start,
    this.end,
    this.location = '',
    this.url = '',
    this.prices = const [],
  });

  final String name;
  final DateTime start;
  final DateTime? end;
  final String location;
  final String url;
  final List<String> prices;

  /// Stable dedupe id: the guide slug when the URL has
  /// one, else name + start date.
  String get externalUid {
    final Uri? uri = Uri.tryParse(url);
    final String slug = uri == null || uri.pathSegments.isEmpty
        ? ''
        : uri.pathSegments.last;
    final String day =
        '${start.year}-${start.month.toString().padLeft(2, '0')}-'
        '${start.day.toString().padLeft(2, '0')}';
    return 'furryguides:${slug.isEmpty ? name.toLowerCase() : slug}:$day';
  }

  bool get isUpcoming {
    final DateTime today = DateTime.now();
    final DateTime last = end ?? start;
    return !DateTime(
      last.year,
      last.month,
      last.day,
    ).isBefore(DateTime(today.year, today.month, today.day));
  }

  /// The Tasks / Events row: a Convention event due on
  /// the start day (the table keeps one date; the full
  /// range, prices and source live in the notes/link).
  StudioTask toStudioTask() {
    String day(DateTime d) =>
        '${d.year}-${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
    return StudioTask(
      title: name,
      kind: StudioTaskKind.event,
      eventType: StudioEventType.convention,
      dueDate: DateTime(start.year, start.month, start.day),
      location: location,
      notes: [
        if (end != null && day(end!) != day(start))
          'Runs ${day(start)} to ${day(end!)}.',
        if (prices.isNotEmpty) 'Tickets: ${prices.join(' · ')}',
        'Source: FurryGuides${url.isEmpty ? '' : ' — $url'}',
      ].join('\n'),
      linkedItems: [
        if (url.isNotEmpty)
          StudioTaskLink(kind: 'link', ref: url, title: 'FurryGuides'),
      ],
      externalUid: externalUid,
    );
  }
}

String _text(Object? value) => value?.toString().trim() ?? '';

DateTime? _date(Object? value) {
  final String text = _text(value);
  if (text.isEmpty) return null;
  return DateTime.tryParse(text);
}

String _locationText(Object? location) {
  if (location is String) return location.trim();
  if (location is Map) {
    final String name = _text(location['name']);
    final Object? address = location['address'];
    final String addressText = address is Map
        ? [
            _text(address['streetAddress']),
            _text(address['addressLocality']),
            _text(address['addressRegion']),
            _text(address['postalCode']),
            _text(address['addressCountry']),
          ].where((part) => part.isNotEmpty).join(', ')
        : _text(address);
    return [name, addressText].where((part) => part.isNotEmpty).join(', ');
  }
  return '';
}

List<String> _prices(Object? offers) {
  final List<Object?> list = offers is List
      ? offers
      : offers == null
      ? const []
      : [offers];
  return [
    for (final Object? offer in list)
      if (offer is Map && _text(offer['price']).isNotEmpty)
        [
          _text(offer['name']),
          '${_text(offer['price'])} ${_text(offer['priceCurrency'])}'.trim(),
        ].where((part) => part.isNotEmpty).join(': '),
  ];
}

FurryGuidesEvent? _eventFromJsonLd(Map<dynamic, dynamic> entry) {
  final String name = _text(entry['name']);
  final DateTime? start = _date(entry['startDate']);
  if (name.isEmpty || start == null) return null;
  return FurryGuidesEvent(
    name: name,
    start: start,
    end: _date(entry['endDate']),
    location: _locationText(entry['location']),
    url: _text(entry['url']),
    prices: _prices(entry['offers']),
  );
}

void _collectJsonLdEvents(Object? node, List<FurryGuidesEvent> out) {
  if (node is Map) {
    final Object? type = node['@type'];
    final bool isEvent =
        type == 'Event' || (type is List && type.contains('Event'));
    if (isEvent) {
      final FurryGuidesEvent? event = _eventFromJsonLd(node);
      if (event != null) out.add(event);
    }
    for (final Object? value in node.values) {
      _collectJsonLdEvents(value, out);
    }
  } else if (node is List) {
    for (final Object? value in node) {
      _collectJsonLdEvents(value, out);
    }
  }
}

/// Fallback shape: the rendered Events list — an `h3`
/// name followed by When/Where/price list items, exactly
/// as the calendar page serves it.
List<FurryGuidesEvent> _eventsFromRenderedList(dom.Document doc) {
  final List<FurryGuidesEvent> events = [];
  final RegExp whenPattern = RegExp(
    r'When:\s*(\d{4}-\d{2}-\d{2})(?:\s+to\s+(\d{4}-\d{2}-\d{2}))?',
  );
  for (final dom.Element heading in doc.querySelectorAll('h3')) {
    final String name = heading.text.trim();
    if (name.isEmpty) continue;
    // Sibling block until the next heading.
    final StringBuffer block = StringBuffer();
    String url = '';
    dom.Element? sibling = heading.nextElementSibling;
    while (sibling != null && sibling.localName != 'h3') {
      block.writeln(sibling.text.trim());
      final dom.Element? anchor = sibling.querySelector('a[href]');
      if (url.isEmpty && anchor != null) {
        url = anchor.attributes['href'] ?? '';
      }
      sibling = sibling.nextElementSibling;
    }
    final RegExpMatch? when = whenPattern.firstMatch(block.toString());
    if (when == null) continue;
    final DateTime? start = DateTime.tryParse(when.group(1)!);
    if (start == null) continue;
    String location = '';
    final List<String> prices = [];
    for (final String line in block.toString().split('\n')) {
      final String trimmed = line.trim().replaceFirst(RegExp(r'^[-•]\s*'), '');
      if (trimmed.startsWith('Where:')) {
        location = trimmed.substring('Where:'.length).trim();
      } else if (RegExp(r':\s*[\d.,]+\s*[A-Z]{3}\b').hasMatch(trimmed) &&
          !trimmed.startsWith('When:')) {
        prices.add(trimmed);
      }
    }
    if (url.startsWith('/')) url = 'https://furryguides.com$url';
    events.add(
      FurryGuidesEvent(
        name: name,
        start: start,
        end: when.group(2) == null ? null : DateTime.tryParse(when.group(2)!),
        location: location,
        url: url,
        prices: prices,
      ),
    );
  }
  return events;
}

/// Parses the calendar page HTML into events, deduped by
/// external uid and sorted by start date. Pure and
/// fixture-testable.
List<FurryGuidesEvent> parseFurryGuidesEvents(String html) {
  final dom.Document doc = html_parser.parse(html);
  final List<FurryGuidesEvent> events = [];
  for (final dom.Element script in doc.querySelectorAll(
    'script[type="application/ld+json"]',
  )) {
    try {
      _collectJsonLdEvents(jsonDecode(script.text), events);
    } on FormatException {
      // A broken JSON-LD block never blocks the fallback.
    }
  }
  if (events.isEmpty) events.addAll(_eventsFromRenderedList(doc));
  final Set<String> seen = {};
  final List<FurryGuidesEvent> deduped = [
    for (final FurryGuidesEvent event in events)
      if (seen.add(event.externalUid)) event,
  ]..sort((a, b) => a.start.compareTo(b.start));
  return deduped;
}

/// Guest read of the public calendar (no session, no
/// cookies ever travel to furryguides.com).
Future<List<FurryGuidesEvent>> fetchFurryGuidesEvents({Dio? dio}) async {
  final Response response;
  try {
    response = await (dio ?? Dio()).get(
      furryGuidesConventionsUrl,
      options: Options(
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 25),
        responseType: ResponseType.plain,
        headers: const {
          'Accept': 'text/html,application/xhtml+xml',
          'User-Agent':
              'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 '
              '(KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36',
        },
        validateStatus: (status) => status != null && status < 500,
      ),
    );
  } on DioException catch (e) {
    throw FurryGuidesException(
      'Could not reach FurryGuides'
      '${e.response?.statusCode != null ? ' (HTTP ${e.response!.statusCode})' : ''}. '
      'Check your connection and try again.',
    );
  }
  if (response.statusCode != 200) {
    throw FurryGuidesException(
      'FurryGuides answered HTTP ${response.statusCode} for its calendar.',
    );
  }
  final List<FurryGuidesEvent> events = parseFurryGuidesEvents(
    response.data?.toString() ?? '',
  );
  if (events.isEmpty) {
    throw const FurryGuidesException(
      'FurryGuides served no dated conventions to import. '
      'Its calendar layout may have changed.',
    );
  }
  return events;
}
