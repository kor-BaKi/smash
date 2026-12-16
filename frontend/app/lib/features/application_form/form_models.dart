// ignore_for_file: prefer_initializing_formals
import '../applications/form_accept_status.dart';

/// 질문 종류 (서버 값 TEXT / MULTILINE / SELECT)
enum QuestionKind {
  text('TEXT', '한 줄 글'),
  multiline('MULTILINE', '여러 줄 글'),
  select('SELECT', '하나 고르기');

  const QuestionKind(this.serverName, this.label);

  final String serverName;
  final String label;

  /// 서버가 모르는 새 종류를 주면 null이다 (그 질문은 건너뛴다)
  static QuestionKind? fromServer(Object? name) {
    for (final k in values) {
      if (k.serverName == name) return k;
    }
    return null;
  }
}

/// 지원서 양식의 질문 하나 (`GET /admin/application-form`의 `questions` 항목)
class FormQuestionItem {
  const FormQuestionItem({
    required this.id,
    required this.content,
    required this.kind,
    required this.isRequired,
    required this.orderIndex,
    this.options,
  });

  final int id;
  final String content;
  final QuestionKind kind;
  final bool isRequired;
  final int orderIndex;

  /// 하나 고르기의 선택지 ("있음,없음,모름")
  final String? options;

  /// 쉼표로 나눈 선택지 (빈 칸은 뺀다)
  List<String> get optionList => [
    for (final o in (options ?? '').split(','))
      if (o.trim().isNotEmpty) o.trim(),
  ];

  static FormQuestionItem? tryFromJson(Map<String, dynamic> json) {
    final kind = QuestionKind.fromServer(json['questionType']);
    if (kind == null) return null;
    return FormQuestionItem(
      id: json['id'] as int,
      content: (json['content'] ?? '') as String,
      kind: kind,
      isRequired: (json['isRequired'] ?? false) as bool,
      orderIndex: (json['orderIndex'] ?? 0) as int,
      options: json['options'] as String?,
    );
  }
}

/// 지금 지원서 양식 (서버는 가장 최근 양식 하나만 준다)
class ApplicationFormData {
  const ApplicationFormData({
    required this.id,
    required this.isActive,
    required this.questions,
    bool? accepting,
    FormAvailability? availability,
    this.startDate,
    this.endDate,
  }) : _accepting = accepting,
       _availability = availability;

  final int id;

  /// 임원이 켠 접수 스위치 값
  final bool isActive;

  final bool? _accepting;
  final FormAvailability? _availability;

  /// 서버가 판단한 실제 접수 상태 (받는 중, 꺼 둠, 시작 전, 마감 지남). 서버가 이전 버전이면 isActive와 accepting으로 대신한다
  FormAvailability get availability =>
      _availability ??
      FormAvailability.fallback(
        isActive: isActive,
        accepting: _accepting ?? isActive,
      );

  /// 지금 접수를 받는가 (availability가 OPEN)
  bool get accepting => availability == FormAvailability.open;
  final List<FormQuestionItem> questions;

  /// 서버가 준 "2026-12-20T18:00:00" 모양 그대로 (없으면 null)
  final String? startDate;
  final String? endDate;

  DateTime? get start => _parse(startDate);
  DateTime? get end => _parse(endDate);

  static DateTime? _parse(String? text) =>
      text == null ? null : DateTime.tryParse(text);

  static ApplicationFormData fromJson(Map<String, dynamic> json) {
    final questions = [
      for (final q in (json['questions'] as List?) ?? const [])
        ?FormQuestionItem.tryFromJson(q as Map<String, dynamic>),
    ]..sort((a, b) => a.orderIndex.compareTo(b.orderIndex));
    final accept = FormAvailability.parse(json);
    return ApplicationFormData(
      id: json['id'] as int,
      isActive: accept.isActive,
      availability: accept.availability,
      questions: questions,
      startDate: json['startDate'] as String?,
      endDate: json['endDate'] as String?,
    );
  }
}

/// 이 양식으로 받은 지원서 수 (지원서 목록에서 센다. 서버 양식 응답에는 없다)
class ApplicationCounts {
  const ApplicationCounts({required this.total, required this.pending});

  final int total;

  /// 처리 대기인 지원서
  final int pending;
}

/// 질문 추가 입력 (서버 계약의 값: 내용, 종류, 필수, 선택지)
class NewQuestionInput {
  const NewQuestionInput({
    required this.content,
    required this.kind,
    required this.isRequired,
    this.options = '',
  });

  final String content;
  final QuestionKind kind;
  final bool isRequired;

  /// 하나 고르기일 때 쉼표로 구분한 글자 그대로
  final String options;
}

/// 입력 형식 확인: 질문 내용은 비어 있지 않아야 하고, 하나 고르기는 선택지가 둘 이상이어야 한다
class QuestionRules {
  const QuestionRules._();

  static const contentRequired = '질문을 입력해 주세요.';
  static const optionsNeeded = '선택지를 쉼표로 나눠 두 개 이상 써 주세요.';

  static String? contentError(String text) =>
      text.trim().isEmpty ? contentRequired : null;

  static String? optionsError(QuestionKind kind, String text) {
    if (kind != QuestionKind.select) return null;
    final items = {
      for (final o in text.split(','))
        if (o.trim().isNotEmpty) o.trim(),
    };
    return items.length >= 2 ? null : optionsNeeded;
  }
}
