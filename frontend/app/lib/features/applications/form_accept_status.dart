import 'package:flutter/material.dart';

import '../../core/design/components/components.dart';
import '../../core/design/tokens.dart';

/// 지원 접수의 실제 상태 네 가지. 서버가 판단해서 준 `availability` 값 그대로이다 (앱은 자기 시계로 기간을 판단하지 않는다):
/// - OPEN: 접수 중 (켜져 있고 기간 안)
/// - INACTIVE: 임원이 스위치를 꺼 둠 (기간이 있어도 꺼짐이 우선)
/// - NOT_STARTED: 켜져 있는데 시작 시각 전
/// - ENDED: 켜져 있는데 마감 시각 이후 (서버의 isActive는 true일 수 있다)
///
/// 서버가 이전 버전이라 `availability`가 없으면 `isActive`와 `accepting`으로 대신한다 (호환)
enum FormAvailability {
  open('OPEN'),
  inactive('INACTIVE'),
  notStarted('NOT_STARTED'),
  ended('ENDED');

  const FormAvailability(this.serverName);

  final String serverName;

  /// 서버 값을 읽는다. 모르는 값이면 null이다
  static FormAvailability? fromServer(Object? value) {
    for (final a in values) {
      if (a.serverName == value) return a;
    }
    return null;
  }

  /// 이전 서버(availability가 없음)의 `isActive`와 `accepting`으로 정한다.
  /// 받는 중이면 OPEN, 꺼져 있으면 INACTIVE, 켜져 있는데 받지 않으면 시작 전인지 마감이 지났는지 알 수 없으므로 ENDED로 본다
  /// (마감을 다시 정하는 흐름으로 이어지므로 어느 쪽이든 안전하다)
  static FormAvailability fallback({
    required bool isActive,
    required bool accepting,
  }) {
    if (accepting) return FormAvailability.open;
    return isActive ? FormAvailability.ended : FormAvailability.inactive;
  }

  /// 서버 응답에서 읽는다. `availability`가 없거나 모르는 값이면 `isActive`와 `accepting`으로 대신하고,
  /// `accepting`도 없으면 `isActive`를 쓴다
  static ({bool isActive, bool accepting, FormAvailability availability}) parse(
    Map<String, dynamic> json,
  ) {
    final active = json['isActive'] is bool ? json['isActive'] as bool : false;
    final accepting = json['accepting'] is bool
        ? json['accepting'] as bool
        : active;
    final availability =
        fromServer(json['availability']) ??
        fallback(isActive: active, accepting: accepting);
    return (
      isActive: active,
      accepting: availability == FormAvailability.open,
      availability: availability,
    );
  }

  /// 스위치가 켜진 모양인가 (OPEN과 NOT_STARTED). ENDED는 서버의 isActive가 true여도 꺼진 모양으로 그린다
  bool get switchOn => this == open || this == notStarted;

  /// 알약의 글자. 접수 예정은 시작 시각을 함께 보인다 (시작 시각은 서버가 준 값이다)
  String pillLabel([DateTime? start]) => switch (this) {
    open => '접수 중',
    inactive => '접수 꺼짐',
    notStarted => start == null ? '접수 예정' : '접수 예정 · ${shortDateTime(start)}부터',
    ended => '접수 종료',
  };

  IconData get icon => switch (this) {
    open => Icons.lock_open_outlined,
    inactive => Icons.lock_outline,
    notStarted => Icons.schedule,
    ended => Icons.event_busy_outlined,
  };

  /// "지원 접수" 스위치 아래 설명
  String get switchDescription => switch (this) {
    open => '지금 지원서를 받고 있어요.',
    inactive => '지금은 접수를 꺼 뒀어요.',
    notStarted => '시작 시각이 되면 지원서를 받아요.',
    ended => '접수 기간이 끝났어요.',
  };
}

String _two(int n) => n.toString().padLeft(2, '0');

/// "12/20" (연도와 요일 없이)
String shortDate(DateTime d) => '${d.month}/${d.day}';

const _weekdays = ['월', '화', '수', '목', '금', '토', '일'];

/// "12/20(토)" (연도 없이, 요일을 붙인다). 기간 줄과 기간 시트가 쓴다
String shortDateWd(DateTime d) =>
    '${shortDate(d)}(${_weekdays[d.weekday - 1]})';

/// "12/20(토) 09:00"
String shortDateTimeWd(DateTime d) =>
    '${shortDateWd(d)} ${_two(d.hour)}:${_two(d.minute)}';

/// "12/20 09:00"
String shortDateTime(DateTime d) =>
    '${shortDate(d)} ${_two(d.hour)}:${_two(d.minute)}';

bool _isMidnight(DateTime d) =>
    d.hour == 0 && d.minute == 0 && d.second == 0 && d.millisecond == 0;

/// 마감을 날짜로 고르면 "그날 끝까지"를 뜻한다. 저장할 때는 다음 날 00:00으로 보낸다 (시간대 표시 없이 지금 방식 그대로)
DateTime deadlineFromDay(DateTime day) =>
    DateTime(day.year, day.month, day.day + 1);

/// 저장된 마감이 날짜 단위(00:00)인가. 그렇다면 "전날 끝까지"로 읽는다
bool isDayEndDeadline(DateTime end) => _isMidnight(end);

/// 날짜 단위 마감이 가리키는 날 (저장된 다음 날 00:00의 전날). 날짜 단위가 아니면 마감 시각의 날짜
DateTime deadlineDay(DateTime end) => _isMidnight(end)
    ? DateTime(end.year, end.month, end.day - 1)
    : DateTime(end.year, end.month, end.day);

/// 마감 표시: 날짜 단위(00:00)면 "12/25(금) 끝까지", 아니면 정확한 시각 "12/25(금) 17:00까지".
/// 직접 고른 시각은 00:00을 고를 수 없다 (00:00은 전날 끝까지와 같은 값이라 구분이 안 된다)
String deadlineLabel(DateTime end) => _isMidnight(end)
    ? '${shortDateWd(deadlineDay(end))} 끝까지'
    : '${shortDateTimeWd(end)}까지';

/// 시작 표시: 00:00이면 "12/20(토) 시작", 아니면 "12/20(토) 09:00 시작"
String startLabel(DateTime start) => _isMidnight(start)
    ? '${shortDateWd(start)} 시작'
    : '${shortDateTimeWd(start)} 시작';

/// 저장된 기간을 사실만 한 줄로 ("접수 기간 12/20 시작 ~ 12/25 끝까지"). 지났는지는 말하지 않는다. 기간이 없으면 null
String? periodSummary(DateTime? start, DateTime? end) {
  if (start == null && end == null) return null;
  if (start != null && end != null) {
    return '접수 기간 ${startLabel(start)} ~ ${deadlineLabel(end)}';
  }
  if (start != null) return '접수 기간 ${startLabel(start)}';
  return '접수 기간 ${deadlineLabel(end!)}';
}

/// 기간이 접수에 주는 영향 (기간 시트가 쓴다)
const periodHelp =
    '기간을 저장하면 접수가 함께 켜지고, 시작·마감 시각에 맞춰 자동으로 열리고 닫혀요. 접수 스위치로 언제든 멈출 수 있어요. 기간을 정하지 않으면 스위치로만 열고 닫아요.';

/// 접수 상태 알약: 아이콘과 글자를 함께 쓴다 (색만으로 구분하지 않는다)
class FormAcceptPill extends StatelessWidget {
  const FormAcceptPill({super.key, required this.availability, this.start});

  final FormAvailability availability;

  /// 접수 예정일 때 보일 시작 시각
  final DateTime? start;

  static SmashBadgeTone toneOf(FormAvailability a) => switch (a) {
    FormAvailability.open => SmashBadgeTone.info,
    FormAvailability.inactive => SmashBadgeTone.neutral,
    FormAvailability.notStarted => SmashBadgeTone.warning,
    FormAvailability.ended => SmashBadgeTone.neutral,
  };

  @override
  Widget build(BuildContext context) {
    final (background, foreground) = SmashBadge.colorsFor(toneOf(availability));
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(SmashRadius.full),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: SmashSpacing.sm,
          vertical: 2,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ExcludeSemantics(
              child: Icon(availability.icon, size: 14, color: foreground),
            ),
            const SizedBox(width: 4),
            Flexible(
              child: SmashLabel(
                availability.pillLabel(start),
                style: SmashText.caption.copyWith(
                  color: foreground,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
