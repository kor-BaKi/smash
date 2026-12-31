import 'package:app/features/push/push_target.dart';
import 'package:flutter_test/flutter_test.dart';

/// 알림 데이터 → 이동 대상: 회비(DUES)와 학기(SEMESTER)는 홈이고, 모르는 종류는 대상이 없다
void main() {
  test('DUES와 SEMESTER는 홈 대상이다 (다른 데이터가 와도 같다)', () {
    for (final type in ['DUES', 'SEMESTER']) {
      expect(PushTarget.fromData({'type': type}), const HomePushTarget());
      expect(
        PushTarget.fromData({'type': type, 'roundId': '3', 'x': 1}),
        const HomePushTarget(),
      );
    }
  });

  test('홈 대상끼리는 같고, 다른 종류와는 다르다', () {
    expect(const HomePushTarget(), const HomePushTarget());
    expect(const HomePushTarget() == const HomePushTarget(), isTrue);
    expect(
      PushTarget.fromData({'type': 'ACTIVITY', 'activityId': '1'}),
      isNot(const HomePushTarget()),
    );
  });

  test('모르는 종류와 type이 없는 데이터는 대상이 없다 (기존 그대로)', () {
    expect(PushTarget.fromData({'type': 'SOMETHING_NEW'}), isNull);
    expect(PushTarget.fromData(<String, Object?>{}), isNull);
  });

  test('POLL, ACTIVITY, SETTLEMENT는 기존 대상 그대로이다', () {
    expect(PushTarget.fromData({'type': 'POLL', 'pollId': '5'}), isNotNull);
    expect(
      PushTarget.fromData({'type': 'ACTIVITY', 'activityId': '1'}),
      isNotNull,
    );
    expect(
      PushTarget.fromData({
        'type': 'SETTLEMENT',
        'activityId': '1',
        'transportGroupId': '2',
      }),
      isNotNull,
    );
  });
}
