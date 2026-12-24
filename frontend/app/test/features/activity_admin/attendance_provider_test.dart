import 'package:app/core/api/api_client.dart';
import 'package:app/features/activity_admin/attendance_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_attendance_server.dart';
import '../../support/fake_http.dart';

/// 임원 출석 현황의 상태 (진짜 notifier + 가짜 서버): 보내는 날짜, 기간 이동과 끝, 정렬, 늦은 응답, 구역별 실패.
void main() {
  late HttpClientAdapter original;
  late FakeAttendanceServer server;
  late AttendanceNotifier n;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    original = ApiClient.instance.httpClientAdapter;
    server = FakeAttendanceServer();
    ApiClient.instance.httpClientAdapter = FakeHttpAdapter(server.handle);
    n = AttendanceNotifier();
  });
  tearDown(() {
    ApiClient.instance.httpClientAdapter = original;
    n.dispose();
  });

  String label() => n.state.period!.label;
  List<String> names() => [for (final m in n.state.group.data!.members) m.name];

  group('시작', () {
    test('서버의 오늘을 date로 보내고, 세 조회 모두 year와 month를 보내지 않는다', () async {
      await n.start();
      expect(server.calls.toSet(), {
        '/groups {}',
        '/admin/attendance {groupId: 2, date: 2026-12-10}',
        '/admin/attendance/shortfall {date: 2026-12-10}',
        '/admin/attendance/other-group {date: 2026-12-10}',
      });
      expect(n.state.phase, LoadStatus.ready);
      expect(label(), '겨울 1차 회비');
      expect(n.state.period!.isRound, isTrue);
      expect(n.state.today, DateTime(2026, 12, 10));
    });

    test('서버 시각은 한국 날짜로 바꾼다 (UTC 15시는 한국의 다음 날)', () async {
      server.dateHeader = 'Thu, 10 Dec 2026 15:00:00 GMT';
      await n.start();
      expect(n.state.date, DateTime(2026, 12, 11));
    });

    test('내 조가 있으면 내 조를, 없으면 첫 조를 고른 채로 시작한다', () async {
      await n.start();
      expect(n.state.selectedGroupId, 2);
      final mine = AttendanceNotifier(myGroupId: 3);
      await mine.start();
      expect(mine.state.selectedGroupId, 3);
      mine.dispose();
    });

    test('서버의 오늘을 모르면 자기 시계로 대신하지 않고 실패로 본다', () async {
      server.dateHeader = null;
      await n.start();
      expect(n.state.phase, LoadStatus.failed);
      expect(server.calls, ['/groups {}']);
    });

    test('조 목록을 받지 못하면 실패이고, 다시 시도하면 된다', () async {
      server.failing = {'/groups'};
      await n.start();
      expect(n.state.phase, LoadStatus.failed);
      expect(n.state.error, isA<DioException>());
      server.failing = {};
      await n.start();
      expect(n.state.phase, LoadStatus.ready);
    });

    test('조가 하나도 없으면 출석을 부르지 않는다', () async {
      server.groups = [];
      await n.start();
      expect(n.state.phase, LoadStatus.ready);
      expect(n.state.period, isNull);
      expect(server.calls, ['/groups {}']);
    });

    test('남은 횟수와 타조참 목록이 비어도 기간을 안다', () async {
      server.shortfallNames = {};
      await n.start();
      expect(n.state.shortfall.data, isEmpty);
      expect(n.state.otherGroup.data, isEmpty);
      expect(label(), '겨울 1차 회비');
    });
  });

  group('정렬과 미달', () {
    test('남은 횟수가 많은 순, 같으면 이름순 (조별과 미달 목록)', () async {
      await n.start();
      expect(names(), ['하하', '가가', '나나', '다다']);
      expect(
        [for (final m in n.state.group.data!.members) m.remaining],
        [3, 1, 1, 0],
      );
      expect(
        [for (final m in n.state.shortfall.data!) m.name],
        ['하하', '가가', '나나'],
      );
    });

    test('남은 횟수와 미달은 서버가 준 값이다 (앱이 빼서 세지 않는다)', () async {
      server.remainingOverride = 9;
      await n.start();
      expect(n.state.group.data!.members.first.remaining, 9);
      expect(
        n.state.group.data!.members.any((m) => m.isFinalShortfall),
        isFalse,
      );
      await n.move(-1);
      expect(
        n.state.group.data!.members.first.isFinalShortfall,
        isTrue,
        reason: '끝난 기간',
      );
    });
  });

  group('기간 이동', () {
    test('이전은 시작일 하루 전, 다음은 끝일 하루 뒤를 세 조회에 보낸다', () async {
      await n.start();
      server.calls.clear();
      await n.move(-1);
      expect(server.calls.toSet(), {
        '/admin/attendance {groupId: 2, date: 2026-12-06}',
        '/admin/attendance/shortfall {date: 2026-12-06}',
        '/admin/attendance/other-group {date: 2026-12-06}',
      });
      expect(label(), '12월');
      await n.move(-1);
      expect(n.state.date, DateTime(2026, 11, 30));
      expect(label(), '11월');
      server.calls.clear();
      await n.move(1);
      expect(n.state.date, DateTime(2026, 12, 1));
      expect(
        server.calls,
        contains('/admin/attendance/shortfall {date: 2026-12-01}'),
      );
    });

    test('해를 넘어 이전으로도 간다', () async {
      server.dateHeader = 'Mon, 05 Jan 2026 03:00:00 GMT';
      await n.start();
      await n.move(-1);
      expect(n.state.date, DateTime(2025, 12, 31));
    });

    test('오늘이 든 기간이 마지막이다: 다음은 부르지 않는다', () async {
      await n.start();
      expect(n.state.canGoNext, isFalse);
      server.calls.clear();
      await n.move(1);
      expect(server.calls, isEmpty);
      expect(n.state.moving, isFalse);
      await n.move(-1);
      expect(n.state.canGoNext, isTrue);
    });

    test('받는 동안 보던 기간과 내용을 그대로 두고, 다 오면 한꺼번에 바꾼다', () async {
      await n.start();
      final gate = server.hold('/admin/attendance/other-group', '2026-12-06');
      final seen = <String>[];
      n.addListener(
        (s) => seen.add(
          '${s.period!.label}|${s.group.data!.period!.label}|${s.shortfall.status.name}',
        ),
      );
      final move = n.move(-1);
      await pumpEventQueue();
      expect(n.state.moving, isTrue);
      expect(label(), '겨울 1차 회비');
      gate.complete();
      await move;
      expect(n.state.moving, isFalse);
      expect(seen.toSet(), {
        '겨울 1차 회비|겨울 1차 회비|ready',
        '12월|12월|ready',
      }, reason: '섞인 화면도, 빈 화면도 없다');
    });

    test('빠르게 두 번 누르면 두 칸 옮긴다. 가운데 기간은 보이지 않는다', () async {
      await n.start();
      final seen = <String>{};
      n.addListener((s) => seen.add(s.period!.label));
      final first = n.move(-1);
      n.move(-1);
      await first;
      expect(label(), '11월');
      expect(seen, {'겨울 1차 회비', '11월'});
      expect(n.state.moving, isFalse);
    });

    test('옮기는 중에 반대로 누르면 제자리로, 끝을 넘겨 누르면 끝에서 멈춘다', () async {
      await n.start();
      await n.move(-1);
      await n.move(-1);
      expect(label(), '11월');
      final next = n.move(1);
      for (var i = 0; i < 5; i++) {
        n.move(1);
      }
      await next;
      expect(label(), '겨울 1차 회비');
      expect(n.state.moving, isFalse);
      final back = n.move(-1);
      n.move(1);
      await back;
      expect(label(), '겨울 1차 회비');
    });

    test('기간을 받지 못하면 보던 기간에 남고 알린다. 다음 누름은 다시 된다', () async {
      await n.start();
      server.failing = {'/admin/attendance'};
      server.shortfallNames = {};
      await n.move(-1);
      expect(label(), '겨울 1차 회비');
      expect(n.state.date, DateTime(2026, 12, 10));
      expect(n.state.moving, isFalse);
      expect(n.state.moveFailures, 1);
      expect(n.state.group.data, isNotNull);
      server.failing = {};
      await n.move(-1);
      expect(label(), '12월');
    });

    test('새 기간의 한 구역만 실패하면 그 구역만 실패로 보인다 (앞 기간의 값을 남기지 않는다)', () async {
      await n.start();
      server.failing = {'/admin/attendance/shortfall'};
      await n.move(-1);
      expect(label(), '12월');
      expect(n.state.shortfall.status, LoadStatus.failed);
      expect(n.state.shortfall.data, isNull);
      expect(n.state.group.status, LoadStatus.ready);
      server
        ..failing = {}
        ..calls.clear();
      await n.retryShortfall();
      expect(server.calls, ['/admin/attendance/shortfall {date: 2026-12-06}']);
      expect(n.state.shortfall.status, LoadStatus.ready);
    });
  });

  group('늦은 응답', () {
    test('새로고침이 늦게 와도 옮긴 기간을 덮지 않는다', () async {
      await n.start();
      final gate = server.hold('/admin/attendance', '2026-12-10');
      final refresh = n.refresh();
      await pumpEventQueue();
      await n.move(-1);
      expect(label(), '12월');
      gate.complete();
      await refresh;
      expect(label(), '12월');
      expect(n.state.group.data!.period!.label, '12월');
    });

    test('구역 다시 시도가 늦게 와도 옮긴 기간을 덮지 않는다', () async {
      await n.start();
      final gate = server.hold('/admin/attendance/shortfall', '2026-12-10');
      final retry = n.retryShortfall();
      await pumpEventQueue();
      await n.move(-1);
      gate.complete();
      await retry;
      expect(n.state.shortfall.data!.first.period!.label, '12월');
    });

    test('조를 빨리 바꾸면 마지막에 고른 조가 남는다', () async {
      await n.start();
      final gate = server.hold('/admin/attendance', '2026-12-10', group: 3);
      final slow = n.selectGroup(3);
      await pumpEventQueue();
      await n.selectGroup(2);
      gate.complete();
      await slow;
      expect(n.state.selectedGroupId, 2);
      expect(n.state.group.data!.groupId, 2);
    });

    test('옮기는 중이나 새로고침 중에 조를 바꾸면 새 조의 값이 남는다', () async {
      await n.start();
      for (final run in [() => n.move(-1), n.refresh]) {
        n.state.selectedGroupId == 2 ? null : await n.selectGroup(2);
        final date = run == n.refresh ? n.state.date! : DateTime(2026, 12, 6);
        final gate = server.hold(
          '/admin/attendance',
          '2026-12-${date.day.toString().padLeft(2, '0')}',
          group: 2,
        );
        final old = run();
        await pumpEventQueue();
        await n.selectGroup(3);
        gate.complete();
        await old;
        expect(n.state.group.data!.groupId, 3);
        expect(label(), '12월');
        expect(n.state.moving, isFalse);
      }
    });

    test('화면을 닫은 뒤 온 응답은 무시한다', () async {
      final other = AttendanceNotifier();
      final start = other.start();
      other.dispose();
      await start;
    });
  });

  group('새로고침', () {
    test('보던 기간의 날짜로 다시 받고, 회차가 바뀌었으면 새 기간이 된다', () async {
      await n.start();
      server
        ..roundName = '이름 바꾼 회비'
        ..calls.clear();
      await n.refresh();
      expect(
        server.calls,
        contains('/admin/attendance/shortfall {date: 2026-12-10}'),
      );
      expect(label(), '이름 바꾼 회비');
    });

    test('같은 기간을 다시 받다가 실패하면 보던 값을 그대로 둔다', () async {
      await n.start();
      server.failing = {'/admin/attendance/shortfall'};
      await n.refresh();
      expect(n.state.shortfall.status, LoadStatus.ready);
      expect(n.state.shortfall.data, isNotEmpty);
      server.failing = {
        '/admin/attendance',
        '/admin/attendance/shortfall',
        '/admin/attendance/other-group',
      };
      await n.refresh();
      expect(n.state.phase, LoadStatus.ready);
      expect(n.state.moveFailures, 0, reason: '옮긴 것이 아니라 알리지 않는다');
    });
  });
}
