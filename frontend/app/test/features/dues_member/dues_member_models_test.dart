import 'package:app/dev/screens/fake_my_dues.dart';
import 'package:app/features/dues_member/dues_member_messages.dart';
import 'package:app/features/dues_member/dues_member_models.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _json({Map<String, dynamic>? patch}) => {
  'roundId': 7,
  'name': '12월 회비',
  'startDate': '2026-12-01',
  'endDate': '2026-12-31',
  'dueDate': '2026-12-24',
  'today': '2026-12-22',
  'overdue': false,
  'sessionCount': 4,
  'baseFee': 5000,
  'perSessionFee': 2000,
  'amount': 13000,
  'level': 'NONE',
  'reverted': false,
  'myGroup': {'groupId': 3, 'dayOfWeek': 'MONDAY', 'timeSlot': 'SLOT_1'},
  'account': {
    'bankName': '기업은행',
    'accountNumber': '000-000-000000',
    'accountHolder': '가나다',
  },
  ...?patch,
};

void main() {
  group('MyDuesRound.tryFromJson (서버 필드 이름)', () {
    test('서버가 주는 모든 필드를 읽는다', () {
      final r = MyDuesRound.tryFromJson(_json())!;
      expect(r.roundId, 7);
      expect(r.name, '12월 회비');
      expect(r.dueDate, DateTime(2026, 12, 24));
      expect(r.today, DateTime(2026, 12, 22));
      expect(r.level, MyDuesLevel.none);
      expect(r.account!.bankName, '기업은행');
      expect(r.daysLeft, 2);
    });

    test('account가 null이면 계좌 없음', () {
      expect(
        MyDuesRound.tryFromJson(_json(patch: {'account': null}))!.account,
        isNull,
      );
    });

    test('level 세 값과 모르는 값', () {
      for (final e in {
        'NONE': MyDuesLevel.none,
        'OPENED': MyDuesLevel.opened,
        'CONFIRMED': MyDuesLevel.confirmed,
      }.entries) {
        expect(
          MyDuesRound.tryFromJson(_json(patch: {'level': e.key}))!.level,
          e.value,
        );
      }
      expect(MyDuesRound.tryFromJson(_json(patch: {'level': 'X'})), isNull);
    });

    test('필드가 빠지거나 모양이 틀리면 null (한 항목이 목록을 깨지 않는다)', () {
      for (final key in [
        'roundId',
        'name',
        'dueDate',
        'today',
        'overdue',
        'amount',
        'reverted',
      ]) {
        final j = _json()..remove(key);
        expect(MyDuesRound.tryFromJson(j), isNull, reason: key);
      }
      expect(
        MyDuesRound.tryFromJson(_json(patch: {'dueDate': '2026-02-30'})),
        isNull,
      );
      expect(MyDuesRound.tryFromJson('x'), isNull);
    });

    test('toString에 계좌번호가 나오지 않는다', () {
      final r = MyDuesRound.tryFromJson(_json())!;
      expect('$r ${r.account}', isNot(contains('000-000')));
    });
  });

  group('금액 풀이와 기한', () {
    test('금액이 기본 + 체육관비 × 횟수와 같을 때만 풀어 쓴다', () {
      expect(fakeDuesRound().hasBreakdown, isTrue);
      expect(
        DuesMemberMessages.breakdown(fakeDuesRound()),
        '기본 행사비 5,000원 + 체육관비 2,000원 × 4회',
      );
      expect(fakeDuesRound(amount: 12000).hasBreakdown, isFalse);
    });

    test('D-day는 서버의 오늘 기준이다', () {
      expect(DuesMemberMessages.due(fakeDuesRound()), '납부 기한 12월 24일 (D-2)');
      expect(
        DuesMemberMessages.due(fakeDuesRound(dueDate: DateTime(2026, 12, 22))),
        '납부 기한 12월 22일 (D-day)',
      );
      expect(
        DuesMemberMessages.due(fakeDuesRound(overdue: true)),
        '납부 기한이 지났어요',
      );
    });

    test('정렬: 기한이 빠른 것이 위', () {
      final a = fakeDuesRound(id: 1, dueDate: DateTime(2026, 12, 30));
      final b = fakeDuesRound(id: 2, dueDate: DateTime(2026, 12, 24));
      expect(sortMyDuesRounds([a, b]).map((r) => r.roundId), [2, 1]);
    });
  });

  group('계좌의 토스 은행 값', () {
    test('바꿀 수 있으면 짧은 이름, 없으면 null', () {
      expect(fakeDuesAccount.tossBank, '기업');
      expect(fakeDuesAccountUnknownBank.tossBank, isNull);
    });
  });

  group('MyDuesHistoryItem', () {
    test('서버 필드를 읽는다', () {
      final i = MyDuesHistoryItem.tryFromJson({
        'roundId': 1,
        'name': '10월 회비',
        'startDate': '2026-10-01',
        'endDate': '2026-10-31',
        'dueDate': '2026-10-24',
        'amount': 13000,
        'sessionCount': 4,
        'level': 'CONFIRMED',
      })!;
      expect(i.level, MyDuesLevel.confirmed);
      expect(DuesMemberMessages.historyStatus(i.level), '확인됨');
      expect(DuesMemberMessages.historyPeriod(i), '10월 1일 ~ 10월 31일, 4회');
    });
  });
}
