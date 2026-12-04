import 'package:e1547/studio/data/work.dart';

/// Pure selection logic for the creator Home feed's work
/// sections — no database, no clock of its own, so the tests can
/// pin "today" exactly. The widget only calls these and renders
/// what comes back.

/// Open works with high urgency ("urgent" is high urgency —
/// there is no separate urgent value), soonest due first; works
/// with no due date sort last.
List<StudioWork> urgentHomeWorks(List<StudioWork> works) {
  final List<StudioWork> urgent = works
      .where((work) => work.isOpen && work.urgency == StudioWorkUrgency.high)
      .toList();
  urgent.sort(_byDueDate);
  return urgent;
}

/// Open works due in the current week: Monday–Sunday of [now]'s
/// week (Monday-first, like the Tasks calendar), soonest first.
/// Overdue works are not in this section — they are urgent work,
/// and show under "Urgent" when their urgency is high.
List<StudioWork> dueThisWeekHomeWorks(List<StudioWork> works, {DateTime? now}) {
  final DateTime today = _dayOf(now ?? DateTime.now());
  final DateTime monday = today.subtract(Duration(days: today.weekday - 1));
  final DateTime sunday = monday.add(const Duration(days: 6));
  final List<StudioWork> due = works.where((work) {
    if (!work.isOpen) return false;
    final DateTime? dueDate = work.dueDate;
    if (dueDate == null) return false;
    final DateTime day = _dayOf(dueDate);
    return !day.isBefore(monday) && !day.isAfter(sunday);
  }).toList();
  due.sort(_byDueDate);
  return due;
}

/// Due-date order, soonest first; no due date sorts last.
int _byDueDate(StudioWork a, StudioWork b) {
  final DateTime? aDue = a.dueDate;
  final DateTime? bDue = b.dueDate;
  if (aDue == null && bDue == null) return 0;
  if (aDue == null) return 1;
  if (bDue == null) return -1;
  return aDue.compareTo(bDue);
}

DateTime _dayOf(DateTime date) => DateTime(date.year, date.month, date.day);
