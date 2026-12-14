import 'package:dio/dio.dart';
import 'package:e1547/studio/data/external_events.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

/// §305 (Okami 2026-12-13): importing conventions/events
/// from furryguides.com into Tasks / Events. Shared
/// model/fetch/JSON-LD live in external_events.dart
/// (§306); this file keeps the FurryGuides calendar URL
/// and its rendered-list fallback.
const String furryGuidesConventionsUrl = 'https://furryguides.com/conventions';

typedef FurryGuidesException = ExternalEventsException;

/// Fallback shape: the rendered Events list — an `h3`
/// name followed by When/Where/price list items, exactly
/// as the calendar page serves it.
List<ImportableEvent> _eventsFromRenderedList(dom.Document doc) {
  final List<ImportableEvent> events = [];
  final RegExp whenPattern = RegExp(
    r'When:\s*(\d{4}-\d{2}-\d{2})(?:\s+to\s+(\d{4}-\d{2}-\d{2}))?',
  );
  for (final dom.Element heading in doc.querySelectorAll('h3')) {
    final String name = heading.text.trim();
    if (name.isEmpty) continue;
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
      ImportableEvent(
        sourceLabel: 'FurryGuides',
        uidPrefix: 'furryguides',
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
List<ImportableEvent> parseFurryGuidesEvents(String html) {
  final List<ImportableEvent> events = parseJsonLdEvents(
    html,
    sourceLabel: 'FurryGuides',
    uidPrefix: 'furryguides',
  );
  if (events.isNotEmpty) return events;
  return dedupeSortEvents(_eventsFromRenderedList(html_parser.parse(html)));
}

/// Guest read of the public calendar (no session, no
/// cookies ever travel to furryguides.com).
Future<List<ImportableEvent>> fetchFurryGuidesEvents({Dio? dio}) async {
  final List<ImportableEvent> events = parseFurryGuidesEvents(
    await fetchCalendarHtml(furryGuidesConventionsUrl, 'FurryGuides', dio: dio),
  );
  if (events.isEmpty) {
    throw const ExternalEventsException(
      'FurryGuides served no dated conventions to import. '
      'Its calendar layout may have changed.',
    );
  }
  return events;
}
