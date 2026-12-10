import 'dart:io';

import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart' as intl_dates;
import 'package:intl/intl.dart';

/// Primitive default date formatting.
/// Has no translation support.
abstract final class DateFormatting {
  static Future<void> ensureInitialized() =>
      intl_dates.initializeDateFormatting();

  static String dateTime(DateTime dateTime) =>
      DateFormat.yMd(Platform.localeName).add_jm().format(dateTime);
  static String date(DateTime date) =>
      DateFormat.yMd(Platform.localeName).format(date);
  static String time(DateTime time) =>
      DateFormat.jm(Platform.localeName).format(time);

  static String named(DateTime date) {
    DateTime today = DateUtils.dateOnly(DateTime.now());
    if (today.isAtSameMomentAs(DateUtils.dateOnly(date))) {
      return 'Today';
    }
    if (today
        .subtract(const Duration(days: 1))
        .isAtSameMomentAs(DateUtils.dateOnly(date))) {
      return 'Yesterday';
    }
    if (today.subtract(const Duration(days: 7)).isBefore(date)) {
      return DateFormat.EEEE().format(date);
    }
    return DateFormatting.date(date);
  }
}

/// Parses a date a site actually served in card text/attrs:
/// ISO timestamps, relative "3 hours ago" / "2d ago", and
/// English month-name dates. Null when nothing readable —
/// callers must not invent a publication date.
DateTime? parseServedDate(String? text, {DateTime? now}) {
  if (text == null || text.trim().isEmpty) return null;
  final DateTime base = now ?? DateTime.now();
  final DateTime? iso = DateTime.tryParse(text.trim());
  if (iso != null && iso.millisecondsSinceEpoch != 0) return iso;
  final RegExpMatch? rel = RegExp(
    r'(\d+|an?)\s*(second|minute|hour|day|week|month|year|min|hr|sec|s|m|h|d|w|y)s?\s+ago',
    caseSensitive: false,
  ).firstMatch(text);
  if (rel != null) {
    final String amount = rel.group(1)!.toLowerCase();
    final int n = amount == 'a' || amount == 'an' ? 1 : int.parse(amount);
    final String unit = rel.group(2)!.toLowerCase();
    final Duration d = switch (unit) {
      'second' || 'sec' || 's' => Duration(seconds: n),
      'minute' || 'min' || 'm' => Duration(minutes: n),
      'hour' || 'hr' || 'h' => Duration(hours: n),
      'day' || 'd' => Duration(days: n),
      'week' || 'w' => Duration(days: 7 * n),
      'month' => Duration(days: 30 * n),
      _ => Duration(days: 365 * n),
    };
    return base.subtract(d);
  }
  if (RegExp(r'\bjust now\b', caseSensitive: false).hasMatch(text)) {
    return base;
  }
  DateTime withServedTime(DateTime day) {
    final RegExpMatch? time = RegExp(
      r'\b(\d{1,2}):(\d{2})(?::(\d{2}))?\s*(am|pm)?\b',
      caseSensitive: false,
    ).firstMatch(text);
    if (time == null) return DateTime(day.year, day.month, day.day);
    int hour = int.parse(time.group(1)!);
    final String? meridiem = time.group(4)?.toLowerCase();
    if (meridiem == 'pm' && hour < 12) hour += 12;
    if (meridiem == 'am' && hour == 12) hour = 0;
    return DateTime(
      day.year,
      day.month,
      day.day,
      hour,
      int.parse(time.group(2)!),
      int.tryParse(time.group(3) ?? '') ?? 0,
    );
  }

  final DateTime today = DateTime(base.year, base.month, base.day);
  if (RegExp(r'\btoday\b', caseSensitive: false).hasMatch(text)) {
    return withServedTime(today);
  }
  if (RegExp(r'\byesterday\b', caseSensitive: false).hasMatch(text)) {
    return withServedTime(today.subtract(const Duration(days: 1)));
  }
  const Map<String, int> weekdays = {
    'monday': DateTime.monday,
    'tuesday': DateTime.tuesday,
    'wednesday': DateTime.wednesday,
    'thursday': DateTime.thursday,
    'friday': DateTime.friday,
    'saturday': DateTime.saturday,
    'sunday': DateTime.sunday,
  };
  final RegExpMatch? weekday = RegExp(
    r'\b(monday|tuesday|wednesday|thursday|friday|saturday|sunday)\b',
    caseSensitive: false,
  ).firstMatch(text);
  if (weekday != null) {
    int daysAgo =
        (today.weekday - weekdays[weekday.group(1)!.toLowerCase()]!) % 7;
    // A bare weekday served today means that weekday last
    // week; today itself is served as "Today".
    if (daysAgo == 0) daysAgo = 7;
    return withServedTime(today.subtract(Duration(days: daysAgo)));
  }
  const Map<String, int> months = {
    'jan': 1,
    'feb': 2,
    'mar': 3,
    'apr': 4,
    'may': 5,
    'jun': 6,
    'jul': 7,
    'aug': 8,
    'sep': 9,
    'oct': 10,
    'nov': 11,
    'dec': 12,
  };
  final RegExpMatch? named = RegExp(
    r'(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*\.?\s+(\d{1,2})(?:st|nd|rd|th)?,?\s+(\d{4})',
    caseSensitive: false,
  ).firstMatch(text);
  if (named != null) {
    return withServedTime(
      DateTime(
        int.parse(named.group(3)!),
        months[named.group(1)!.toLowerCase()]!,
        int.parse(named.group(2)!),
      ),
    );
  }
  final RegExpMatch? named2 = RegExp(
    r'(\d{1,2})(?:st|nd|rd|th)?\s+(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*\.?\s+(\d{4})',
    caseSensitive: false,
  ).firstMatch(text);
  if (named2 != null) {
    return withServedTime(
      DateTime(
        int.parse(named2.group(3)!),
        months[named2.group(2)!.toLowerCase()]!,
        int.parse(named2.group(1)!),
      ),
    );
  }
  final RegExpMatch? monthDay = RegExp(
    r'(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*\.?\s+(\d{1,2})(?:st|nd|rd|th)?\b',
    caseSensitive: false,
  ).firstMatch(text);
  if (monthDay != null) {
    DateTime day = DateTime(
      today.year,
      months[monthDay.group(1)!.toLowerCase()]!,
      int.parse(monthDay.group(2)!),
    );
    if (day.isAfter(today)) day = DateTime(day.year - 1, day.month, day.day);
    return withServedTime(day);
  }
  return null;
}
