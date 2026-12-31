import 'dart:async';

import 'package:flutter/widgets.dart';

import '../free_period_admin/free_period_models.dart';
import '../semester_admin/semester_admin_models.dart';
import '../settlement/settlement_math.dart';
import 'dues_admin_messages.dart';
import 'dues_admin_models.dart';
import 'dues_admin_remote.dart';

/// 저장하면 부원에게 알림이 언제 가는가
enum DuesPush { none, now, later }

/// 회차 만들기와 (시작 전) 수정의 입력값과 미리보기.
///
/// - 횟수와 계산 금액은 미리보기(서버)의 값이다. 기간이나 요금이 바뀌면 입력이 [debounce] 동안 멈춘 뒤에 한 번만 다시 받고,
///   늦게 온 옛 응답은 버린다 ([_seq])
/// - 기간이나 요금이 바뀌면 직접 고친 금액을 지우고 [cleared]로 알린다. 자유활동을 고치고 돌아온 경우는 지우지 않는다
/// - 고치는 회차([original])는 저장된 금액을 "직접 고친 금액"으로 넣고 시작해서, 첫 미리보기의 계산 금액과 같은 것은 뺀다
class DuesRoundForm extends ChangeNotifier {
  DuesRoundForm({required this.remote, required this.today, this.original}) {
    final r = original;
    if (r != null) {
      start = r.start;
      end = r.end;
      due = r.due;
      payStart = r.payStart;
      name.text = r.name;
      _nameByHand = true;
      base.text = SettlementMath.formatNumber(r.baseFee);
      per.text = SettlementMath.formatNumber(r.perSessionFee);
      if (locked) {
        // 시작한 회차는 미리보기를 받지 않는다: 횟수는 저장된 값이고, 금액은 저장된 금액에서 시작한다
        preview = DuesPreview(
          days: [
            for (final a in r.amounts)
              DuesPreviewDay(
                day: a.day,
                sessionCount: a.sessionCount,
                amount: a.amount,
              ),
          ],
        );
      } else {
        overrides.addAll({for (final a in r.amounts) a.day: a.amount});
        _seeded = true;
      }
    }
    _baseFee = baseFee;
    _perFee = perFee;
    name.addListener(_nameChanged);
    base.addListener(_feeChanged);
    per.addListener(_feeChanged);
  }

  static const debounce = Duration(milliseconds: 500);

  final DuesAdminRemote remote;

  /// 서버의 오늘
  final DateTime today;
  final DuesRound? original;

  final name = TextEditingController();
  final base = TextEditingController(
    text: SettlementMath.formatNumber(DuesRules.defaultBaseFee),
  );
  final per = TextEditingController(
    text: SettlementMath.formatNumber(DuesRules.defaultPerSessionFee),
  );

  DateTime? start;
  DateTime? end;
  DateTime? due;

  /// 납부 시작일. 만들 때의 기본값은 서버의 오늘이다 (옛 서버의 회차를 고칠 때만 null)
  late DateTime? payStart = dayOnly(today);

  /// 등록된 학기 (받지 못했으면 null)
  List<AdminSemester>? semesters;

  /// 요일별로 직접 고친 금액
  final Map<DuesDay, int> overrides = {};

  /// 지금 입력에 맞는 미리보기 (다시 세는 중이면 null)
  DuesPreview? preview;
  bool previewFailed = false;

  /// 직접 고친 금액을 방금 지웠다
  bool cleared = false;

  /// 1단계의 빠진 칸 오류를 보인다 ("다음"을 누른 뒤)
  bool showErrors = false;

  bool _nameByHand = false;
  bool _fillingName = false;
  bool _seeded = false;
  int? _baseFee;
  int? _perFee;
  int _seq = 0;
  Timer? _timer;
  bool _disposed = false;

  bool get editing => original != null;

  /// 이미 시작한 회차(지난 회차 포함)라 기간과 요금을 바꿀 수 없다
  bool get locked =>
      original != null && original!.stageAt(today) != DuesRoundStage.upcoming;

  /// 납부가 시작된 회차는 납부 시작일을 바꿀 수 없다 (활동 기간의 [locked]와 따로다)
  bool get payStartLocked => original?.collectionStarted ?? false;

  /// 저장하면 알림이 언제 가는가. 이미 시작된 회차는 더 가지 않는다
  DuesPush get push {
    if (payStartLocked || payStart == null) return DuesPush.none;
    return payStart!.isAfter(dayOnly(today)) ? DuesPush.later : DuesPush.now;
  }

  // ------------------------------------------------------------ 입력

  void setStart(DateTime d) {
    if (locked || d == start) return;
    start = d;
    if (!_nameByHand) {
      _fillingName = true;
      name.text = DuesAdminMessages.defaultName(d);
      _fillingName = false;
    }
    _inputsChanged();
  }

  void setEnd(DateTime d) {
    if (locked || d == end) return;
    end = d;
    _inputsChanged();
  }

  void setDue(DateTime d) {
    due = d;
    notifyListeners();
  }

  void setPayStart(DateTime d) {
    if (payStartLocked || d == payStart) return;
    payStart = d;
    notifyListeners();
  }

  void _nameChanged() {
    if (_fillingName) return;
    if (start == null || name.text != DuesAdminMessages.defaultName(start!)) {
      _nameByHand = name.text.isNotEmpty;
    }
    notifyListeners();
  }

  void _feeChanged() {
    // 커서만 움직여도 불린다: 금액이 바뀐 때만 다시 센다
    if (baseFee == _baseFee && perFee == _perFee) return;
    _baseFee = baseFee;
    _perFee = perFee;
    _inputsChanged();
  }

  void _inputsChanged() {
    if (overrides.isNotEmpty) {
      overrides.clear();
      cleared = true;
    }
    _seeded = false;
    _seq++;
    preview = null;
    previewFailed = false;
    _timer?.cancel();
    if (canPreview) _timer = Timer(debounce, _fetchPreview);
    notifyListeners();
  }

  void setOverride(DuesDay day, int amount) {
    if (computedOf(day) == amount) {
      overrides.remove(day);
    } else {
      overrides[day] = amount;
    }
    cleared = false;
    notifyListeners();
  }

  void revert(DuesDay day) {
    overrides.remove(day);
    notifyListeners();
  }

  void revealErrors() {
    showErrors = true;
    notifyListeners();
  }

  void setSemesters(List<AdminSemester>? list) {
    if (_disposed) return;
    semesters = list;
    notifyListeners();
  }

  // ------------------------------------------------------------ 값과 검사

  int? get baseFee => SettlementMath.parseAmount(base.text);
  int? get perFee => SettlementMath.parseAmount(per.text);

  static String? feeError(int? fee) {
    if (fee == null) return DuesAdminMessages.feeRequired;
    return fee > DuesRules.maxAmount ? DuesAdminMessages.feeTooBig : null;
  }

  bool get feesOk => feeError(baseFee) == null && feeError(perFee) == null;

  DuesPeriodProblem get periodProblem => locked || start == null || end == null
      ? DuesPeriodProblem.none
      : checkDuesPeriod(start: start!, end: end!, today: today);

  bool get canPreview =>
      !locked &&
      start != null &&
      end != null &&
      periodProblem == DuesPeriodProblem.none &&
      feesOk;

  DuesSemesterFit get semesterFit =>
      locked ||
          start == null ||
          end == null ||
          periodProblem != DuesPeriodProblem.none
      ? DuesSemesterFit.unknown
      : duesSemesterFit(semesters, start!, end!);

  /// 고치는 회차 자신은 겹친 것이 아니다
  List<DuesRoundRef> get overlapping => [
    for (final r in preview?.overlapping ?? const <DuesRoundRef>[])
      if (r.id != original?.id) r,
  ];

  /// 앞 회차와 이 회차 사이에 빠진 활동일. 서버는 그 사이의 평일을 모두 주므로, 학기 밖 날짜(방학)와 활동이 없는 요일은 뺀다
  List<DateTime> get gapDays {
    final p = preview;
    if (p == null) return const [];
    final list = semesters;
    return [
      for (final d in p.gapWeekdays)
        if (p.days.any((x) => x.day.index == d.weekday - 1) &&
            (list == null ||
                list.isEmpty ||
                list.any((s) => !d.isBefore(s.start) && !d.isAfter(s.end))))
          d,
    ];
  }

  String? get nameError =>
      name.text.trim().isEmpty ? DuesAdminMessages.nameRequired : null;
  String? get startError =>
      start == null ? DuesAdminMessages.dateRequired : null;
  String? get endError => end == null
      ? DuesAdminMessages.dateRequired
      : switch (periodProblem) {
          DuesPeriodProblem.none => null,
          DuesPeriodProblem.endBeforeStart => DuesAdminMessages.endBeforeStart,
          DuesPeriodProblem.tooLong => DuesAdminMessages.tooLong,
          DuesPeriodProblem.alreadyEnded => DuesAdminMessages.alreadyEnded,
        };

  /// 이미 지난 기한도 바꾸지 않으면 그대로 둘 수 있다 (서버와 같다)
  String? get dueError {
    final d = due;
    if (d == null) return DuesAdminMessages.dateRequired;
    if (d.isBefore(dayOnly(today)) && d != original?.due) {
      return DuesAdminMessages.dueInPast;
    }
    return null;
  }

  String? get payStartError {
    final p = payStart;
    if (p == null || payStartLocked) return null;
    if (p.isBefore(dayOnly(today))) return DuesAdminMessages.payStartInPast;
    if (due != null && p.isAfter(due!)) {
      return DuesAdminMessages.payStartAfterDue;
    }
    return null;
  }

  bool get fieldsOk =>
      nameError == null &&
      startError == null &&
      endError == null &&
      payStartError == null &&
      dueError == null;

  /// 날짜를 바꾸기 전에는 다음으로 갈 수 없다
  bool get blocked =>
      overlapping.isNotEmpty ||
      semesterFit == DuesSemesterFit.outside ||
      noActivityDays;

  bool get noActivityDays => preview != null && preview!.days.isEmpty;

  bool get counting => canPreview && preview == null && !previewFailed;

  bool get readyToSave => fieldsOk && !blocked && preview != null;

  /// 만들자마자 시작한 회차가 된다 (기간을 바꾸거나 지울 수 없다)
  bool get startsNow => start != null && !start!.isAfter(dayOnly(today));

  bool get dirty {
    final r = original;
    if (r == null) {
      return start != null ||
          end != null ||
          due != null ||
          payStart != dayOnly(today) ||
          name.text.trim().isNotEmpty ||
          baseFee != DuesRules.defaultBaseFee ||
          perFee != DuesRules.defaultPerSessionFee;
    }
    return name.text.trim() != r.name ||
        start != r.start ||
        end != r.end ||
        due != r.due ||
        payStart != r.payStart ||
        baseFee != r.baseFee ||
        perFee != r.perSessionFee ||
        (preview != null &&
            r.amounts.any((a) => _known(a.day) && amountOf(a.day) != a.amount));
  }

  bool _known(DuesDay day) => preview!.days.any((d) => d.day == day);

  int? computedOf(DuesDay day) =>
      preview?.days.where((d) => d.day == day).firstOrNull?.amount;

  int amountOf(DuesDay day) => overrides[day] ?? computedOf(day) ?? 0;

  /// 고치는 회차에서 저장된 뒤로 횟수가 바뀐 요일의 저장된 횟수 (금액은 저장된 그대로일 때만)
  int? savedCountIfChanged(DuesPreviewDay d) {
    final saved = original?.amounts.where((a) => a.day == d.day).firstOrNull;
    if (saved == null || overrides[d.day] != saved.amount) return null;
    return saved.sessionCount == d.sessionCount ? null : saved.sessionCount;
  }

  /// 보낼 값. 만들 때는 직접 고친 요일만 보내고 나머지는 서버가 계산하게 둔다.
  /// 고칠 때는 화면에 보이는 금액을 모두 보낸다: 안 보낸 요일은 서버가 저장된 금액을 그대로 두어서, 계산 금액으로 되돌린 것이 빠진다
  DuesRoundDraft draft() => DuesRoundDraft(
    name: name.text.trim(),
    start: start!,
    end: end!,
    due: due!,
    payStart: payStart,
    baseFee: baseFee!,
    perSessionFee: perFee!,
    amounts: editing
        ? {for (final d in preview!.days) d.day: amountOf(d.day)}
        : {
            for (final d in preview!.days)
              if (overrides[d.day] != null) d.day: overrides[d.day]!,
          },
  );

  // ------------------------------------------------------------ 미리보기

  /// 바로 다시 센다 (열 때, 자유활동이나 학기를 고치고 돌아왔을 때, 다시 시도). 입력값과 직접 고친 금액은 그대로다
  Future<void> recount() async {
    if (_disposed || locked) return;
    _seq++;
    _timer?.cancel();
    preview = null;
    previewFailed = false;
    notifyListeners();
    if (canPreview) await _fetchPreview();
  }

  Future<void> _fetchPreview() async {
    final seq = ++_seq;
    try {
      final result = await remote.preview(
        start: start!,
        end: end!,
        baseFee: baseFee!,
        perSessionFee: perFee!,
      );
      if (_disposed || seq != _seq) return;
      preview = result;
      // 활동 요일에서 빠진 요일의 금액은 보낼 수 없다
      overrides.removeWhere((day, _) => !_known(day));
      if (_seeded) {
        overrides.removeWhere((day, amount) => computedOf(day) == amount);
        _seeded = false;
      }
    } catch (_) {
      if (_disposed || seq != _seq) return;
      previewFailed = true;
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    name.dispose();
    base.dispose();
    per.dispose();
    super.dispose();
  }
}
