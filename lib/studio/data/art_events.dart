/// Recurring annual community art events, as reference markers
/// for the Tasks calendar — not tasks, not works, and never
/// anything the user has to do.
///
/// These are the widely used yearly windows the furry / art
/// community draws in: a month-long event runs the whole calendar
/// month (Pride Month, Mermay, ArtFight, Huevember), a daily one
/// runs every day of its month with a new prompt per day
/// (Inktober, Kinktober). The list is built-in reference data;
/// adding a custom event is not part of this change — an event
/// here only ever marks days in the calendar, it never creates a
/// task or a work.
class ArtEvent {
  const ArtEvent({
    required this.name,
    required this.month,
    this.startDay = 1,

    /// Last day of the event, or null for the last day of
    /// [month] (i.e. the whole month, the usual case here).
    this.endDay,
    required this.blurb,
  });

  /// Short display name, e.g. 'Inktober'.
  final String name;

  /// 1–12.
  final int month;

  /// First day of the event (1 for all events here).
  final int startDay;

  final int? endDay;

  /// One line saying what the event is.
  final String blurb;

  /// Last day of this event in [year].
  int lastDay(int year) => endDay ?? DateTime(year, month + 1, 0).day;

  /// Whether [day] falls inside this event (calendar-day
  /// comparison, time of day ignored).
  bool occursOn(DateTime day) {
    if (day.month != month) return false;
    return day.day >= startDay && day.day <= lastDay(day.year);
  }

  /// The event's span as the user sees it, e.g. 'All of June'
  /// or 'October 1–31'.
  String dateLabel(int year) {
    final int last = lastDay(year);
    if (startDay == 1 && endDay == null) {
      return 'All of ${_monthName(month)}';
    }
    return '${_monthName(month)} $startDay–$last';
  }
}

String _monthName(int month) => const [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
][month - 1];

/// The built-in events, in calendar order.
const List<ArtEvent> artEvents = [
  ArtEvent(
    name: 'Mermay',
    month: 5,
    blurb:
        'Mermaids all May: a mermaid a day, or a mermaid piece '
        'for the month.',
  ),
  ArtEvent(
    name: 'Pride Month',
    month: 6,
    blurb: 'A month of queer art, rainbows and pride.',
  ),
  ArtEvent(
    name: 'ArtFight',
    month: 7,
    blurb:
        'Team art battle: draw other artists’ characters to '
        'score points for your team.',
  ),
  ArtEvent(
    name: 'Inktober',
    month: 10,
    blurb:
        'One ink drawing a day, following the official prompt '
        'list.',
  ),
  ArtEvent(
    name: 'Kinktober',
    month: 10,
    blurb: 'One kinky drawing a day, following a prompt list.',
  ),
  ArtEvent(
    name: 'Huevember',
    month: 11,
    blurb:
        'One drawing a day, each in a single hue from the '
        'prompt list.',
  ),
];

/// The events active on [day] (usually none, one, or — in
/// October — Inktober and Kinktober together).
List<ArtEvent> artEventsOn(DateTime day) =>
    artEvents.where((event) => event.occursOn(day)).toList();
