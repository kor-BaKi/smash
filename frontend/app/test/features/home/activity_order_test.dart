import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/home/activity_order.dart';
import 'package:app/features/home/model/activity_model.dart';
import 'package:flutter_test/flutter_test.dart';

/// 오늘 활동의 시간대 순 정렬. 서버는 정렬 없이 주고 하루 활동은 많아야 둘이다 ("1-3시", "3-5시").
void main() {
  TodayActivity act(
    int id,
    String label, {
    bool mine = false,
    String date = '2026-11-26',
  }) {
    final a = galleryActivity(id: id, group: label, mine: mine);
    return TodayActivity(
      activityId: a.activityId,
      activityDate: date,
      groupId: a.groupId,
      groupLabel: a.groupLabel,
      activityType: a.activityType,
      isMyGroup: a.isMyGroup,
      availableButtons: a.availableButtons,
      voteClosed: a.voteClosed,
    );
  }

  List<int> ids(List<TodayActivity> l) => [for (final a in l) a.activityId];

  group('timeSlotStart: 서버가 준 조 이름에서 시간대 시작 시각을 읽는다', () {
    test('실제 서버 이름 "수 1-3시", "수 3-5시"', () {
      expect(timeSlotStart('수 1-3시'), 1);
      expect(timeSlotStart('수 3-5시'), 3);
      expect(timeSlotStart('월 1-3시'), 1);
      expect(timeSlotStart('금 3-5시'), 3);
    });

    test('물결표와 공백이 있어도 읽는다', () {
      expect(timeSlotStart('수 1~3시'), 1);
      expect(timeSlotStart('수 3 - 5 시'), 3);
    });

    test('읽을 수 없는 이름은 null이다 (시간대를 만들어 내지 않는다)', () {
      expect(timeSlotStart('월 13:30 조'), isNull);
      expect(timeSlotStart(''), isNull);
      expect(timeSlotStart('조 이름'), isNull);
    });
  });

  group('sortTodayActivities', () {
    test('서버가 거꾸로 줘도 1-3시가 먼저, 3-5시가 나중이다', () {
      final sorted = sortTodayActivities([act(2, '수 3-5시'), act(1, '수 1-3시')]);
      expect(ids(sorted), [1, 2]);
    });

    test('이미 순서대로 오면 그대로다', () {
      expect(ids(sortTodayActivities([act(1, '수 1-3시'), act(2, '수 3-5시')])), [
        1,
        2,
      ]);
    });

    test('내 조 활동을 위로 올리지 않는다 (시간대 순서 고정)', () {
      final sorted = sortTodayActivities([
        act(1, '수 3-5시', mine: true),
        act(2, '수 1-3시'),
      ]);
      expect(ids(sorted), [2, 1]);
      expect(sorted.first.isMyGroup, isFalse);
    });

    test('같은 시간대가 둘 이상이면 활동 번호가 작은 것이 먼저다 (서버가 준 순서와 상관없이 같은 결과)', () {
      final a = act(7, '수 1-3시');
      final b = act(3, '수 1-3시', mine: true);
      final c = act(5, '수 3-5시');
      expect(ids(sortTodayActivities([a, b, c])), [3, 7, 5]);
      expect(ids(sortTodayActivities([c, b, a])), [3, 7, 5]);
      expect(ids(sortTodayActivities([b, c, a])), [3, 7, 5]);
    });

    test('읽을 수 없는 이름은 맨 뒤로 가고 그들끼리는 활동 번호 순이다', () {
      final sorted = sortTodayActivities([
        act(9, '이름 모를 조'),
        act(4, '수 3-5시'),
        act(8, '또 다른 조'),
        act(1, '수 1-3시'),
      ]);
      expect(ids(sorted), [1, 4, 8, 9]);
    });

    test('날짜가 다르면 날짜가 먼저다', () {
      final sorted = sortTodayActivities([
        act(1, '수 1-3시', date: '2026-11-27'),
        act(2, '수 3-5시', date: '2026-11-26'),
      ]);
      expect(ids(sorted), [2, 1]);
    });

    test('같은 값이면 원래 순서를 지킨다 (안정 정렬)', () {
      // 활동 번호까지 같은 가짜 입력: 원래 순서가 유지된다
      final first = act(1, '수 1-3시', mine: true);
      final second = act(1, '수 1-3시');
      final sorted = sortTodayActivities([first, second]);
      expect(sorted.first, same(first));
      expect(sorted.last, same(second));
    });

    test('원본 목록을 바꾸지 않고 새 목록을 돌려준다', () {
      final input = [act(2, '수 3-5시'), act(1, '수 1-3시')];
      final sorted = sortTodayActivities(input);
      expect(ids(input), [2, 1]);
      expect(identical(sorted, input), isFalse);
    });

    test('빈 목록과 하나뿐인 목록', () {
      expect(sortTodayActivities(const []), isEmpty);
      expect(ids(sortTodayActivities([act(1, '수 3-5시')])), [1]);
    });
  });
}
