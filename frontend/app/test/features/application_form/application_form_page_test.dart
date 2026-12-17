import '../../support/typing.dart';
import 'dart:async';

import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_application_form.dart';
import 'package:app/features/application_form/application_form_manage_page.dart';
import 'package:app/features/application_form/form_models.dart';
import 'package:app/features/applications/form_accept_status.dart';
import 'package:app/features/application_form/form_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/screen_pump.dart';

/// 지원서 양식 관리: 확인 없이는 호출이 가지 않음, 질문 메뉴(위로, 아래로, 지우기), 새 양식 확인, 질문 추가와 나가기 보호, 오류 안내
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadPretendard();
  });

  FormQuestionItem q(int id, String c, {QuestionKind k = QuestionKind.text}) =>
      FormQuestionItem(
        id: id,
        content: c,
        kind: k,
        isRequired: true,
        orderIndex: id - 1,
      );

  ApplicationFormData form({bool active = true, List<FormQuestionItem>? qs}) =>
      ApplicationFormData(
        id: 3,
        isActive: active,
        questions: qs ?? [q(1, '첫 질문'), q(2, '둘째 질문'), q(3, '셋째 질문')],
        startDate: '2026-12-01T09:00:00',
        endDate: '2026-12-20T18:00:00',
      );

  FormManagementState ready(
    ApplicationFormData f, {
    ApplicationCounts? counts = const ApplicationCounts(total: 24, pending: 9),
    bool busy = false,
    DateTime? today,
  }) => FormManagementState(
    phase: FormPhase.ready,
    form: f,
    counts: counts,
    busy: busy,
    serverToday: today,
  );

  Future<FakeFormManagementNotifier> open(
    WidgetTester tester,
    FormManagementState state, {
    FormWriteResult result = FormWriteResult.done,
    double width = 390,
    bool settle = true,
    bool? periodSaved,
  }) async {
    tester.view.physicalSize = Size(width, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final fake = FakeFormManagementNotifier(
      initial: state,
      result: result,
      periodSaved: periodSaved,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [formManagementProvider.overrideWith((r) => fake)],
        child: const MaterialApp(home: ApplicationFormManagePage()),
      ),
    );
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }
    fake.calls.clear();
    return fake;
  }

  Finder button(String label) => find.widgetWithText(SmashButton, label);
  Finder sheetSwitch(String label) => find.descendant(
    of: find.widgetWithText(SmashSwitchRow, label),
    matching: find.byType(Switch),
  );

  Finder inSheet(Finder f) =>
      find.descendant(of: find.byType(SmashSheetFrame), matching: f);

  Future<void> tapMenu(WidgetTester tester, int number) async {
    final card = find.ancestor(
      of: find.text(_names[number - 1]),
      matching: find.byType(SmashPanel),
    );
    await tester.tap(
      find.descendant(of: card.first, matching: find.byIcon(Icons.more_vert)),
    );
    await tester.pumpAndSettle();
  }

  group('화면', () {
    testWidgets('상태, 질문 수, 지원서 수, 기간, 지원 주소가 보인다', (tester) async {
      await open(tester, ready(form()));
      expect(find.text('지금 양식'), findsOneWidget);
      expect(find.text('접수 중'), findsOneWidget);
      expect(find.text('질문 3개'), findsWidgets);
      expect(find.text('받은 지원서 24건, 처리 대기 9건'), findsOneWidget);
      expect(find.text('마감 12/20(일) 18:00까지'), findsOneWidget);
      expect(find.text('주소 복사'), findsOneWidget);
      expect(find.textContaining('이름, 학번, 학과, 전화번호, 희망 활동 시간'), findsOneWidget);
      expect(find.textContaining('폼'), findsNothing);
    });

    testWidgets('마감 상태는 글자와 아이콘으로 구분되고 접수 열기 위치를 알린다', (tester) async {
      await open(tester, ready(form(active: false)));
      expect(find.text('접수 꺼짐'), findsOneWidget);
      expect(find.byIcon(Icons.lock_outline), findsWidgets);
      expect(find.textContaining('기간을 정하지 않으면 스위치로만 열고 닫아요'), findsOneWidget);
      expect(find.textContaining('지원서 관리에서'), findsNothing);
    });

    testWidgets('지원서 수를 못 받으면 그렇다고 알린다', (tester) async {
      await open(tester, ready(form(), counts: null));
      expect(find.text('받은 지원서 수는 불러오지 못했어요.'), findsOneWidget);
    });

    testWidgets('질문이 없으면 안내가 보인다', (tester) async {
      await open(tester, ready(form(qs: const [])));
      expect(find.text('더한 질문이 없어요'), findsOneWidget);
    });

    testWidgets('불러오기 실패는 다시 시도로 load를 부른다', (tester) async {
      final fake = await open(
        tester,
        FormManagementState(
          phase: FormPhase.failed,
          loadError: DioException(requestOptions: RequestOptions(path: '/x')),
        ),
      );
      expect(find.text('지원서 양식을 불러오지 못했어요'), findsOneWidget);
      await tester.tap(find.text('다시 시도'));
      await tester.pump();
      expect(fake.calls, ['load']);
    });

    testWidgets('양식이 아직 없으면(404) 첫 양식 만들기가 나온다', (tester) async {
      final fake = await open(
        tester,
        FormManagementState(
          phase: FormPhase.failed,
          loadError: DioException(
            requestOptions: RequestOptions(path: '/x'),
            response: Response(
              requestOptions: RequestOptions(path: '/x'),
              statusCode: 404,
            ),
          ),
        ),
      );
      expect(find.text('아직 만든 양식이 없어요'), findsOneWidget);
      await tester.tap(button('첫 양식 만들기'));
      await tester.pumpAndSettle();
      expect(fake.calls, isEmpty, reason: '확인 시트를 거친다');
      await tester.tap(inSheet(button('첫 양식 만들기')));
      await tester.pumpAndSettle();
      expect(fake.calls, ['create false']);
    });

    testWidgets('처리 중에는 질문 추가, 새 양식, 메뉴가 잠긴다', (tester) async {
      await open(tester, ready(form(), busy: true), settle: false);
      expect(tester.widget<SmashButton>(button('질문 추가')).onPressed, isNull);
      expect(tester.widget<SmashButton>(button('새 양식 만들기')).onPressed, isNull);
    });
  });

  group('질문 메뉴', () {
    testWidgets('첫 질문은 위로가 없고, 마지막 질문은 아래로가 없다', (tester) async {
      await open(tester, ready(form()));
      await tapMenu(tester, 1);
      expect(find.text('위로 옮기기'), findsNothing);
      expect(find.text('아래로 옮기기'), findsOneWidget);
      expect(find.text('질문 지우기'), findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      await tapMenu(tester, 3);
      expect(find.text('아래로 옮기기'), findsNothing);
      expect(find.text('위로 옮기기'), findsOneWidget);
    });

    testWidgets('위로 옮기기와 아래로 옮기기가 서버 동작으로 간다', (tester) async {
      final fake = await open(tester, ready(form()));
      await tapMenu(tester, 2);
      await tester.tap(find.text('위로 옮기기'));
      await tester.pumpAndSettle();
      expect(fake.calls, ['move 2 -1']);
      fake.calls.clear();
      await tapMenu(tester, 2);
      await tester.tap(find.text('아래로 옮기기'));
      await tester.pumpAndSettle();
      expect(fake.calls, ['move 2 1']);
    });

    testWidgets('답변이 있는 질문 삭제(409)는 전용 안내이고 일반 오류 문구가 아니다', (tester) async {
      final fake = await open(
        tester,
        ready(form()),
        result: FormWriteResult.hasAnswers,
      );
      await tapMenu(tester, 2);
      await tester.tap(find.text('질문 지우기'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(SmashButton, '질문 지우기'));
      await tester.pumpAndSettle();
      expect(fake.calls, ['delete 2']);
      expect(find.text('이미 답변이 있는 질문은 삭제할 수 없어요.'), findsOneWidget);
      expect(find.textContaining('질문을 지우지 못했어요'), findsNothing);
      expect(find.textContaining('QUESTION_HAS_ANSWERS'), findsNothing);
    });

    testWidgets('질문 지우기는 영향을 알리는 확인을 받기 전에는 서버로 가지 않는다', (tester) async {
      final fake = await open(tester, ready(form()));
      await tapMenu(tester, 2);
      await tester.tap(find.text('질문 지우기'));
      await tester.pumpAndSettle();
      expect(find.text('이 질문을 지울까요?'), findsOneWidget);
      expect(find.textContaining('되돌릴 수 없어요'), findsOneWidget);
      expect(find.textContaining('답한 지원서가 있으면 지워지지 않을 수 있어요'), findsOneWidget);
      expect(fake.calls, isEmpty);
      await tester.tap(find.text('돌아가기'));
      await tester.pumpAndSettle();
      expect(fake.calls, isEmpty);

      await tapMenu(tester, 2);
      await tester.tap(find.text('질문 지우기'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(SmashButton, '질문 지우기'));
      await tester.pumpAndSettle();
      expect(fake.calls, ['delete 2']);
    });

    for (final (r, text) in [
      (FormWriteResult.gone, '대상이 이미 없어요'),
      (FormWriteResult.invalid, '서버가 받아들이지 않았어요'),
      (FormWriteResult.failedUnverified, '처리됐는지 확인하지 못했어요'),
      (FormWriteResult.failedRechecked, '순서를 바꾸지 못했어요'),
    ]) {
      testWidgets('순서 변경 실패 안내 ($r)', (tester) async {
        await open(tester, ready(form()), result: r);
        await tapMenu(tester, 2);
        await tester.tap(find.text('위로 옮기기'));
        await tester.pumpAndSettle();
        expect(find.textContaining(text), findsOneWidget);
      });
    }
  });

  group('새 양식 만들기', () {
    testWidgets('확인 시트가 이전 지원서 영향과 질문 복사 선택을 알리고, 확인 전에는 호출이 없다', (
      tester,
    ) async {
      final fake = await open(tester, ready(form()));
      await tester.tap(button('새 양식 만들기'));
      await tester.pumpAndSettle();
      expect(find.text('새 양식을 만들까요?'), findsOneWidget);
      expect(find.textContaining('지원서 24건이'), findsOneWidget);
      expect(find.textContaining('보이지 않게 돼요. 지워지지는 않아요'), findsOneWidget);
      expect(find.textContaining('처리 대기인 지원서가 9건'), findsOneWidget);
      expect(find.textContaining('지금 양식은 마감돼요'), findsOneWidget);
      expect(find.textContaining('되돌리는 기능은 없어요'), findsOneWidget);
      expect(find.text('지금 질문 3개 복사하기'), findsOneWidget);
      expect(fake.calls, isEmpty);
      await tester.tap(find.text('돌아가기'));
      await tester.pumpAndSettle();
      expect(fake.calls, isEmpty);
    });

    Finder ackBox() => find.byType(SmashCheckboxRow);

    Future<void> openCreate(WidgetTester tester) async {
      await tester.tap(button('새 양식 만들기'));
      await tester.pumpAndSettle();
    }

    bool createEnabled(WidgetTester tester) =>
        tester.widget<SmashButton>(inSheet(button('새 양식 만들기'))).onPressed !=
        null;

    testWidgets('처리 대기 N건: 건수를 보이고, 체크 전에는 만들기가 꺼져 호출이 가지 않는다', (tester) async {
      final fake = await open(tester, ready(form()));
      await openCreate(tester);
      expect(find.text('처리 대기 9건이 목록에서 보이지 않게 되는 것을 알아요'), findsOneWidget);
      expect(createEnabled(tester), isFalse);
      await tester.tap(inSheet(button('새 양식 만들기')), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(fake.calls, isEmpty);
      expect(find.byType(SmashSheetFrame), findsOneWidget);

      await tester.tap(ackBox());
      await tester.pumpAndSettle();
      expect(createEnabled(tester), isTrue);
      await tester.tap(inSheet(button('새 양식 만들기')));
      await tester.pumpAndSettle();
      expect(fake.calls, ['create true']);
    });

    testWidgets('체크를 다시 풀면 만들기가 다시 꺼진다', (tester) async {
      await open(tester, ready(form()));
      await openCreate(tester);
      await tester.tap(ackBox());
      await tester.pumpAndSettle();
      await tester.tap(ackBox());
      await tester.pumpAndSettle();
      expect(createEnabled(tester), isFalse);
    });

    testWidgets('처리 대기 0건: 체크 없이 바로 만들 수 있다', (tester) async {
      final fake = await open(
        tester,
        ready(form(), counts: const ApplicationCounts(total: 24, pending: 0)),
      );
      await openCreate(tester);
      expect(ackBox(), findsNothing);
      expect(find.textContaining('처리 대기인 지원서가'), findsNothing);
      expect(createEnabled(tester), isTrue);
      await tester.tap(inSheet(button('새 양식 만들기')));
      await tester.pumpAndSettle();
      expect(fake.calls, ['create true']);
    });

    testWidgets('건수를 모름: 확인하지 못했다고 알리고 같은 체크를 요구한다', (tester) async {
      final fake = await open(tester, ready(form(), counts: null));
      await openCreate(tester);
      expect(find.textContaining('지원서 수를 확인하지 못했어요'), findsOneWidget);
      expect(find.text('처리 대기 지원서가 목록에서 보이지 않게 될 수 있는 것을 알아요'), findsOneWidget);
      expect(createEnabled(tester), isFalse);
      expect(fake.calls, isEmpty);
      await tester.tap(ackBox());
      await tester.pumpAndSettle();
      await tester.tap(inSheet(button('새 양식 만들기')));
      await tester.pumpAndSettle();
      expect(fake.calls, ['create true']);
    });

    testWidgets('복사를 끄면 create false', (tester) async {
      final fake = await open(
        tester,
        ready(form(), counts: const ApplicationCounts(total: 1, pending: 0)),
      );
      await openCreate(tester);
      await tester.tap(inSheet(find.byType(Switch)));
      await tester.pumpAndSettle();
      expect(find.text('질문 없이 빈 양식으로 시작해요.'), findsOneWidget);
      await tester.tap(inSheet(button('새 양식 만들기')));
      await tester.pumpAndSettle();
      expect(fake.calls, ['create false']);
    });

    testWidgets('접수를 이 화면에서 열라고 안내한다', (tester) async {
      await open(tester, ready(form()));
      await openCreate(tester);
      expect(find.textContaining('이 화면의 지원 접수 스위치로 열어 주세요'), findsOneWidget);
      expect(find.textContaining('지원서 관리에서 접수를'), findsNothing);
    });
  });

  group('지원 접수 스위치와 기간 저장', () {
    Finder sw() => find.descendant(
      of: find.widgetWithText(SmashSwitchRow, '지원 접수'),
      matching: find.byType(Switch),
    );

    ApplicationFormData withState(
      FormAvailability a, {
      String? start = '2026-12-20T00:00:00',
      String? end = '2026-12-26T00:00:00',
    }) => ApplicationFormData(
      id: 3,
      isActive: a == FormAvailability.open || a == FormAvailability.notStarted,
      availability: a,
      questions: [q(1, '첫 질문')],
      startDate: start,
      endDate: end,
    );

    ApplicationFormData Function(ApplicationFormData, bool) becomes(
      FormAvailability next,
    ) =>
        (f, open) => ApplicationFormData(
          id: f.id,
          isActive: open,
          availability: next,
          questions: f.questions,
          startDate: f.startDate,
          endDate: f.endDate,
        );

    final today = DateTime(2026, 12, 16);

    // ---------------------------------------------------------- 끄기

    testWidgets('OPEN에서 끄기: 확인 시트가 먼저 뜨고 기간이 있으면 한 줄이 더 붙는다', (tester) async {
      final fake = await open(tester, ready(withState(FormAvailability.open)));
      await tester.tap(sw());
      await tester.pumpAndSettle();
      expect(find.text('접수를 멈출까요?'), findsOneWidget);
      expect(find.text('지금부터 새 지원서를 받지 않아요.'), findsOneWidget);
      expect(find.text('다시 켜기 전까지는 접수 기간이 되어도 받지 않아요.'), findsOneWidget);
      expect(fake.calls, isEmpty, reason: '확인 전에는 호출이 없다');
      await tester.tap(find.text('돌아가기'));
      await tester.pumpAndSettle();
      expect(fake.calls, isEmpty);

      await tester.tap(sw());
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(SmashButton, '접수 멈추기'));
      await tester.pumpAndSettle();
      expect(fake.calls, ['toggle false']);
      expect(find.text('접수를 멈췄어요.'), findsOneWidget);
    });

    testWidgets('OPEN에서 끄기: 기간이 없으면 기간 줄이 없다', (tester) async {
      await open(
        tester,
        ready(withState(FormAvailability.open, start: null, end: null)),
      );
      await tester.tap(sw());
      await tester.pumpAndSettle();
      expect(find.text('접수를 멈출까요?'), findsOneWidget);
      expect(find.textContaining('접수 기간이 되어도'), findsNothing);
    });

    testWidgets('NOT_STARTED에서 끄기: 접수 예정을 끌까요? 와 기간 안내', (tester) async {
      final fake = await open(
        tester,
        ready(withState(FormAvailability.notStarted)),
      );
      await tester.tap(sw());
      await tester.pumpAndSettle();
      expect(find.text('접수 예정을 끌까요?'), findsOneWidget);
      expect(find.text('다시 켜기 전까지는 접수 기간이 되어도 받지 않아요.'), findsOneWidget);
      expect(find.text('지금부터 새 지원서를 받지 않아요.'), findsNothing);
      expect(fake.calls, isEmpty);
      await tester.tap(find.widgetWithText(SmashButton, '접수 예정 끄기'));
      await tester.pumpAndSettle();
      expect(fake.calls, ['toggle false']);
    });

    // ---------------------------------------------------------- 켜기

    testWidgets('INACTIVE에서 켜기: 기존 확인 시트 뒤 toggle true, OPEN이면 평소 안내', (
      tester,
    ) async {
      final fake = await open(
        tester,
        ready(withState(FormAvailability.inactive)),
      );
      fake.afterToggle = becomes(FormAvailability.open);
      await tester.tap(sw());
      await tester.pumpAndSettle();
      expect(find.text('지원을 다시 받을까요?'), findsOneWidget);
      expect(fake.calls, isEmpty);
      await tester.tap(find.widgetWithText(SmashButton, '지원 받기'));
      await tester.pumpAndSettle();
      expect(fake.calls, ['toggle true']);
      expect(find.text('지원을 다시 받아요.'), findsOneWidget);
      expect(find.byType(SmashSheetFrame), findsNothing);
    });

    testWidgets('INACTIVE에서 켰더니 NOT_STARTED: 시작 시각을 알린다', (tester) async {
      final fake = await open(
        tester,
        ready(withState(FormAvailability.inactive)),
      );
      fake.afterToggle = becomes(FormAvailability.notStarted);
      await tester.tap(sw());
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(SmashButton, '지원 받기'));
      await tester.pumpAndSettle();
      expect(find.text('접수를 켰어요. 12/20 00:00부터 받아요.'), findsOneWidget);
    });

    testWidgets('INACTIVE에서 켰더니 ENDED: 곧바로 언제까지 더 받을까요? 시트가 열린다', (
      tester,
    ) async {
      final fake = await open(
        tester,
        ready(
          withState(
            FormAvailability.inactive,
            start: '2026-12-01T09:00:00',
            end: '2026-12-10T00:00:00',
          ),
          today: today,
        ),
      );
      fake.afterToggle = becomes(FormAvailability.ended);
      await tester.tap(sw());
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(SmashButton, '지원 받기'));
      await tester.pumpAndSettle();
      expect(fake.calls, ['toggle true']);
      expect(inSheet(find.text('언제까지 더 받을까요?')), findsOneWidget);
      expect(
        inSheet(find.text('접수 기간이 이미 지났어요. 언제까지 더 받을까요?')),
        findsOneWidget,
      );
      expect(find.text('지원을 다시 받아요.'), findsNothing);

      await tester.tap(inSheet(button('취소')));
      await tester.pumpAndSettle();
      expect(find.byType(SmashSheetFrame), findsNothing);
      expect(fake.calls, ['toggle true'], reason: '취소하면 그대로 둔다 (기간 저장 호출 없음)');
      expect(find.text('접수 종료'), findsOneWidget);
    });

    // ---------------------------------------------------------- 종료 상태에서 다시 열기

    testWidgets('ENDED에서 스위치를 누르면 확인 없이 바로 시트가 열린다', (tester) async {
      final fake = await open(
        tester,
        ready(
          withState(
            FormAvailability.ended,
            start: '2026-12-01T09:00:00',
            end: '2026-12-10T00:00:00',
          ),
          today: today,
        ),
      );
      await tester.tap(sw());
      await tester.pumpAndSettle();
      expect(find.text('지원을 다시 받을까요?'), findsNothing);
      expect(inSheet(find.text('언제까지 더 받을까요?')), findsOneWidget);
      expect(fake.calls, isEmpty);
    });

    testWidgets('시트의 마감 제안은 서버 오늘 기준이고 저장은 다음 날 00:00, 시작은 기존 값 그대로', (
      tester,
    ) async {
      final fake = await open(
        tester,
        ready(
          withState(
            FormAvailability.ended,
            start: '2026-12-01T09:00:00',
            end: '2026-12-10T00:00:00',
          ),
          today: today,
        ),
      );
      await tester.tap(sw());
      await tester.pumpAndSettle();
      expect(inSheet(find.text('12/23(수) 끝까지')), findsOneWidget);
      await tester.tap(inSheet(button('접수 켜기')));
      await tester.pumpAndSettle();
      expect(fake.calls, [
        'savePeriod 2026-12-01T09:00:00.000 2026-12-24T00:00:00.000 true',
      ]);
      expect(find.byType(SmashSheetFrame), findsNothing);
      expect(find.text('기간을 저장하고 접수를 켰어요.'), findsOneWidget);
    });

    testWidgets('마감 정하지 않음을 고르면 endDate는 null로 저장한다', (tester) async {
      final fake = await open(
        tester,
        ready(
          withState(
            FormAvailability.ended,
            start: null,
            end: '2026-12-10T00:00:00',
          ),
          today: today,
        ),
      );
      await tester.tap(sw());
      await tester.pumpAndSettle();
      await tester.tap(sheetSwitch('마감 정하지 않음'));
      await tester.pumpAndSettle();
      await tester.tap(inSheet(button('접수 켜기')));
      await tester.pumpAndSettle();
      expect(fake.calls, ['savePeriod null null true']);
    });

    testWidgets('서버 오늘을 모르면 마감을 제안하지 않고 날짜를 고르라고 한다', (tester) async {
      final fake = await open(
        tester,
        ready(withState(FormAvailability.ended, end: '2026-12-10T00:00:00')),
      );
      await tester.tap(sw());
      await tester.pumpAndSettle();
      await tester.tap(inSheet(button('접수 켜기')));
      await tester.pumpAndSettle();
      expect(inSheet(find.text('마감 날짜를 골라 주세요.')), findsOneWidget);
      expect(fake.calls, isEmpty);
    });

    testWidgets('저장이 실패하면 시트가 남고 이유를 알리며, 기간을 못 저장했다고 말한다', (tester) async {
      await open(
        tester,
        ready(
          withState(FormAvailability.ended, end: '2026-12-10T00:00:00'),
          today: today,
        ),
        result: FormWriteResult.failedRechecked,
      );
      await tester.tap(sw());
      await tester.pumpAndSettle();
      await tester.tap(inSheet(button('접수 켜기')));
      await tester.pumpAndSettle();
      expect(find.byType(SmashSheetFrame), findsOneWidget);
      expect(inSheet(find.textContaining('기간을 저장하지 못했어요.')), findsOneWidget);
    });

    testWidgets('기간은 저장했는데 접수 켜기가 실패하면 그대로 알린다 (부분 실패)', (tester) async {
      await open(
        tester,
        ready(
          withState(FormAvailability.ended, end: '2026-12-10T00:00:00'),
          today: today,
        ),
        result: FormWriteResult.failedRechecked,
        periodSaved: true,
      );
      await tester.tap(sw());
      await tester.pumpAndSettle();
      await tester.tap(inSheet(button('접수 켜기')));
      await tester.pumpAndSettle();
      expect(
        inSheet(find.textContaining('기간은 저장했지만 접수를 켜지 못했어요.')),
        findsOneWidget,
      );
    });

    testWidgets('저장 여부를 확인하지 못하면 새로고침을 안내한다', (tester) async {
      await open(
        tester,
        ready(
          withState(FormAvailability.ended, end: '2026-12-10T00:00:00'),
          today: today,
        ),
        result: FormWriteResult.failedUnverified,
      );
      await tester.tap(sw());
      await tester.pumpAndSettle();
      await tester.tap(inSheet(button('접수 켜기')));
      await tester.pumpAndSettle();
      expect(inSheet(find.textContaining('당겨서 새로고침해 확인해 주세요')), findsOneWidget);
    });

    // ---------------------------------------------------------- 기간 바꾸기

    testWidgets('기간 시트: 접수가 꺼져 있으면 접수도 함께 켜기가 기본 켜짐이고 저장하면 함께 켠다', (
      tester,
    ) async {
      final fake = await open(
        tester,
        ready(withState(FormAvailability.inactive), today: today),
      );
      await tester.tap(find.byIcon(Icons.edit_outlined));
      await tester.pumpAndSettle();
      expect(inSheet(find.text('접수도 함께 켜기')), findsOneWidget);
      expect(inSheet(find.text(periodHelp)), findsOneWidget);
      await tester.tap(inSheet(button('저장')));
      await tester.pumpAndSettle();
      expect(fake.calls, [
        'savePeriod 2026-12-20T00:00:00.000 2026-12-26T00:00:00.000 true',
      ]);
      expect(find.text('기간을 저장하고 접수를 켰어요.'), findsOneWidget);
    });

    testWidgets('기간 시트: 접수도 함께 켜기를 끄면 기간만 저장한다', (tester) async {
      final fake = await open(
        tester,
        ready(withState(FormAvailability.inactive), today: today),
      );
      await tester.tap(find.byIcon(Icons.edit_outlined));
      await tester.pumpAndSettle();
      final alsoOpen = find.descendant(
        of: find.widgetWithText(SmashSwitchRow, '접수도 함께 켜기'),
        matching: find.byType(Switch),
      );
      await tester.tap(alsoOpen);
      await tester.pumpAndSettle();
      await tester.tap(inSheet(button('저장')));
      await tester.pumpAndSettle();
      expect(fake.calls, [
        'savePeriod 2026-12-20T00:00:00.000 2026-12-26T00:00:00.000 false',
      ]);
      expect(find.text('기간을 저장했어요.'), findsOneWidget);
    });

    testWidgets('기간 시트: 이미 켜져 있으면(접수 중, 접수 예정) 함께 켜기 스위치가 없다', (tester) async {
      for (final a in [FormAvailability.open, FormAvailability.notStarted]) {
        await open(tester, ready(withState(a), today: today));
        await tester.tap(find.byIcon(Icons.edit_outlined));
        await tester.pumpAndSettle();
        expect(find.text('접수도 함께 켜기'), findsNothing, reason: '$a');
        await tester.tap(inSheet(button('취소')));
        await tester.pumpAndSettle();
      }
    });

    testWidgets('기존 18:00 마감은 정확한 시각으로 보이고 다시 저장해도 그대로 보낸다', (tester) async {
      final fake = await open(
        tester,
        ready(
          withState(
            FormAvailability.inactive,
            start: null,
            end: '2026-12-20T18:00:00',
          ),
          today: today,
        ),
      );
      await tester.tap(find.byIcon(Icons.edit_outlined));
      await tester.pumpAndSettle();
      expect(inSheet(find.text('12/20(일) 18:00까지')), findsOneWidget);
      await tester.tap(inSheet(button('저장')));
      await tester.pumpAndSettle();
      expect(fake.calls, ['savePeriod null 2026-12-20T18:00:00.000 true']);
    });

    testWidgets('기간 시트: 바꾼 것이 있으면 나가기 전에 확인을 받는다', (tester) async {
      await open(
        tester,
        ready(withState(FormAvailability.inactive), today: today),
      );
      await tester.tap(find.byIcon(Icons.edit_outlined));
      await tester.pumpAndSettle();
      await tester.tap(inSheet(find.byType(Switch)).first);
      await tester.pumpAndSettle();
      await tester.tap(inSheet(button('취소')));
      await tester.pumpAndSettle();
      expect(find.text('나갈까요?'), findsOneWidget);
      await tester.tap(find.text('계속 바꾸기'));
      await tester.pumpAndSettle();
      expect(find.byType(SmashSheetFrame), findsOneWidget);
    });

    // ---------------------------------------------------------- 마감 시각 직접 고르기

    Future<FakeFormManagementNotifier> openEdit(
      WidgetTester tester, {
      String? start = '2026-12-20T00:00:00',
      String? end = '2026-12-26T00:00:00',
    }) async {
      final fake = await open(
        tester,
        ready(
          withState(FormAvailability.inactive, start: start, end: end),
          today: today,
        ),
      );
      await tester.tap(find.byIcon(Icons.edit_outlined));
      await tester.pumpAndSettle();
      return fake;
    }

    testWidgets('저장된 마감이 17:00이면 시각 직접 정하기가 켜진 채 17:00이 채워져 열린다', (
      tester,
    ) async {
      await openEdit(tester, start: null, end: '2026-12-25T17:00:00');
      expect(tester.widget<Switch>(sheetSwitch('시각 직접 정하기')).value, isTrue);
      expect(find.byType(SmashDateTimeField), findsWidgets);
      expect(find.byType(SmashDateField), findsNothing);
      expect(inSheet(find.text('12/25(금) 17:00까지')), findsOneWidget);
    });

    testWidgets('저장된 17:00을 건드리지 않고 저장하면 값이 그대로이다', (tester) async {
      final fake = await openEdit(
        tester,
        start: null,
        end: '2026-12-25T17:00:00',
      );
      await tester.tap(inSheet(button('저장')));
      await tester.pumpAndSettle();
      expect(fake.calls, ['savePeriod null 2026-12-25T17:00:00.000 true']);
    });

    testWidgets('저장된 마감이 00:00이면 끝까지 상태로 열리고 요일이 붙는다', (tester) async {
      await openEdit(tester);
      expect(tester.widget<Switch>(sheetSwitch('시각 직접 정하기')).value, isFalse);
      expect(find.byType(SmashDateField), findsOneWidget);
      expect(inSheet(find.text('12/25(금) 끝까지')), findsOneWidget);
    });

    testWidgets('17:00에서 끝까지로 되돌리면 그날 끝까지(다음 날 00:00)로 저장한다', (tester) async {
      final fake = await openEdit(
        tester,
        start: null,
        end: '2026-12-25T17:00:00',
      );
      await tester.tap(sheetSwitch('시각 직접 정하기'));
      await tester.pumpAndSettle();
      expect(inSheet(find.text('12/25(금) 끝까지')), findsOneWidget);
      await tester.tap(inSheet(button('저장')));
      await tester.pumpAndSettle();
      expect(fake.calls, ['savePeriod null 2026-12-26T00:00:00.000 true']);
    });

    testWidgets('끝까지에서 시각 직접 정하기를 켜면 같은 날 18시로 채우고 그대로 저장한다', (tester) async {
      final fake = await openEdit(tester, start: null);
      await tester.tap(sheetSwitch('시각 직접 정하기'));
      await tester.pumpAndSettle();
      expect(inSheet(find.text('12/25(금) 18:00까지')), findsOneWidget);
      await tester.tap(inSheet(button('저장')));
      await tester.pumpAndSettle();
      expect(fake.calls, ['savePeriod null 2026-12-25T18:00:00.000 true']);
    });

    testWidgets('시각을 켜고 끄기만 해도 바꾼 것으로 보고 나가기 전에 확인을 받는다', (tester) async {
      await openEdit(tester);
      await tester.tap(sheetSwitch('시각 직접 정하기'));
      await tester.pumpAndSettle();
      await tester.tap(inSheet(button('취소')));
      await tester.pumpAndSettle();
      expect(find.text('나갈까요?'), findsOneWidget);
    });

    testWidgets('시각을 켰다가 다시 끄면 원래대로라 확인 없이 닫힌다', (tester) async {
      await openEdit(tester);
      await tester.tap(sheetSwitch('시각 직접 정하기'));
      await tester.pumpAndSettle();
      await tester.tap(sheetSwitch('시각 직접 정하기'));
      await tester.pumpAndSettle();
      await tester.tap(inSheet(button('취소')));
      await tester.pumpAndSettle();
      expect(find.text('나갈까요?'), findsNothing);
      expect(find.byType(SmashSheetFrame), findsNothing);
    });

    testWidgets('마감이 시작보다 이르면 오류 문구가 뜨고 저장하지 않는다 (끝까지)', (tester) async {
      final fake = await openEdit(
        tester,
        start: '2026-12-20T09:00:00',
        end: '2026-12-20T00:00:00',
      );
      await tester.tap(inSheet(button('저장')));
      await tester.pumpAndSettle();
      expect(inSheet(find.text('마감은 시작보다 뒤여야 해요.')), findsOneWidget);
      expect(fake.calls, isEmpty);
    });

    testWidgets('마감이 시작과 같으면 오류 문구가 뜬다 (직접 시각)', (tester) async {
      final fake = await openEdit(
        tester,
        start: '2026-12-20T09:00:00',
        end: '2026-12-20T09:00:00',
      );
      await tester.tap(inSheet(button('저장')));
      await tester.pumpAndSettle();
      expect(inSheet(find.text('마감은 시작보다 뒤여야 해요.')), findsOneWidget);
      expect(fake.calls, isEmpty);
    });

    testWidgets('마감 정하지 않음을 고르면 시각 직접 정하기가 잠기고 null로 저장한다', (tester) async {
      final fake = await openEdit(
        tester,
        start: null,
        end: '2026-12-25T17:00:00',
      );
      await tester.tap(sheetSwitch('마감 정하지 않음'));
      await tester.pumpAndSettle();
      expect(tester.widget<Switch>(sheetSwitch('시각 직접 정하기')).onChanged, isNull);
      await tester.tap(inSheet(button('저장')));
      await tester.pumpAndSettle();
      expect(fake.calls, ['savePeriod null null true']);
    });

    testWidgets('다시 열기 시트: 시각 직접 정하기를 켜면 같은 날 18시이고 그 시각을 ISO로 보낸다', (
      tester,
    ) async {
      final fake = await open(
        tester,
        ready(
          withState(
            FormAvailability.ended,
            start: '2026-12-01T09:00:00',
            end: '2026-12-10T00:00:00',
          ),
          today: today,
        ),
      );
      await tester.tap(sw());
      await tester.pumpAndSettle();
      expect(tester.widget<Switch>(sheetSwitch('시각 직접 정하기')).value, isFalse);
      await tester.tap(sheetSwitch('시각 직접 정하기'));
      await tester.pumpAndSettle();
      expect(inSheet(find.text('12/23(수) 18:00까지')), findsOneWidget);
      await tester.tap(inSheet(button('접수 켜기')));
      await tester.pumpAndSettle();
      expect(fake.calls, [
        'savePeriod 2026-12-01T09:00:00.000 2026-12-23T18:00:00.000 true',
      ]);
    });

    testWidgets('다시 열기 시트: 끝까지로 되돌리면 다음 날 00:00으로 보낸다', (tester) async {
      final fake = await open(
        tester,
        ready(
          withState(
            FormAvailability.ended,
            start: '2026-12-01T09:00:00',
            end: '2026-12-10T00:00:00',
          ),
          today: today,
        ),
      );
      await tester.tap(sw());
      await tester.pumpAndSettle();
      await tester.tap(sheetSwitch('시각 직접 정하기'));
      await tester.pumpAndSettle();
      await tester.tap(sheetSwitch('시각 직접 정하기'));
      await tester.pumpAndSettle();
      await tester.tap(inSheet(button('접수 켜기')));
      await tester.pumpAndSettle();
      expect(fake.calls, [
        'savePeriod 2026-12-01T09:00:00.000 2026-12-24T00:00:00.000 true',
      ]);
    });

    testWidgets('다시 열기 시트에서 서버 오늘을 모르면 시각 직접 정하기를 켜도 제안 없이 날짜 선택을 요구한다', (
      tester,
    ) async {
      final fake = await open(
        tester,
        ready(withState(FormAvailability.ended, end: '2026-12-10T00:00:00')),
      );
      await tester.tap(sw());
      await tester.pumpAndSettle();
      await tester.tap(sheetSwitch('시각 직접 정하기'));
      await tester.pumpAndSettle();
      await tester.tap(inSheet(button('접수 켜기')));
      await tester.pumpAndSettle();
      expect(inSheet(find.text('마감 시각을 골라 주세요.')), findsOneWidget);
      expect(fake.calls, isEmpty);
    });

    testWidgets('처리 중에는 스위치가 잠긴다', (tester) async {
      await open(
        tester,
        ready(withState(FormAvailability.open), busy: true),
        settle: false,
      );
      expect(tester.widget<Switch>(sw()).onChanged, isNull);
    });
  });

  group('접수 중 안내 (질문을 바꿀 때)', () {
    const warning = '접수 중이라 이미 열려 있는 지원 화면에서는 제출이 실패할 수 있어요.';

    Future<void> openDelete(WidgetTester tester) async {
      await tapMenu(tester, 2);
      await tester.tap(find.text('질문 지우기'));
      await tester.pumpAndSettle();
    }

    testWidgets('접수 중: 질문 지우기 확인 시트에 안내가 있다', (tester) async {
      await open(tester, ready(form()));
      await openDelete(tester);
      expect(find.text(warning), findsOneWidget);
    });

    testWidgets('접수 마감: 질문 지우기 확인 시트에 안내가 없다', (tester) async {
      await open(tester, ready(form(active: false)));
      await openDelete(tester);
      expect(find.text('이 질문을 지울까요?'), findsOneWidget);
      expect(find.text(warning), findsNothing);
    });

    testWidgets('접수 중: 질문 추가 시트에 안내가 있다', (tester) async {
      await open(tester, ready(form()));
      await tester.tap(button('질문 추가'));
      await tester.pumpAndSettle();
      expect(inSheet(find.text(warning)), findsOneWidget);
    });

    testWidgets('접수 마감: 질문 추가 시트에 안내가 없다', (tester) async {
      await open(tester, ready(form(active: false)));
      await tester.tap(button('질문 추가'));
      await tester.pumpAndSettle();
      expect(find.text('질문 추가'), findsWidgets);
      expect(find.text(warning), findsNothing);
    });
  });

  group('질문 추가', () {
    Future<void> openAdd(WidgetTester tester) async {
      await tester.tap(button('질문 추가'));
      await tester.pumpAndSettle();
    }

    Finder fields() => find.descendant(
      of: find.byType(SmashSheetFrame),
      matching: find.byType(TextField),
    );

    testWidgets('질문을 안 쓰면 입력창 아래에 안내하고 서버로 가지 않는다', (tester) async {
      final fake = await open(tester, ready(form()));
      await openAdd(tester);
      await tester.tap(inSheet(button('추가')));
      await tester.pumpAndSettle();
      expect(inSheet(find.text('질문을 입력해 주세요.')), findsOneWidget);
      expect(fake.calls, isEmpty);
    });

    testWidgets('하나 고르기는 선택지가 둘 이상이어야 한다', (tester) async {
      final fake = await open(tester, ready(form()));
      await openAdd(tester);
      await tester.enterText(fields().first, '운동 경험');
      await tester.tap(inSheet(find.text('하나 고르기')));
      await tester.pumpAndSettle();
      await tester.enterText(fields().at(1), '있음');
      await tester.tap(inSheet(button('추가')));
      await tester.pumpAndSettle();
      expect(inSheet(find.textContaining('두 개 이상')), findsOneWidget);
      expect(fake.calls, isEmpty);
    });

    testWidgets('성공하면 확인 없이 닫히고 add가 한 번 간다', (tester) async {
      final fake = await open(tester, ready(form()));
      await openAdd(tester);
      await tester.enterText(fields().first, '지원 동기');
      await tester.tap(inSheet(button('추가')));
      await tester.pumpAndSettle();
      expect(fake.calls, ['add TEXT true']);
      expect(find.text('나갈까요?'), findsNothing);
      expect(find.byType(SmashSheetFrame), findsNothing);
      expect(find.text('질문을 추가했어요.'), findsOneWidget);
    });

    testWidgets('저장이 실패하면 시트가 남고 입력이 그대로이고 안내가 시트 안에 보인다', (tester) async {
      final fake = await open(
        tester,
        ready(form()),
        result: FormWriteResult.failedRechecked,
      );
      await openAdd(tester);
      await tester.enterText(fields().first, '지원 동기');
      await tester.tap(inSheet(button('추가')));
      await tester.pumpAndSettle();
      expect(fake.calls, ['add TEXT true']);
      expect(find.byType(SmashSheetFrame), findsOneWidget);
      expect(
        tester.widget<TextField>(fields().first).controller!.text,
        '지원 동기',
      );
      expect(inSheet(find.textContaining('질문을 추가하지 못했어요')), findsOneWidget);
    });

    testWidgets('저장 여부를 알 수 없으면 중복을 막으려고 시트를 닫고 확인을 안내한다', (tester) async {
      await open(
        tester,
        ready(form()),
        result: FormWriteResult.failedUnverified,
      );
      await openAdd(tester);
      await tester.enterText(fields().first, '지원 동기');
      await tester.tap(inSheet(button('추가')));
      await tester.pumpAndSettle();
      expect(find.byType(SmashSheetFrame), findsNothing);
      expect(find.textContaining('처리됐는지 확인하지 못했어요'), findsOneWidget);
    });

    testWidgets('저장하는 동안 다시 눌러도 한 번만 가고 닫기도 막힌다', (tester) async {
      tester.view.physicalSize = const Size(390, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final gate = Completer<FormWriteResult>();
      final fake = _SlowFake(ready(form()), gate);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [formManagementProvider.overrideWith((r) => fake)],
          child: const MaterialApp(home: ApplicationFormManagePage()),
        ),
      );
      await tester.pumpAndSettle();
      await openAdd(tester);
      await tester.enterText(fields().first, '지원 동기');
      await tester.tap(inSheet(button('추가')));
      await tester.pump();
      await tester.tap(inSheet(button('추가')), warnIfMissed: false);
      await tester.pump();
      expect(fake.calls.where((c) => c.startsWith('add')).length, 1);
      expect(
        tester.widget<SmashButton>(inSheet(button('취소'))).onPressed,
        isNull,
      );
      gate.complete(FormWriteResult.done);
      await tester.pumpAndSettle();
      expect(find.byType(SmashSheetFrame), findsNothing);
    });

    testWidgets('입력 중에 취소하면 나갈까요 확인이 뜨고, 계속 작성과 나가기가 된다', (tester) async {
      final fake = await open(tester, ready(form()));
      await openAdd(tester);
      await tester.enterText(fields().first, '지원');
      await tester.pump();
      await tester.tap(inSheet(button('취소')));
      await tester.pumpAndSettle();
      expect(find.text('나갈까요?'), findsOneWidget);
      await tester.tap(find.text('계속 작성하기'));
      await tester.pumpAndSettle();
      expect(find.byType(SmashSheetFrame), findsOneWidget);
      await tester.tap(inSheet(button('취소')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('나가기'));
      await tester.pumpAndSettle();
      expect(find.byType(SmashSheetFrame), findsNothing);
      expect(fake.calls, isEmpty);
    });

    testWidgets('입력이 없으면 확인 없이 닫힌다', (tester) async {
      await open(tester, ready(form()));
      await openAdd(tester);
      await tester.tap(inSheet(button('취소')));
      await tester.pumpAndSettle();
      expect(find.text('나갈까요?'), findsNothing);
      expect(find.byType(SmashSheetFrame), findsNothing);
    });
  });

  group('지원 기간과 주소', () {
    testWidgets('기간 시트는 바꾼 것이 없으면 확인 없이 닫힌다', (tester) async {
      await open(tester, ready(form()));
      await tester.tap(find.byIcon(Icons.edit_outlined));
      await tester.pumpAndSettle();
      expect(find.text('지원 기간 안내'), findsWidgets);
      expect(find.textContaining('시작·마감 시각에 맞춰 자동으로 열리고 닫혀요'), findsWidgets);
      await tester.tap(inSheet(button('취소')));
      await tester.pumpAndSettle();
      debugPrint(
        'TEXTS ${find.byType(Text).evaluate().map((e) => (e.widget as Text).data).whereType<String>().take(12).toList()}',
      );
      expect(find.byType(SmashSheetFrame), findsNothing);
    });

    testWidgets('주소 복사는 지원 화면 주소를 클립보드에 넣는다', (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await open(tester, ready(form()));
      await tester.tap(button('주소 복사'));
      await tester.pumpAndSettle();
      expect(copied, 'https://cju-smash.duckdns.org/apply.html');
      expect(find.text('지원 화면 주소를 복사했어요.'), findsOneWidget);
    });
  });

  group('접수 상태 네 가지', () {
    ApplicationFormData withState(
      FormAvailability a, {
      String? start = '2026-12-20T00:00:00',
      String? end = '2026-12-26T00:00:00',
    }) => ApplicationFormData(
      id: 3,
      isActive: a == FormAvailability.open || a == FormAvailability.notStarted,
      availability: a,
      questions: [q(1, '첫 질문'), q(2, '둘째 질문')],
      startDate: start,
      endDate: end,
    );

    Finder sw() => find.descendant(
      of: find.widgetWithText(SmashSwitchRow, '지원 접수'),
      matching: find.byType(Switch),
    );

    testWidgets('OPEN: 접수 중, 토글 켜짐', (tester) async {
      await open(tester, ready(withState(FormAvailability.open)));
      expect(find.text('접수 중'), findsOneWidget);
      expect(find.byIcon(Icons.lock_open_outlined), findsWidgets);
      expect(find.text('지금 지원서를 받고 있어요.'), findsOneWidget);
      expect(tester.widget<Switch>(sw()).value, isTrue);
    });

    testWidgets('INACTIVE: 접수 꺼짐, 토글 꺼짐, 기간은 사실만 보인다', (tester) async {
      await open(tester, ready(withState(FormAvailability.inactive)));
      expect(find.text('접수 꺼짐'), findsOneWidget);
      expect(find.byIcon(Icons.lock_outline), findsWidgets);
      expect(find.text('지금은 접수를 꺼 뒀어요.'), findsOneWidget);
      expect(tester.widget<Switch>(sw()).value, isFalse);
      expect(find.text('접수 기간 12/20(일) 시작 ~ 12/25(금) 끝까지'), findsOneWidget);
      expect(find.textContaining('지났'), findsNothing);
    });

    testWidgets('INACTIVE에 기간이 없으면 기간 줄이 없다', (tester) async {
      await open(
        tester,
        ready(withState(FormAvailability.inactive, start: null, end: null)),
      );
      expect(find.textContaining('접수 기간 '), findsNothing);
    });

    testWidgets('NOT_STARTED: 접수 예정과 시작 시각, 토글 켜짐', (tester) async {
      await open(tester, ready(withState(FormAvailability.notStarted)));
      expect(find.text('접수 예정 · 12/20 00:00부터'), findsOneWidget);
      expect(find.byIcon(Icons.schedule), findsWidgets);
      expect(find.text('시작 시각이 되면 지원서를 받아요.'), findsOneWidget);
      expect(tester.widget<Switch>(sw()).value, isTrue);
    });

    testWidgets('ENDED: 접수 종료, 토글은 꺼진 모양이고 isActive가 true여도 마찬가지', (
      tester,
    ) async {
      final f = ApplicationFormData(
        id: 3,
        isActive: true,
        availability: FormAvailability.ended,
        questions: [q(1, '첫 질문')],
        startDate: '2026-12-01T09:00:00',
        endDate: '2026-12-10T18:00:00',
      );
      await open(tester, ready(f));
      expect(find.text('접수 종료'), findsOneWidget);
      expect(find.byIcon(Icons.event_busy_outlined), findsWidgets);
      expect(find.text('접수 기간이 끝났어요.'), findsOneWidget);
      expect(tester.widget<Switch>(sw()).value, isFalse);
    });

    testWidgets('옛 "기간 때문에 받지 않음" 문구는 어느 상태에도 없다', (tester) async {
      for (final a in FormAvailability.values) {
        await open(tester, ready(withState(a)));
        expect(find.textContaining('기간 때문에'), findsNothing, reason: '$a');
      }
    });

    testWidgets('기간 줄은 새 형식이다 (마감 00:00은 전날 끝까지, 18:00은 정확한 시각)', (
      tester,
    ) async {
      await open(tester, ready(withState(FormAvailability.open)));
      expect(find.text('시작 12/20(일) 00:00'), findsOneWidget);
      expect(find.text('마감 12/25(금) 끝까지'), findsOneWidget);
    });

    testWidgets('기존 18:00 마감은 정확한 시각으로 보인다', (tester) async {
      await open(
        tester,
        ready(withState(FormAvailability.open, end: '2026-12-20T18:00:00')),
      );
      expect(find.text('마감 12/20(일) 18:00까지'), findsOneWidget);
    });

    testWidgets('availability가 없는 양식(이전 서버)은 isActive와 accepting으로 보인다', (
      tester,
    ) async {
      await open(
        tester,
        ready(const ApplicationFormData(id: 1, isActive: true, questions: [])),
      );
      expect(find.text('접수 중'), findsOneWidget);
    });

    for (final a in [
      FormAvailability.notStarted,
      FormAvailability.ended,
      FormAvailability.inactive,
    ]) {
      testWidgets('접수 중 안내는 $a에는 붙지 않는다', (tester) async {
        const warning = '접수 중이라 이미 열려 있는 지원 화면에서는 제출이 실패할 수 있어요.';
        await open(tester, ready(withState(a)));
        await tester.tap(button('질문 추가'));
        await tester.pumpAndSettle();
        expect(find.text(warning), findsNothing);
      });
    }

    testWidgets('접수 중 안내는 OPEN일 때 붙는다', (tester) async {
      const warning = '접수 중이라 이미 열려 있는 지원 화면에서는 제출이 실패할 수 있어요.';
      await open(tester, ready(withState(FormAvailability.open)));
      await tester.tap(button('질문 추가'));
      await tester.pumpAndSettle();
      expect(inSheet(find.text(warning)), findsOneWidget);
    });

    testWidgets('기간 시트의 안내는 새 문구이다', (tester) async {
      await open(tester, ready(withState(FormAvailability.open)));
      await tester.tap(find.byIcon(Icons.edit_outlined));
      await tester.pumpAndSettle();
      expect(inSheet(find.text(periodHelp)), findsOneWidget);
    });
  });

  group('iOS에서 첫 글자를 써도 키보드가 내려가지 않는다', () {
    testWidgets('질문 추가 시트: 질문 입력창', (tester) async {
      await asIOS(() async {
        await open(tester, ready(form()));
        await tester.tap(button('질문 추가'));
        await tester.pumpAndSettle();
        await expectTypingKeepsInput(
          tester,
          find
              .descendant(
                of: find.byType(SmashSheetFrame),
                matching: find.byType(TextField),
              )
              .first,
          '지원 동기',
        );
      });
    });
  });
}

const _names = ['첫 질문', '둘째 질문', '셋째 질문'];

class _SlowFake extends FakeFormManagementNotifier {
  _SlowFake(FormManagementState initial, this.gate) : super(initial: initial);

  final Completer<FormWriteResult> gate;

  @override
  Future<FormWriteResult> addQuestion(NewQuestionInput input) async {
    calls.add('add');
    return gate.future;
  }
}
