import 'dart:async';

import 'package:dio/dio.dart';

import 'fake_http.dart';
import 'guarantee_fixtures.dart';

/// 임원 출석 현황의 가짜 서버. 보장 기간 규칙은 서버와 같다: 회차(2026-12-07 ~ 2027-01-15) 안이면 회차, 아니면 달력 월에서
/// 회차가 덮지 않은 구간이다. 끝난 기간은 [dateHeader]의 날짜(한국)로 가린다
class FakeAttendanceServer {
  String? dateHeader = 'Thu, 10 Dec 2026 03:00:00 GMT';
  String roundName = '겨울 1차 회비';
  Set<String> failing = {};
  int? remainingOverride;

  /// 남은 횟수 목록에 나올 이름
  Set<String> shortfallNames = {'하하', '가가', '나나'};
  List<Map<String, Object?>> groups = [
    {'id': 2, 'label': '목 1-3시', 'dayOfWeek': 'THU', 'timeSlot': 'S1'},
    {'id': 3, 'label': '금 3-5시', 'dayOfWeek': 'FRI', 'timeSlot': 'S2'},
  ];

  /// 받은 조회 ("경로 {보낸 값}")
  final List<String> calls = [];
  final Map<String, Completer<void>> _gates = {};

  /// 이 조회의 응답을 돌려준 Completer가 끝날 때까지 붙잡는다 (한 번만)
  Completer<void> hold(String path, String date, {int? group}) =>
      _gates['$path|$date|${group ?? ''}'] = Completer<void>();

  static const _members = [('나나', 2), ('다다', 3), ('하하', 0), ('가가', 2)];

  static DateTime _parse(String s) => DateTime.parse(s);
  static String _text(DateTime d) => d.toIso8601String().substring(0, 10);

  Map<String, Object?> _period(DateTime day, DateTime today) {
    final start = DateTime(2026, 12, 7), end = DateTime(2027, 1, 15);
    if (!day.isBefore(start) && !day.isAfter(end)) {
      return periodJson(
        _text(start),
        _text(end),
        round: roundName,
        ended: end.isBefore(today),
      );
    }
    var from = DateTime(day.year, day.month, 1);
    var to = DateTime(day.year, day.month + 1, 0);
    if (day.isBefore(start) && !to.isBefore(start)) to = DateTime(2026, 12, 6);
    if (day.isAfter(end) && !from.isAfter(end)) from = DateTime(2027, 1, 16);
    return periodJson(_text(from), _text(to), ended: to.isBefore(today));
  }

  Future<ResponseBody> handle(RequestOptions o) async {
    final path = o.path.replaceFirst(RegExp(r'^.*/api/v1'), '');
    if (path != '/groups' && !path.startsWith('/admin/attendance')) {
      return jsonResponse(404, {
        'success': false,
        'error': {'code': 'RESOURCE_NOT_FOUND', 'message': '없음'},
      });
    }
    calls.add('$path ${o.queryParameters}');
    if (failing.contains(path)) {
      return jsonResponse(500, {
        'success': false,
        'error': {'code': 'X', 'message': '서버 문구'},
      });
    }
    ResponseBody ok(Object? data) {
      final body = jsonResponse(200, {'success': true, 'data': data});
      if (dateHeader != null) body.headers['date'] = [dateHeader!];
      return body;
    }

    if (path == '/groups') return ok(groups);

    final date = o.queryParameters['date'] as String;
    final group = o.queryParameters['groupId'] as int?;
    final gate =
        _gates.remove('$path|$date|${group ?? ''}') ??
        _gates.remove('$path|$date|');
    if (gate != null) await gate.future;

    final period = _period(_parse(date), DateTime(2026, 12, 10));
    final ended = period['ended'] == true;
    Map<String, Object?> member(int id, String name, int done) {
      final left = remainingOverride ?? 3 - done;
      return {
        'userId': id,
        'name': name,
        'fulfilled': done,
        'guaranteed': 3,
        'shortfall': left,
        'isShortfall': left > 0,
        'remaining': left,
        'isFinalShortfall': ended && left > 0,
      };
    }

    switch (path) {
      case '/admin/attendance':
        return ok({
          'groupId': group,
          'groupLabel': groups.firstWhere((g) => g['id'] == group)['label'],
          'year': 2026,
          'month': 12,
          'guaranteedCount': 3,
          'period': period,
          'members': [
            for (final (i, (name, done)) in _members.indexed)
              member(i + 1, name, done),
          ],
        });
      case '/admin/attendance/shortfall':
        return ok([
          for (final (i, (name, done)) in _members.indexed)
            if (shortfallNames.contains(name))
              {
                ...member(i + 1, name, done),
                'groupLabel': '목 1-3시',
                'period': period,
              },
        ]);
      default:
        return ok([]);
    }
  }
}
