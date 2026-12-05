/// The overdue rule (round 25), shared by creator-mode works,
/// outgoing artist requests and anywhere a due date shows:
///
/// a work/request is overdue when its due date is BEFORE today
/// and its status is NOT delivered or published — a due date of
/// today is not overdue yet, and a delivered or published work
/// is never overdue no matter its date.
///
/// Pure and date-only: only the calendar day matters, never the
/// time of day. [status] is the status NAME (`'pending'`,
/// `'inProgress'`, `'done'`, `'delivered'`, `'published'`) — a
/// null or unknown status counts as not delivered, so the work
/// can still be overdue. [now] exists only for tests; callers
/// pass nothing and get the real today.
bool isWorkOverdue({DateTime? dueDate, String? status, DateTime? now}) {
  if (dueDate == null) return false;
  if (status == 'delivered' || status == 'published') return false;
  final DateTime current = now ?? DateTime.now();
  final DateTime today = DateTime(current.year, current.month, current.day);
  final DateTime due = DateTime(dueDate.year, dueDate.month, dueDate.day);
  return due.isBefore(today);
}
