import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/studio/data/studio_task.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

/// §305/§306 (Okami 2026-12-13): importing events from
/// public furry calendars into Tasks / Events —
/// FurryGuides (§305), FurryCons, FurMeetsLA and the
/// WikiFur upcoming-events template (§306) and
/// mlpcon.info (§308) and ponycon.info (§309).
///
/// Every source is a guest read of a public page (no
/// session, no cookies ever travel), parsed once when
/// the user opens the import dialog; nothing is saved
/// until events are picked, and re-importing dedupes by
/// [ImportableEvent.externalUid] through the same
/// `importCalendarTasks` path as .ics imports. Every
/// imported event keeps its source link.
class ImportableEvent {
  const ImportableEvent({
    required this.sourceLabel,
    required this.uidPrefix,
    required this.name,
    required this.start,
    this.end,
    this.location = '',
    this.url = '',
    this.prices = const [],
    this.eventType = StudioEventType.convention,
  });

  /// Human source name shown in notes/link (FurryCons…).
  final String sourceLabel;

  /// Dedupe uid namespace (furrycons, furmeetsla…).
  final String uidPrefix;
  final String name;
  final DateTime start;
  final DateTime? end;
  final String location;
  final String url;
  final List<String> prices;
  final StudioEventType eventType;

  /// Stable dedupe id: the URL slug when the URL has
  /// one, else name + start date.
  String get externalUid {
    final Uri? uri = Uri.tryParse(url);
    final String slug = uri == null || uri.pathSegments.isEmpty
        ? ''
        : uri.pathSegments.last;
    final String day =
        '${start.year}-${start.month.toString().padLeft(2, '0')}-'
        '${start.day.toString().padLeft(2, '0')}';
    return '$uidPrefix:${slug.isEmpty ? name.toLowerCase() : slug}:$day';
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

  /// The Tasks / Events row: an event due on the start
  /// day (the table keeps one date; the full range,
  /// prices and source live in the notes/link).
  StudioTask toStudioTask() {
    String day(DateTime d) =>
        '${d.year}-${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
    return StudioTask(
      title: name,
      kind: StudioTaskKind.event,
      eventType: eventType,
      dueDate: DateTime(start.year, start.month, start.day),
      location: location,
      notes: [
        if (end != null && day(end!) != day(start))
          'Runs ${day(start)} to ${day(end!)}.',
        if (prices.isNotEmpty) 'Tickets: ${prices.join(' · ')}',
        'Source: $sourceLabel${url.isEmpty ? '' : ' — $url'}',
      ].join('\n'),
      linkedItems: [
        if (url.isNotEmpty)
          StudioTaskLink(kind: 'link', ref: url, title: sourceLabel),
      ],
      externalUid: externalUid,
    );
  }
}

class ExternalEventsException implements Exception {
  const ExternalEventsException(this.message);
  final String message;
  @override
  String toString() => message;
}

String _text(Object? value) => value?.toString().trim() ?? '';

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

/// Shared schema.org JSON-LD `Event` extraction — the
/// shape FurryGuides, FurryCons and FurMeetsLA all
/// publish on their calendar pages.
List<ImportableEvent> parseJsonLdEvents(
  String html, {
  required String sourceLabel,
  required String uidPrefix,
  StudioEventType eventType = StudioEventType.convention,
}) {
  final dom.Document doc = html_parser.parse(html);
  final List<ImportableEvent> events = [];

  void collect(Object? node) {
    if (node is Map) {
      final Object? type = node['@type'];
      final bool isEvent =
          type == 'Event' || (type is List && type.contains('Event'));
      if (isEvent) {
        final String name = _text(node['name']);
        final DateTime? start = DateTime.tryParse(_text(node['startDate']));
        if (name.isNotEmpty && start != null) {
          events.add(
            ImportableEvent(
              sourceLabel: sourceLabel,
              uidPrefix: uidPrefix,
              name: name,
              start: start,
              end: DateTime.tryParse(_text(node['endDate'])),
              location: _locationText(node['location']),
              url: _text(node['url']),
              prices: _prices(node['offers']),
              eventType: eventType,
            ),
          );
        }
      }
      for (final Object? value in node.values) {
        collect(value);
      }
    } else if (node is List) {
      for (final Object? value in node) {
        collect(value);
      }
    }
  }

  for (final dom.Element script in doc.querySelectorAll(
    'script[type="application/ld+json"]',
  )) {
    try {
      collect(jsonDecode(script.text));
    } on FormatException {
      // A broken JSON-LD block never blocks the rest.
    }
  }
  return dedupeSortEvents(events);
}

List<ImportableEvent> dedupeSortEvents(List<ImportableEvent> events) {
  final Set<String> seen = {};
  return [
    for (final ImportableEvent event in events)
      if (seen.add(event.externalUid)) event,
  ]..sort((a, b) => a.start.compareTo(b.start));
}

/// Guest read of a public calendar page (no session,
/// no cookies ever travel to these hosts).
Future<String> fetchCalendarHtml(
  String url,
  String sourceLabel, {
  Dio? dio,
}) async {
  final Response response;
  try {
    response = await (dio ?? Dio()).get(
      url,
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
    throw ExternalEventsException(
      'Could not reach $sourceLabel'
      '${e.response?.statusCode != null ? ' (HTTP ${e.response!.statusCode})' : ''}. '
      'Check your connection and try again.',
    );
  }
  if (response.statusCode != 200) {
    throw ExternalEventsException(
      '$sourceLabel answered HTTP ${response.statusCode} for its calendar.',
    );
  }
  return response.data?.toString() ?? '';
}

Future<List<ImportableEvent>> _fetchJsonLdCalendar(
  String url,
  String sourceLabel,
  String uidPrefix, {
  StudioEventType eventType = StudioEventType.convention,
  Dio? dio,
}) async {
  final List<ImportableEvent> events = parseJsonLdEvents(
    await fetchCalendarHtml(url, sourceLabel, dio: dio),
    sourceLabel: sourceLabel,
    uidPrefix: uidPrefix,
    eventType: eventType,
  );
  if (events.isEmpty) {
    throw ExternalEventsException(
      '$sourceLabel served no dated events to import. '
      'Its calendar layout may have changed.',
    );
  }
  return events;
}

/// §306: FurryCons.com future worldwide listing —
/// JSON-LD Events with venue and ISO date range.
const String furryConsCalendarUrl = 'https://furrycons.com/calendar/';

Future<List<ImportableEvent>> fetchFurryConsEvents({Dio? dio}) =>
    _fetchJsonLdCalendar(
      furryConsCalendarUrl,
      'FurryCons',
      'furrycons',
      dio: dio,
    );

/// §306: FurMeets Latinoamérica agenda — JSON-LD Events
/// (meets, so the imported type is Meet) with place
/// and ticket price.
const String furMeetsLaEventsUrl = 'https://www.furmeetsla.org/eventos';

Future<List<ImportableEvent>> fetchFurMeetsLaEvents({Dio? dio}) =>
    _fetchJsonLdCalendar(
      furMeetsLaEventsUrl,
      'FurMeetsLA',
      'furmeetsla',
      eventType: StudioEventType.meet,
      dio: dio,
    );

/// §306: WikiFur `Template:Upcoming events` — the
/// main-page list, grouped under year headings with
/// entries like `Dec 11-13: Patas, SP` linked to their
/// article. The `(to be announced)` section (month
/// only, `Jan 2027?:`) has no firm dates and is
/// skipped, never guessed.
const String wikiFurUpcomingUrl =
    'https://en.wikifur.com/wiki/Template:Upcoming_events';

const Map<String, int> _months = {
  'Jan': 1,
  'Feb': 2,
  'Mar': 3,
  'Apr': 4,
  'May': 5,
  'Jun': 6,
  'Jul': 7,
  'Aug': 8,
  'Sep': 9,
  'Oct': 10,
  'Nov': 11,
  'Dec': 12,
};

List<ImportableEvent> parseWikiFurUpcomingEvents(String html) {
  final dom.Document doc = html_parser.parse(html);
  final List<ImportableEvent> events = [];
  final RegExp yearHeading = RegExp(r'^(\d{4})(\s*\(continued\))?$');
  final RegExp entryPattern = RegExp(
    r'^(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)\s+(\d{1,2})'
    r'(?:\s*-\s*(?:(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)\s+)?'
    r'(\d{1,2}))?\s*:\s*(.+)$',
  );
  int? year;
  bool tba = false;
  // Walk headings and list items in document order so
  // each entry inherits its year section.
  for (final dom.Element element in doc.querySelectorAll('h2, h3, h4, li')) {
    final String text = element.text.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (element.localName != 'li') {
      final RegExpMatch? heading = yearHeading.firstMatch(text);
      if (heading != null) {
        year = int.parse(heading.group(1)!);
        tba = false;
      } else if (text.contains('to be announced')) {
        tba = true;
      }
      continue;
    }
    if (year == null || tba) continue;
    final RegExpMatch? match = entryPattern.firstMatch(text);
    if (match == null) continue;
    final int startMonth = _months[match.group(1)]!;
    final int startDay = int.parse(match.group(2)!);
    final DateTime start = DateTime(year, startMonth, startDay);
    DateTime? end;
    if (match.group(4) != null) {
      final int endMonth = match.group(3) == null
          ? startMonth
          : _months[match.group(3)]!;
      // Dec 30-Jan 1 rolls into the next year.
      final int endYear = endMonth < startMonth ? year + 1 : year;
      end = DateTime(endYear, endMonth, int.parse(match.group(4)!));
    }
    // Rest is `Name, LOC` (location code optional).
    String rest = match.group(5)!.trim();
    String location = '';
    final int comma = rest.lastIndexOf(',');
    if (comma > 0) {
      final String tail = rest.substring(comma + 1).trim();
      // Location tails are short codes/place names
      // without digits; anything longer stays in name.
      if (tail.length <= 24 && !tail.contains(RegExp(r'\d'))) {
        location = tail;
        rest = rest.substring(0, comma).trim();
      }
    }
    if (rest.isEmpty) continue;
    String url = '';
    final dom.Element? anchor = element.querySelector('a[href]');
    final String href = anchor?.attributes['href'] ?? '';
    if (href.startsWith('/')) {
      url = 'https://en.wikifur.com$href';
    } else if (href.startsWith('http')) {
      url = href;
    }
    events.add(
      ImportableEvent(
        sourceLabel: 'WikiFur',
        uidPrefix: 'wikifur',
        name: rest,
        start: start,
        end: end,
        location: location,
        url: url,
      ),
    );
  }
  return dedupeSortEvents(events);
}

Future<List<ImportableEvent>> fetchWikiFurUpcomingEvents({Dio? dio}) async {
  final List<ImportableEvent> events = parseWikiFurUpcomingEvents(
    await fetchCalendarHtml(wikiFurUpcomingUrl, 'WikiFur', dio: dio),
  );
  if (events.isEmpty) {
    throw const ExternalEventsException(
      'WikiFur served no dated upcoming events to import. '
      'Its template layout may have changed.',
    );
  }
  return events;
}

/// §308: mlpcon.info — public upcoming My Little Pony
/// / brony convention list. The home page table carries
/// name, start/end (M/D/YYYY), venue and location for
/// every upcoming con, plus a "Happening Now" card for
/// a con running today; one guest read, no detail-page
/// fan-out.
const String mlpConUrl = 'https://www.mlpcon.info/';

DateTime? _mlpConDate(String text) {
  final RegExpMatch? match = RegExp(
    r'^(\d{1,2})/(\d{1,2})/(\d{4})$',
  ).firstMatch(text.trim());
  if (match == null) return null;
  return DateTime(
    int.parse(match.group(3)!),
    int.parse(match.group(1)!),
    int.parse(match.group(2)!),
  );
}

String _joinPlace(String venue, String location) {
  final List<String> parts = [
    venue.trim(),
    location.trim(),
  ].where((part) => part.isNotEmpty).toList();
  // Online cons repeat the venue as the location.
  if (parts.length == 2 && parts[0].toLowerCase() == parts[1].toLowerCase()) {
    return parts.first;
  }
  return parts.join(', ');
}

List<ImportableEvent> parseMlpConEvents(String html) {
  final dom.Document doc = html_parser.parse(html);
  final List<ImportableEvent> events = [];

  // Upcoming table rows: name(link) | start | end |
  // venue | location | countdown.
  for (final dom.Element row in doc.querySelectorAll('tr')) {
    final List<dom.Element> cells = row.querySelectorAll('td');
    if (cells.length < 5) continue;
    final dom.Element? anchor = cells.first.querySelector('a[href]');
    final String name = cells.first.text.trim().replaceAll(RegExp(r'\s+'), ' ');
    final DateTime? start = _mlpConDate(cells[1].text);
    if (name.isEmpty || start == null) continue;
    final String href = anchor?.attributes['href'] ?? '';
    events.add(
      ImportableEvent(
        sourceLabel: 'mlpcon.info',
        uidPrefix: 'mlpcon',
        name: name,
        start: start,
        end: _mlpConDate(cells[2].text),
        location: _joinPlace(cells[3].text, cells[4].text),
        url: href.startsWith('/')
            ? 'https://www.mlpcon.info$href'
            : href.startsWith('http')
            ? href
            : '',
      ),
    );
  }

  // "Happening Now" card: a con running today is not in
  // the upcoming table. Its slug rides the submit link.
  final dom.Element? card = doc.querySelector('#wrapper');
  final String cardName = card?.querySelector('h1')?.text.trim() ?? '';
  if (card != null && cardName.isNotEmpty) {
    String field(String label) {
      for (final dom.Element div in card.querySelectorAll('div')) {
        final String text = div.text.trim().replaceAll(RegExp(r'\s+'), ' ');
        if (text.startsWith(label)) {
          return text.substring(label.length).trim();
        }
      }
      return '';
    }

    final DateTime? start = _mlpConDate(field('Start Date:'));
    if (start != null) {
      String slug = '';
      for (final dom.Element anchor in card.querySelectorAll('a[href]')) {
        final Uri? uri = Uri.tryParse(anchor.attributes['href'] ?? '');
        if (uri != null && uri.path == '/submit') {
          slug = uri.queryParameters['q'] ?? '';
        }
      }
      events.add(
        ImportableEvent(
          sourceLabel: 'mlpcon.info',
          uidPrefix: 'mlpcon',
          name: cardName,
          start: start,
          end: _mlpConDate(field('End Date:')),
          location: _joinPlace(field('Venue:'), field('Location:')),
          url: slug.isEmpty ? '' : 'https://www.mlpcon.info/$slug',
        ),
      );
    }
  }
  return dedupeSortEvents(events);
}

Future<List<ImportableEvent>> fetchMlpConEvents({Dio? dio}) async {
  final List<ImportableEvent> events = parseMlpConEvents(
    await fetchCalendarHtml(mlpConUrl, 'mlpcon.info', dio: dio),
  );
  if (events.isEmpty) {
    throw const ExternalEventsException(
      'mlpcon.info served no dated conventions to import. '
      'Its list layout may have changed.',
    );
  }
  return events;
}

/// §309: ponycon.info (PonyCon Countdown) — public
/// upcoming My Little Pony / brony convention cards.
/// Each card carries the name (suffixed IRL/Online
/// Convention), Starts/Ends dates and a Location link;
/// one guest read, no detail-page fan-out.
const String ponyConUrl = 'https://ponycon.info/';

DateTime? _ponyConDate(String text, String label) {
  final RegExpMatch? match = RegExp(
    '$label:\\s*(?:[A-Za-z]{3,9},\\s*)?'
    r'(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*\s+'
    r'(\d{1,2})(?:st|nd|rd|th)?,?\s+(\d{4})',
  ).firstMatch(text);
  if (match == null) return null;
  return DateTime(
    int.parse(match.group(3)!),
    _months[match.group(1)]!,
    int.parse(match.group(2)!),
  );
}

String _ponyConName(String raw) => raw
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim()
    .replaceFirst(RegExp(r'\s+(IRL|Online)\s+Convention$'), '');

List<ImportableEvent> parsePonyConEvents(String html) {
  // JSON-LD first, in case the site starts publishing it.
  final List<ImportableEvent> jsonLd = parseJsonLdEvents(
    html,
    sourceLabel: 'ponycon.info',
    uidPrefix: 'ponycon',
  );
  if (jsonLd.isNotEmpty) return jsonLd;

  final dom.Document doc = html_parser.parse(html);
  final List<ImportableEvent> events = [];
  final Set<dom.Element> usedCards = {};

  ImportableEvent? fromCard(dom.Element card, String rawName) {
    final String text = card.text.replaceAll(RegExp(r'\s+'), ' ').trim();
    final DateTime? start = _ponyConDate(text, 'Starts');
    final String name = _ponyConName(rawName);
    if (start == null || name.isEmpty) return null;
    String location = '';
    final RegExpMatch? locationMatch = RegExp(
      r'Location:\s*(.+?)(?=\s+(?:Starts|Ends):|$)',
    ).firstMatch(text);
    if (locationMatch != null) location = locationMatch.group(1)!.trim();
    // Prefer a ponycon.info detail link, then the con's
    // own site; never the OpenStreetMap location link.
    String url = '';
    String external = '';
    for (final dom.Element anchor in card.querySelectorAll('a[href]')) {
      final String href = anchor.attributes['href'] ?? '';
      if (href.isEmpty || href.contains('openstreetmap')) continue;
      if (href.startsWith('/')) {
        url = 'https://ponycon.info$href';
        break;
      }
      if (href.contains('ponycon.info')) {
        url = href;
        break;
      }
      if (href.startsWith('http') && external.isEmpty) external = href;
    }
    return ImportableEvent(
      sourceLabel: 'ponycon.info',
      uidPrefix: 'ponycon',
      name: name,
      start: start,
      end: _ponyConDate(text, 'Ends'),
      location: location,
      url: url.isNotEmpty ? url : (external.isNotEmpty ? external : ponyConUrl),
    );
  }

  // Heading-led cards: climb from each heading to the
  // smallest ancestor holding exactly one Starts date
  // (the page title's ancestors hold every card).
  for (final dom.Element heading in doc.querySelectorAll('h1, h2, h3, h4')) {
    dom.Element? node = heading.parent;
    for (int depth = 0; node != null && depth < 8; depth++) {
      final String text = node.text;
      final int starts = 'Starts:'.allMatches(text).length;
      if (starts == 1) {
        if (usedCards.add(node)) {
          final ImportableEvent? event = fromCard(node, heading.text);
          if (event != null) events.add(event);
        }
        break;
      }
      if (starts > 1) break;
      node = node.parent;
    }
  }

  // Fallback: minimal containers with Starts+Ends whose
  // first strong/title text names the con.
  if (events.isEmpty) {
    for (final dom.Element element in doc.querySelectorAll(
      'div, article, li, section',
    )) {
      final String text = element.text;
      if (!text.contains('Starts:') || !text.contains('Ends:')) continue;
      final bool hasSmaller = element.children.any(
        (child) =>
            child.text.contains('Starts:') && child.text.contains('Ends:'),
      );
      if (hasSmaller) continue;
      final String name =
          element.querySelector('strong, b, a')?.text ??
          text.split('Starts:').first;
      final ImportableEvent? event = fromCard(element, name);
      if (event != null) events.add(event);
    }
  }
  return dedupeSortEvents(events);
}

Future<List<ImportableEvent>> fetchPonyConEvents({Dio? dio}) async {
  final List<ImportableEvent> events = parsePonyConEvents(
    await fetchCalendarHtml(ponyConUrl, 'ponycon.info', dio: dio),
  );
  if (events.isEmpty) {
    throw const ExternalEventsException(
      'ponycon.info served no dated conventions to import. '
      'Its list layout may have changed.',
    );
  }
  return events;
}
