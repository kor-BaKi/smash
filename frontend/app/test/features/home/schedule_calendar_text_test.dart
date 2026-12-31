import 'package:app/core/design/colors.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/home/model/guarantee_period.dart';
import 'package:app/features/home/model/participation_model.dart';
import 'package:app/features/home/schedule_calendar_text.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/guarantee_fixtures.dart';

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
    PeriodSummary s(int g, int n) => monthPeriod(2026, 12, g, n);

    test('달 이름: 이번 달, 같은 해의 다른 달, 다른 해. 서버의 오늘을 모르면 달 이름만', () {
      String name(DateTime m) => ScheduleCalendarText.monthName(m, now);
      expect(name(DateTime(2026, 12)), '이번 달');
      expect(name(DateTime(2026, 11)), '11월');
      expect(name(DateTime(2027, 1)), '2027년 1월');
      expect(name(DateTime(2025, 12)), '2025년 12월');
      expect(ScheduleCalendarText.monthName(DateTime(2026, 12), null), '12월');
    });

    test('횟수: 진행, 다 채움, 더 채움, 보장 0회, 시작 전', () {
      String count(int g, int n) => ScheduleCalendarText.count(s(g, n), now);
      expect(count(4, 2), '2/4회 참여');
      expect(count(3, 0), '0/3회 참여');
      expect(count(4, 4), '4회를 모두 채웠어요');
      expect(count(4, 5), '4회를 모두 채우고 1회 더 참여했어요');
      expect(count(0, 1), '1회 참여');
      final later = monthPeriod(2027, 1, 4, 0);
      expect(ScheduleCalendarText.count(later, now), '시작 전 · 보장 4회');
      expect(ScheduleCalendarText.count(later, null), '0/4회 참여');
      expect(
        ScheduleCalendarText.count(monthPeriod(2027, 1, 4, 1), now),
        '1/4회 참여',
      );
      expect(
        ScheduleCalendarText.count(s(4, 0), DateTime(2026, 12, 1)),
        '0/4회 참여',
        reason: '시작일 당일은 시작한 것이다',
      );
    });

    test('지금 기간: 첫날과 마지막 날을 포함한다', () {
      bool at(int m, int d) =>
          ScheduleCalendarText.isCurrent(s(4, 0), DateTime(2026, m, d));
      expect(at(12, 1), isTrue);
      expect(at(12, 31), isTrue);
      expect(at(11, 30), isFalse);
      expect(
        ScheduleCalendarText.isCurrent(s(4, 0), DateTime(2027, 1, 1)),
        isFalse,
      );
      expect(ScheduleCalendarText.isCurrent(s(4, 0), null), isFalse);
    });

    test('스크린리더: 이름, 날짜 범위, 지금 기간, 횟수를 한 문장으로', () {
      expect(
        ScheduleCalendarText.spoken(s(4, 2), now),
        '12월, 12월 1일부터 12월 31일까지, 지금 기간, 4회 중 2회 참여',
      );
      expect(
        ScheduleCalendarText.spoken(monthPeriod(2027, 1, 4, 0), now),
        '2027년 1월, 2027년 1월 1일부터 2027년 1월 31일까지, 시작 전, 보장 4회',
      );
      expect(
        ScheduleCalendarText.spoken(s(10, 10), now),
        endsWith('10회를 모두 채웠어요'),
      );
    });

    test('기간 이름과 범위: 회차 이름은 그대로, 올해가 아닌 날짜에는 연도', () {
      final round = roundPeriod(
        DateTime(2026, 12, 7),
        DateTime(2027, 1, 15),
        5,
        1,
      ).period;
      expect(GuaranteePeriodText.name(round, now), '1차 회비');
      expect(GuaranteePeriodText.range(round, now), '12월 7일 ~ 2027년 1월 15일');
      final last = monthPeriod(2025, 12, 4, 4).period;
      expect(GuaranteePeriodText.name(last, now), '2025년 12월');
    });

    test('달 전체인가: 회차가 아니고 1일부터 말일까지일 때만', () {
      expect(s(4, 0).period.isWholeMonth, isTrue);
      expect(monthPeriod(2028, 2, 4, 0).period.isWholeMonth, isTrue);
      expect(
        roundPeriod(
          DateTime(2026, 12, 1),
          DateTime(2026, 12, 31),
          4,
          0,
        ).period.isWholeMonth,
        isFalse,
      );
      expect(
        GuaranteePeriod(
          start: DateTime(2026, 12, 16),
          end: DateTime(2026, 12, 31),
          label: '12월',
        ).isWholeMonth,
        isFalse,
      );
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

    test('문구는 SUITE가 못 그리는 글자와 옛 용어, 재촉하는 말이 없다', () {
      final all = [
        for (final (g, n) in [(4, 0), (4, 2), (4, 4), (4, 6), (0, 1)])
          ScheduleCalendarText.count(s(g, n), now),
        ScheduleCalendarText.nothingToFill('이번 달', hasGroup: true),
        ScheduleCalendarText.nothingToFill('이번 달', hasGroup: false),
        ScheduleCalendarText.carryoverNote(DateTime(2026, 12, 2)),
      ];
      for (final t in all) {
        expect(RegExp('[–—•～✔✕›‹▾]').hasMatch(t), isFalse, reason: t);
        expect(RegExp('회원|구성원|미달|부족|아직|못 ').hasMatch(t), isFalse, reason: t);
      }
      expect(all[5], '이번 달에는 채울 정규 활동이 없어요.');
      expect(all[6], '조가 정해지면 채울 활동 횟수가 여기에 보여요.');
      expect(all[7], '12월 2일 활동을 대신했어요');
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
