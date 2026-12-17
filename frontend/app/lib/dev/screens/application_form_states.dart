import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../features/application_form/application_form_manage_page.dart';
import '../../features/application_form/form_models.dart';
import '../../features/application_form/form_sheets.dart';
import '../../features/application_form/form_provider.dart';
import '../../features/auth/model/auth_model.dart';
import '../../features/home/provider/auth_provider.dart';
import '../../features/applications/form_accept_status.dart';
import 'fake_application_form.dart';
import 'fake_auth.dart';
import 'home_tab_states.dart';
import 'screen_entry.dart';

final UserInfo _admin = galleryAdminWithGroup;

FormQuestionItem _q(
  int id,
  String content,
  QuestionKind kind, {
  bool required = true,
  String? options,
}) => FormQuestionItem(
  id: id,
  content: content,
  kind: kind,
  isRequired: required,
  orderIndex: id - 1,
  options: options,
);

final List<FormQuestionItem> _few = [
  _q(1, '지원 동기를 알려 주세요', QuestionKind.multiline),
  _q(2, '운동 경험이 있나요?', QuestionKind.select, options: '있음, 없음, 모름'),
  _q(3, '하고 싶은 말이 있다면 적어 주세요', QuestionKind.text, required: false),
];

final List<FormQuestionItem> _many = [
  for (var i = 1; i <= 12; i++)
    _q(
      i,
      '질문 $i번: 스매시 활동에서 가장 기대하는 것을 자세히 적어 주세요',
      i % 3 == 0 ? QuestionKind.select : QuestionKind.multiline,
      required: i % 4 != 0,
      options: i % 3 == 0 ? '배드민턴, 탁구, 둘 다' : null,
    ),
];

ApplicationFormData _form({
  bool active = true,
  FormAvailability? availability,
  List<FormQuestionItem>? questions,
  String? start = '2026-12-01T09:00:00',
  String? end = '2026-12-20T18:00:00',
}) => ApplicationFormData(
  id: 3,
  isActive: active,
  availability: availability,
  questions: questions ?? _few,
  startDate: start,
  endDate: end,
);

FormManagementState _ready(
  ApplicationFormData form, {
  ApplicationCounts? counts = const ApplicationCounts(total: 24, pending: 9),
  bool busy = false,
}) => FormManagementState(
  phase: FormPhase.ready,
  form: form,
  counts: counts,
  busy: busy,
  serverToday: DateTime(2026, 12, 16),
);

final DioException _notFound = DioException(
  requestOptions: RequestOptions(path: '/x'),
  type: DioExceptionType.badResponse,
  response: Response(
    requestOptions: RequestOptions(path: '/x'),
    statusCode: 404,
  ),
);

final _preset = Provider<ApplicationFormPreset?>((ref) => null);

List<Override> _overrides(
  FormManagementState s, {
  ApplicationFormPreset? preset,
  FormWriteResult result = FormWriteResult.done,
}) => [
  authProvider.overrideWith(
    (ref) => FakeAuthNotifier(initial: AuthState(user: _admin)),
  ),
  formManagementProvider.overrideWith(
    (ref) => FakeFormManagementNotifier(initial: s, result: result),
  ),
  _preset.overrideWithValue(preset),
];

final applicationFormScreenEntry = ScreenEntry(
  name: '지원서 양식 관리 (S9-3)',
  description:
      '지원자가 쓰는 지원서의 질문과 기간을 정하고 새 학기 양식을 만든다. 위에서부터 지금 양식 요약(접수 중인지 마감인지, 질문 수, 받은 지원서 수, 지원 기간), 지원 화면 주소(복사와 QR), 질문 목록(위로, 아래로, 지우기), 새 양식 만들기. 접수 열기와 마감은 지원서 관리 화면에 있다. 서버에 질문을 고치는 기능이 없어서 바꾸려면 지우고 다시 추가한다',
  path: '/admin/application-form',
  builder: (_) => Theme(
    data: AppTheme.dark(),
    child: Consumer(
      builder: (context, ref, _) =>
          ApplicationFormManagePage(preset: ref.watch(_preset)),
    ),
  ),
  states: [
    ScreenState('접수 중 (질문 3개)', overrides: _overrides(_ready(_form()))),
    ScreenState(
      '접수 꺼짐 (기간 없음)',
      overrides: _overrides(
        _ready(_form(active: false, start: null, end: null)),
      ),
    ),
    ScreenState(
      '접수 꺼짐 (INACTIVE, 기간 저장됨)',
      overrides: _overrides(
        _ready(
          _form(
            active: false,
            start: '2026-12-20T00:00:00',
            end: '2026-12-26T00:00:00',
          ),
        ),
      ),
    ),
    ScreenState(
      '접수 예정 (NOT_STARTED, 토글 켜짐)',
      overrides: _overrides(
        _ready(
          _form(
            availability: FormAvailability.notStarted,
            start: '2026-12-20T00:00:00',
            end: '2026-12-26T00:00:00',
          ),
        ),
      ),
    ),
    ScreenState(
      '접수 종료 (ENDED, 토글 꺼진 모양)',
      overrides: _overrides(
        _ready(
          _form(
            availability: FormAvailability.ended,
            start: '2026-12-01T09:00:00',
            end: '2026-12-10T18:00:00',
          ),
        ),
      ),
    ),
    ScreenState(
      '질문 추가 시트 (접수 예정: 접수 중 안내 없음)',
      overrides: _overrides(
        _ready(
          _form(
            availability: FormAvailability.notStarted,
            start: '2026-12-20T00:00:00',
          ),
        ),
        preset: const ApplicationFormPreset(openAdd: true),
      ),
    ),
    ScreenState(
      '접수 끄기 확인 시트 (접수 중, 기간 저장됨)',
      overrides: _overrides(
        _ready(_form()),
        preset: const ApplicationFormPreset(openConfirm: 'close'),
      ),
    ),
    ScreenState(
      '접수 끄기 확인 시트 (접수 예정)',
      overrides: _overrides(
        _ready(
          _form(
            availability: FormAvailability.notStarted,
            start: '2026-12-20T00:00:00',
            end: '2026-12-26T00:00:00',
          ),
        ),
        preset: const ApplicationFormPreset(openConfirm: 'close'),
      ),
    ),
    ScreenState(
      '언제까지 더 받을까요? 시트 (접수 종료)',
      overrides: _overrides(
        _ready(
          _form(
            availability: FormAvailability.ended,
            start: '2026-12-01T09:00:00',
            end: '2026-12-10T18:00:00',
          ),
        ),
        preset: const ApplicationFormPreset(openReopen: true),
      ),
    ),
    ScreenState(
      '기간 시트 (접수도 함께 켜기 켜짐)',
      overrides: _overrides(
        _ready(
          _form(
            active: false,
            start: '2026-12-20T00:00:00',
            end: '2026-12-26T00:00:00',
          ),
        ),
        preset: const ApplicationFormPreset(openPeriod: true),
      ),
    ),
    ScreenState(
      '기간 시트 (접수도 함께 켜기 꺼짐)',
      overrides: _overrides(
        _ready(
          _form(
            active: false,
            start: '2026-12-20T00:00:00',
            end: '2026-12-26T00:00:00',
          ),
        ),
        preset: const ApplicationFormPreset(
          openPeriod: true,
          periodAlsoOpen: false,
        ),
      ),
    ),
    ScreenState(
      '기간 시트 (마감 직접 시각 선택 17:00)',
      overrides: _overrides(
        _ready(
          _form(
            active: false,
            start: '2026-12-20T00:00:00',
            end: '2026-12-25T17:00:00',
          ),
        ),
        preset: const ApplicationFormPreset(openPeriod: true),
      ),
    ),
    ScreenState(
      '기간 시트 (접수 중: 함께 켜기 없음, 기존 18:00 마감)',
      overrides: _overrides(
        _ready(_form()),
        preset: const ApplicationFormPreset(openPeriod: true),
      ),
    ),
    ScreenState(
      '질문 삭제 오류 안내 (답변이 있는 질문, 409 QUESTION_HAS_ANSWERS)',
      overrides: _overrides(
        _ready(_form()),
        preset: const ApplicationFormPreset(snack: questionHasAnswersMessage),
      ),
    ),
    ScreenState(
      '질문 없음',
      overrides: _overrides(_ready(_form(questions: const []))),
    ),
    ScreenState(
      '질문 많음 (12개)',
      overrides: _overrides(_ready(_form(questions: _many))),
    ),
    ScreenState(
      '지원서 수를 못 받음',
      overrides: _overrides(_ready(_form(), counts: null)),
    ),
    ScreenState('불러오는 중', overrides: _overrides(const FormManagementState())),
    ScreenState(
      '불러오기 실패',
      overrides: _overrides(const FormManagementState(phase: FormPhase.failed)),
    ),
    ScreenState(
      '아직 만든 양식이 없음 (첫 양식 만들기)',
      overrides: _overrides(
        FormManagementState(phase: FormPhase.failed, loadError: _notFound),
      ),
    ),
    ScreenState(
      '처리 중 (스위치와 단추 잠김)',
      overrides: _overrides(_ready(_form(), busy: true)),
    ),
    ScreenState(
      '질문 메뉴 (가운데 질문: 위로, 아래로, 지우기)',
      overrides: _overrides(
        _ready(_form()),
        preset: const ApplicationFormPreset(openMenuIndex: 1),
      ),
    ),
    ScreenState(
      '질문 메뉴 (첫 질문: 아래로, 지우기)',
      overrides: _overrides(
        _ready(_form()),
        preset: const ApplicationFormPreset(openMenuIndex: 0),
      ),
    ),
    ScreenState(
      '질문 지우기 확인 시트 (접수 중 안내)',
      overrides: _overrides(
        _ready(_form()),
        preset: const ApplicationFormPreset(openConfirm: 'delete'),
      ),
    ),
    ScreenState(
      '새 양식 만들기 확인 시트 (처리 대기 9건, 이전 질문 복사)',
      overrides: _overrides(
        _ready(_form()),
        preset: const ApplicationFormPreset(openConfirm: 'create'),
      ),
    ),
    ScreenState(
      '지원 접수 마감 확인 시트',
      overrides: _overrides(
        _ready(_form()),
        preset: const ApplicationFormPreset(openConfirm: 'close'),
      ),
    ),
    ScreenState(
      '지원 접수 열기 확인 시트',
      overrides: _overrides(
        _ready(_form(active: false)),
        preset: const ApplicationFormPreset(openConfirm: 'open'),
      ),
    ),
    ScreenState(
      '새 양식 만들기 확인 시트 (처리 대기 없음)',
      overrides: _overrides(
        _ready(_form(), counts: const ApplicationCounts(total: 24, pending: 0)),
        preset: const ApplicationFormPreset(openConfirm: 'create'),
      ),
    ),
    ScreenState(
      '새 양식 만들기 확인 시트 (지원서 수를 못 받음)',
      overrides: _overrides(
        _ready(_form(), counts: null),
        preset: const ApplicationFormPreset(openConfirm: 'create'),
      ),
    ),
    ScreenState(
      '질문 지우기 확인 시트 (접수 마감: 접수 중 안내 없음)',
      overrides: _overrides(
        _ready(_form(active: false)),
        preset: const ApplicationFormPreset(openConfirm: 'delete'),
      ),
    ),
    ScreenState(
      '질문 추가 시트 (접수 마감: 접수 중 안내 없음)',
      overrides: _overrides(
        _ready(_form(active: false)),
        preset: const ApplicationFormPreset(openAdd: true),
      ),
    ),
    ScreenState(
      '질문 추가 시트 (빈 입력)',
      overrides: _overrides(
        _ready(_form()),
        preset: const ApplicationFormPreset(openAdd: true),
      ),
    ),
    ScreenState(
      '질문 추가 시트 (입력 중, 하나 고르기)',
      overrides: _overrides(
        _ready(_form()),
        preset: const ApplicationFormPreset(
          openAdd: true,
          addPrefill: NewQuestionInput(
            content: '가장 좋아하는 운동은 무엇인가요?',
            kind: QuestionKind.select,
            isRequired: false,
            options: '배드민턴, 탁구, 둘 다',
          ),
        ),
      ),
    ),
    ScreenState(
      '질문 추가 시트 (검증 오류: 질문을 안 씀)',
      overrides: _overrides(
        _ready(_form()),
        preset: const ApplicationFormPreset(
          openAdd: true,
          addPrefill: NewQuestionInput(
            content: '',
            kind: QuestionKind.text,
            isRequired: true,
          ),
          addSubmitOnOpen: true,
        ),
      ),
    ),
    ScreenState(
      '질문 추가 시트 (검증 오류: 선택지가 하나)',
      overrides: _overrides(
        _ready(_form()),
        preset: const ApplicationFormPreset(
          openAdd: true,
          addPrefill: NewQuestionInput(
            content: '운동 경험이 있나요?',
            kind: QuestionKind.select,
            isRequired: true,
            options: '있음',
          ),
          addSubmitOnOpen: true,
        ),
      ),
    ),
    ScreenState(
      '질문 추가 시트 (저장 실패)',
      overrides: _overrides(
        _ready(_form()),
        result: FormWriteResult.failedRechecked,
        preset: const ApplicationFormPreset(
          openAdd: true,
          addPrefill: NewQuestionInput(
            content: '지원 동기를 알려 주세요',
            kind: QuestionKind.multiline,
            isRequired: true,
          ),
          addSubmitOnOpen: true,
        ),
      ),
    ),
    ScreenState(
      '지원 기간 시트',
      overrides: _overrides(
        _ready(_form()),
        preset: const ApplicationFormPreset(openPeriod: true),
      ),
    ),
    ScreenState(
      '지원 화면 주소와 QR 시트',
      overrides: _overrides(
        _ready(_form()),
        preset: const ApplicationFormPreset(openLink: true),
      ),
    ),
  ],
);
