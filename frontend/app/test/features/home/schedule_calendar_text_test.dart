import 'package:app/core/design/colors.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/home/model/participation_model.dart';
import 'package:app/features/home/schedule_calendar_text.dart';
import 'package:flutter_test/flutter_test.dart';

/// 달력 화면의 계산과 문구 (화면 없이): 달 격자(해 넘김, 윤년, 6주 달, 월 경계, 요일 시작), 요약 문구, 투표 기간, 표시 모양
void main() {
  group('달 격자', () {
    int rows(int y, int m) => SmashCalendarMath.weeksOf(DateTime(y, m)).length;
    int startColumn(int y, int m) => SmashCalendarMath.weeksOf(
      DateTime(y, m),
    ).first.indexWhere((d) => d != null);

    test('줄 수: 4주 달(2026년 2월), 5주 달(2026년 12월), 6주 달(2026년 8월, 2025년 3월)', () {
      expect(rows(2026, 2), 4, reason: '2월 1일이 일요일이고 28일');
      expect(rows(2026, 12), 5);
      expect(rows(2026, 8), 6, reason: '8월 1일이 토요일이고 31일');
      expect(rows(2025, 3), 6, reason: '3월 1일이 토요일이고 31일');
    });

    test('윤년 2월은 29일까지 있다 (2028년)', () {
      final days = [
        for (final week in SmashCalendarMath.weeksOf(DateTime(2028, 2)))
          for (final d in week) ?d,
      ];
      expect(days.length, 29);
      expect(days.last, DateTime(2028, 2, 29));
      final plain = [
        for (final week in SmashCalendarMath.weeksOf(DateTime(2026, 2)))
          for (final d in week) ?d,
      ];
      expect(plain.last, DateTime(2026, 2, 28));
    });

    test('요일 시작: 일요일 시작 격자에서 1일이 놓이는 칸', () {
      expect(startColumn(2026, 2), 0, reason: '일요일');
      expect(startColumn(2026, 12), 2, reason: '화요일');
      expect(startColumn(2026, 8), 6, reason: '토요일');
      expect(startColumn(2026, 9), 2, reason: '화요일');
      expect(startColumn(2027, 1), 5, reason: '금요일');
    });

    test('월 경계: 첫날과 마지막 날이 정확하고 해를 넘기는 달도 맞다', () {
      for (final (y, m, last) in [
        (2026, 12, 31),
        (2027, 1, 31),
        (2026, 4, 30),
        (2026, 1, 31),
      ]) {
        final days = [
          for (final week in SmashCalendarMath.weeksOf(DateTime(y, m)))
            for (final d in week) ?d,
        ];
        expect(days.first, DateTime(y, m, 1));
        expect(days.last, DateTime(y, m, last));
      }
    });

    test('요청 기간의 마지막 날: 다음 달 0일로 구한다 (해 넘김, 윤년)', () {
      DateTime last(int y, int m) => DateTime(y, m + 1, 0);
      expect(last(2026, 12), DateTime(2026, 12, 31));
      expect(last(2028, 2), DateTime(2028, 2, 29));
      expect(last(2026, 2), DateTime(2026, 2, 28));
      expect(last(2026, 1), DateTime(2026, 1, 31));
    });
  });

  group('요약 문구', () {
    final now = DateTime(2026, 12, 9);
    MonthSummary s(int g, int n) => MonthSummary(
      year: 2026,
      month: 12,
      guaranteedCount: g,
      participatedCount: n,
    );

    test('달 이름: 이번 달, 같은 해의 다른 달, 다른 해', () {
      expect(ScheduleCalendarText.monthName(DateTime(2026, 12), now), '이번 달');
      expect(ScheduleCalendarText.monthName(DateTime(2026, 11), now), '11월');
      expect(
        ScheduleCalendarText.monthName(DateTime(2027, 1), now),
        '2027년 1월',
      );
      expect(
        ScheduleCalendarText.monthName(DateTime(2025, 12), now),
        '2025년 12월',
      );
    });

    test('진행 문구는 서버 숫자 그대로 "이번 달 N/M회 참여"', () {
      expect(ScheduleCalendarText.progress('이번 달', s(4, 2)), '이번 달 2/4회 참여');
      expect(ScheduleCalendarText.progress('11월', s(5, 5)), '11월 5/5회 참여');
      expect(ScheduleCalendarText.progress('이번 달', s(3, 0)), '이번 달 0/3회 참여');
    });

    test('채웠는가: 보장이 있고 참여가 그 이상일 때만 (0/0은 채운 것이 아니다)', () {
      expect(ScheduleCalendarText.isComplete(s(4, 4)), isTrue);
      expect(ScheduleCalendarText.isComplete(s(4, 5)), isTrue);
      expect(ScheduleCalendarText.isComplete(s(4, 3)), isFalse);
      expect(ScheduleCalendarText.isComplete(s(0, 0)), isFalse);
      expect(ScheduleCalendarText.isComplete(s(0, 2)), isFalse);
    });

    test('진행 막대 비율은 0과 1 사이이다', () {
      expect(ScheduleCalendarText.fraction(s(4, 2)), 0.5);
      expect(ScheduleCalendarText.fraction(s(4, 9)), 1.0);
      expect(ScheduleCalendarText.fraction(s(0, 3)), 0.0);
      expect(ScheduleCalendarText.fraction(s(5, 0)), 0.0);
    });

    test('문구는 해요체이고 SUITE가 못 그리는 글자와 "특수문자", 옛 용어가 없다', () {
      final all = [
        ScheduleCalendarText.complete('이번 달'),
        ScheduleCalendarText.noGuarantee('이번 달', hasGroup: true),
        ScheduleCalendarText.noGuarantee('이번 달', hasGroup: false),
        ScheduleCalendarText.noRecords('이번 달'),
        ScheduleCalendarText.carryoverNote(DateTime(2026, 12, 2)),
        ScheduleCalendarText.countOnly('이번 달', s(0, 1)),
      ];
      for (final t in all) {
        expect(RegExp('[–—•～✔✕›‹▾]').hasMatch(t), isFalse, reason: t);
        expect(t, isNot(contains('회원')), reason: t);
        expect(t, isNot(contains('구성원')), reason: t);
      }
      expect(all[0], '이번 달 활동을 모두 채웠어요');
      expect(all[1], '이번 달에는 채울 정규 활동이 없어요.');
      expect(all[2], '이번 달에는 채울 정규 활동이 없어요. 조가 정해지면 정규 활동이 보여요.');
      expect(all[3], '이번 달에는 참여 기록이 없어요');
      expect(all[4], '12월 2일 활동을 대신했어요');
    });
  });

  group('날짜 목록 문구', () {
    MyParticipation p(
      ParticipationKind kind, {
      DateTime? target,
      String slot = '1-3시',
    }) => MyParticipation(
      activityId: 1,
      date: DateTime(2026, 12, 10),
      groupLabel: '목 1-3시',
      timeSlotLabel: slot,
      kind: kind,
      carryoverTargetDate: target,
    );

    test('참여, 타조참, 이월의 한 줄 설명', () {
      expect(
        ScheduleCalendarText.participationNote(p(ParticipationKind.regular)),
        '1-3시 · 참여',
      );
      expect(
        ScheduleCalendarText.participationNote(p(ParticipationKind.otherGroup)),
        '1-3시 · 타조참',
      );
      expect(
        ScheduleCalendarText.participationNote(
          p(ParticipationKind.carryover, target: DateTime(2026, 12, 11)),
        ),
        '1-3시 · 이월 · 12월 11일 활동을 대신했어요',
      );
    });

    test('시간대가 비어 있으면 종류만', () {
      expect(
        ScheduleCalendarText.participationNote(
          p(ParticipationKind.regular, slot: ''),
        ),
        '참여',
      );
    });

    test('날짜 제목은 "12월 9일 수요일"', () {
      expect(
        ScheduleCalendarText.dayTitle(DateTime(2026, 12, 9)),
        '12월 9일 수요일',
      );
      expect(
        ScheduleCalendarText.dayTitle(DateTime(2026, 12, 6)),
        '12월 6일 일요일',
      );
      expect(ScheduleCalendarText.dayTitle(DateTime(2027, 1, 1)), '1월 1일 금요일');
    });
  });

  group('투표 기간', () {
    test('만든 날부터 마감일까지이고, 마감일이 없으면 만든 날 하루(마감일이 아니다)', () {
      final withEnd = ScheduleCalendarText.pollPeriod(
        galleryPoll(
          id: 7,
          createdAt: '2026-12-07T10:00:00',
          closedAt: '2026-12-14T14:00:00',
        ),
      );
      expect(withEnd.start, DateTime(2026, 12, 7));
      expect(withEnd.end, DateTime(2026, 12, 14));
      expect(withEnd.endIsDeadline, isTrue);
      expect(withEnd.colorIndex, 7 % SmashColors.pollBandColors.length);

      final noEnd = ScheduleCalendarText.pollPeriod(
        galleryPoll(id: 8, createdAt: '2026-12-07T23:59:00', closedAt: null),
      );
      expect(noEnd.start, DateTime(2026, 12, 7));
      expect(noEnd.end, DateTime(2026, 12, 7));
      expect(noEnd.endIsDeadline, isFalse);
    });

    test('띠 색은 같은 투표면 항상 같다 (목록 순서와 상관없다)', () {
      final a = ScheduleCalendarText.pollPeriod(galleryPoll(id: 3));
      final b = ScheduleCalendarText.pollPeriod(galleryPoll(id: 3));
      expect(a.colorIndex, b.colorIndex);
    });

    test('periodCovers는 양 끝 날짜를 포함한다', () {
      final period = ScheduleCalendarText.pollPeriod(
        galleryPoll(
          createdAt: '2026-12-07T10:00:00',
          closedAt: '2026-12-09T10:00:00',
        ),
      );
      expect(
        ScheduleCalendarText.periodCovers(period, DateTime(2026, 12, 6)),
        isFalse,
      );
      expect(
        ScheduleCalendarText.periodCovers(period, DateTime(2026, 12, 7)),
        isTrue,
      );
      expect(
        ScheduleCalendarText.periodCovers(period, DateTime(2026, 12, 9)),
        isTrue,
      );
      expect(
        ScheduleCalendarText.periodCovers(period, DateTime(2026, 12, 10)),
        isFalse,
      );
    });
  });

  group('표시 모양', () {
    test('종류마다 모양이 모두 다르다 (색만으로 구분하지 않는다)', () {
      final shapes = ScheduleMarks.legend.map((m) => m.shape).toSet();
      expect(shapes.length, ScheduleMarks.legend.length);
    });

    test('참여 표시는 투표의 청록과 성공 초록을 쓰지 않는다', () {
      for (final m in [
        ScheduleMarks.regular,
        ScheduleMarks.carryover,
        ScheduleMarks.otherGroup,
      ]) {
        expect(m.color, isNot(SmashColors.poll));
        expect(m.color, isNot(SmashColors.pollBar));
        expect(m.color, isNot(SmashColors.pollTint));
        expect(m.color, isNot(SmashColors.success));
      }
    });

    test('종류별 표시 이름이 글자로 있다', () {
      expect(ScheduleMarks.legend.map((m) => m.label), [
        '참여',
        '이월',
        '타조참',
        '행사',
      ]);
      expect(
        ScheduleMarks.of(ParticipationKind.regular),
        ScheduleMarks.regular,
      );
      expect(
        ScheduleMarks.of(ParticipationKind.carryover),
        ScheduleMarks.carryover,
      );
      expect(
        ScheduleMarks.of(ParticipationKind.otherGroup),
        ScheduleMarks.otherGroup,
      );
    });
  });
}
