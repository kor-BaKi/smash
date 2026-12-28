import 'package:app/dev/screens/fake_names.dart';
import 'package:app/dev/screens/screen_conditions.dart';
import 'package:app/dev/screens/screen_registry.dart';
import 'package:app/features/applications/application_models.dart';
import 'package:app/features/dues_admin/dues_admin_models.dart';
import 'package:app/features/groups/semester_models.dart';
import 'package:app/features/home/model/activity_detail_model.dart';
import 'package:app/features/home/model/activity_photo_model.dart';
import 'package:app/features/home/model/attendance_model.dart';
import 'package:app/features/home/model/member_register_model.dart';
import 'package:app/features/home/model/poll_model.dart';
import 'package:app/features/home/model/transport_model.dart';
import 'package:app/features/members/member_models.dart';
import 'package:app/features/settlement/settlement_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../support/screen_pump.dart';

/// 구분 이름("김민준 (키 큰)")이 이름을 보여 주는 모든 화면에 붙는다.
///
/// - 화면: 갤러리에서 이름이 [galleryDistinctLabel]로 시작하는 상태를 폭 320, 글자 2.0배까지 띄워 전체 글자가 잘리지 않고 보이는지 본다
/// - 모델: 서버가 주는 `distinctName`을 읽고, 없으면 이름만 보인다
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ko_KR', null);
    await loadPretendard();
  });

  final states = [
    for (final e in screenGalleryEntries)
      for (final s in e.states)
        if (s.label.startsWith(galleryDistinctLabel)) (e, s),
  ];

  test('구분 이름을 보는 화면들', () {
    expect(
      {for (final (e, _) in states) e.name.split(' (').first},
      {
        '택시 정산',
        '참여 현황 시트',
        '출석 현황',
        '활동 사진 크게 보기',
        '납부 확인',
        '지원서 상세',
        '새 학기 조 편성',
        '조 상세',
        '조 편성표: 조 관리용',
        '투표자 시트',
      },
    );
  });

  for (final (entry, state) in states) {
    for (final (width, scale) in [(390.0, 1.0), (320.0, 2.0)]) {
      testWidgets('${entry.name} | ${state.label} | 폭 $width, 글자 $scale', (
        tester,
      ) async {
        await pumpScreen(
          tester,
          entry,
          state,
          conditions: ScreenConditions(width: width, textScale: scale),
          settle: false,
        );
        // 큰 글자에서는 이름이 화면 아래에 있어서 스크롤해야 만들어진다
        if (find
            .textContaining(galleryLongDistinct, skipOffstage: false)
            .evaluate()
            .isEmpty) {
          await tester.scrollUntilVisible(
            find.textContaining(galleryLongDistinct),
            200,
            scrollable: find.byType(Scrollable).first,
          );
        }
        String plain(RenderParagraph p) =>
            p.text.toPlainText().replaceAll('\u2060', '');
        final shown = [
          for (final e in find.byType(RichText, skipOffstage: false).evaluate())
            if (e.renderObject case final RenderParagraph p
                when plain(p).contains(galleryLongShown))
              p,
        ];
        expect(shown, isNotEmpty, reason: '"$galleryLongShown"이 보이지 않는다');
        for (final p in shown) {
          expect(p.didExceedMaxLines, isFalse, reason: '이름이 잘린다');
        }
        // 구분 이름 없이 이름만 보이는 곳이 없다
        expect(find.text(galleryLongName), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }
  }

  group('서버 값 읽기', () {
    const names = {'name': '김민준', 'distinctName': '키 큰'};
    final readers = <String, String Function(Map<String, dynamic>)>{
      '참여 현황': (j) => ParticipantInfo.fromJson({'userId': 1, ...j}).shownName,
      '호차': (j) => TransportMemberInfo.fromJson({'userId': 1, ...j}).shownName,
      '조 부원 목록': (j) => RegisteredMember.fromJson({
        'id': 1,
        'studentNo': '1',
        'status': 'ACTIVE',
        ...j,
      }).shownName,
      '가능 요일 미제출': (j) => AvailabilityStatus.fromJson({
        'notSubmitted': [
          {'userId': 1, ...j},
        ],
      }).notSubmitted.single.shownName,
      '자동 배정': (j) => AssignmentPreview.fromJson({
        'assignments': [
          {'userId': 1, 'assignedGroupId': 1, ...j},
        ],
      }).assignments.single.shownName,
      '배정하지 못한 부원': (j) => AssignmentPreview.fromJson({
        'unassigned': [
          {'userId': 1, ...j},
        ],
      }).unassigned.single.shownName,
      '지원서 메모': (j) => ApplicationRecord.tryFromJson({
        'id': 1,
        'status': 'PENDING',
        'memos': [
          {
            'id': 1,
            'adminName': j['name'],
            'adminDistinctName': j['distinctName'],
          },
        ],
      })!.memos.single.writerName,
      '회비': (j) => DuesRoundDetail.tryFromJson({
        'id': 1,
        'name': '회비',
        'startDate': '2026-12-01',
        'endDate': '2026-12-31',
        'payStartDate': '2026-12-01',
        'collectionStarted': true,
        'dueDate': '2026-12-28',
        'baseFee': 0,
        'perSessionFee': 0,
        'amounts': <Object>[],
        'totalExpectedAmount': 0,
        'groups': <Object>[],
        'members': [
          {'userId': 1, 'groupId': 1, 'level': 'NONE', ...j},
        ],
      })!.members.single.shownName,
      '정산의 탑승자': (j) => SettlementPayment.fromJson({
        'userId': 1,
        'userName': j['name'],
        'distinctName': j['distinctName'],
        'isPaid': false,
      }).shownName,
      '정산의 결제자': (j) => SettlementInfo.fromJson({
        'id': 1,
        'payerName': j['name'],
        'payerDistinctName': j['distinctName'],
        'payerUserId': 1,
        'totalAmount': 1,
        'amountPerPerson': 1,
      }).shownPayerName,
      '출석': (j) => MemberAttendance.fromJson({
        'userId': 1,
        'fulfilled': 0,
        'guaranteed': 0,
        'remaining': 0,
        'isFinalShortfall': false,
        ...j,
      }).shownName,
      '남은 횟수': (j) => ShortfallMember.fromJson({
        'userId': 1,
        'groupLabel': '가',
        'fulfilled': 0,
        'guaranteed': 0,
        'remaining': 0,
        'isFinalShortfall': false,
        ...j,
      }).shownName,
      '타조참': (j) => OtherGroupMember.fromJson({
        'userId': 1,
        'count': 0,
        'activities': <Object>[],
        ...j,
      }).shownName,
      '사진': (j) => ActivityPhotoInfo.fromJson({
        'id': 1,
        'url': 'x',
        'uploadedBy': j['name'],
        'uploadedByDistinctName': j['distinctName'],
        'createdAt': '2026-12-10T15:12',
      }).uploaderName,
      '부원 목록': (j) => MemberSummary.tryFromJson({
        'id': 1,
        'studentNo': '1',
        'status': 'ACTIVE',
        'role': 'MEMBER',
        ...j,
      })!.shownName,
    };
    for (final MapEntry(key: label, value: read) in readers.entries) {
      test(label, () {
        expect(read({...names}), '김민준 (키 큰)');
        expect(read({'name': '김민준', 'distinctName': null}), '김민준');
        expect(read({'name': '김민준'}), '김민준', reason: '옛 서버');
      });
    }

    test('투표자: voterDetails를 쓰고, 없으면 voters를 쓴다', () {
      Map<String, dynamic> option(Object? details) => {
        'id': 1,
        'content': '가',
        'orderIndex': 0,
        'voteCount': 1,
        'voters': ['옛이름'],
        'voterDetails': ?details,
      };
      expect(PollOptionResult.fromJson(option([names])).voters, ['김민준 (키 큰)']);
      expect(PollOptionResult.fromJson(option(null)).voters, ['옛이름']);
    });
  });
}
