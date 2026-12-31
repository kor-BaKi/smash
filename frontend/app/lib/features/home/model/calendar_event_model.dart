import 'participation_model.dart';

/// 임원이 올린 행사 (MT, 자체대회 등). `GET /calendar?year&month`의 항목
class CalendarEvent {
  const CalendarEvent({
    required this.id,
    required this.title,
    required this.date,
    this.memo,
  });

  final int id;
  final String title;
  final DateTime date;
  final String? memo;

  factory CalendarEvent.fromJson(Map<String, dynamic> json) => CalendarEvent(
    id: json['id'] as int,
    title: (json['title'] ?? '') as String,
    date: parseServerDate((json['date'] as String).substring(0, 10)),
    memo: json['memo'] as String?,
  );

  bool isOn(DateTime day) =>
      date.year == day.year && date.month == day.month && date.day == day.day;
}
