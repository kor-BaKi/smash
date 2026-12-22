import 'package:app/features/invite_code_admin/invite_code_messages.dart';
import 'package:app/features/invite_code_admin/invite_code_models.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

/// 가입코드의 계산: 모델 읽기, 4글자씩 끊기, 가림 모양, 글자 단위 읽기, 오류 종류와 문구
void main() {
  group('모델', () {
    test('모양이 맞으면 읽고, 어긋나면 null이다', () {
      final c = InviteCode.tryFromJson({
        'id': 3,
        'code': 'AB12CD34',
        'isActive': false,
      })!;
      expect(c.id, 3);
      expect(c.code, 'AB12CD34');
      expect(c.isActive, isFalse);
      expect(
        InviteCode.tryFromJson({'id': '3', 'code': 'A', 'isActive': true}),
        isNull,
      );
      expect(
        InviteCode.tryFromJson({'id': 3, 'code': '', 'isActive': true}),
        isNull,
      );
      expect(
        InviteCode.tryFromJson({'id': 3, 'code': 'A', 'isActive': 1}),
        isNull,
      );
      expect(InviteCode.tryFromJson(null), isNull);
    });

    test('withActive는 코드를 그대로 두고 상태만 바꾼다', () {
      final c = const InviteCode(
        id: 1,
        code: 'K7P2M9QX',
        isActive: true,
      ).withActive(false);
      expect(c, const InviteCode(id: 1, code: 'K7P2M9QX', isActive: false));
    });
  });

  group('보이는 모양', () {
    test('4글자씩 끊는다. 합치면 원래 코드이다', () {
      expect(inviteCodeGroups('K7P2M9QX'), ['K7P2', 'M9QX']);
      expect(inviteCodeGroups('K7P2M9QX').join(), 'K7P2M9QX');
      expect(inviteCodeGroups('ABCDEFG'), ['ABCD', 'EFG']);
    });

    test('글자 단위로 읽는다: 영문은 이름으로, 숫자는 숫자 말로', () {
      expect(inviteCodeSpoken('A1B2'), '에이 일 비 이');
      expect(inviteCodeSpoken('K7P2M9QX'), '케이 칠 피 이 엠 구 큐 엑스');
      expect(inviteCodeSpoken('0O'), '영 오');
    });
  });

  group('오류 종류와 문구', () {
    DioException http(int status, String code) => DioException(
      requestOptions: RequestOptions(path: '/x'),
      type: DioExceptionType.badResponse,
      response: Response(
        requestOptions: RequestOptions(path: '/x'),
        statusCode: status,
        data: {
          'error': {'code': code, 'message': '서버 문구'},
        },
      ),
    );

    test(
      '404와 RESOURCE_NOT_FOUND는 notFound, 연결 오류는 unknownOutcome, 나머지는 failed이다',
      () {
        expect(
          inviteErrorKindOf(http(404, 'RESOURCE_NOT_FOUND')),
          InviteErrorKind.notFound,
        );
        expect(inviteErrorKindOf(http(404, 'X')), InviteErrorKind.notFound);
        expect(
          inviteErrorKindOf(http(500, 'SERVER_ERROR')),
          InviteErrorKind.failed,
        );
        expect(
          inviteErrorKindOf(http(403, 'FORBIDDEN')),
          InviteErrorKind.failed,
        );
        expect(
          inviteErrorKindOf(
            DioException(
              requestOptions: RequestOptions(path: '/x'),
              type: DioExceptionType.receiveTimeout,
            ),
          ),
          InviteErrorKind.unknownOutcome,
        );
      },
    );

    test('문구는 쓰기 종류에 따라 다르고 서버 문구는 없다', () {
      expect(
        InviteMessages.forError(InviteErrorKind.failed, InviteOp.create),
        '가입코드를 만들지 못했어요. 잠시 뒤 다시 시도해 주세요.',
      );
      expect(
        InviteMessages.forError(InviteErrorKind.failed, InviteOp.toggle),
        '상태를 바꾸지 못했어요. 잠시 뒤 다시 시도해 주세요.',
      );
      expect(
        InviteMessages.forError(InviteErrorKind.notFound, InviteOp.toggle),
        '가입코드를 찾을 수 없어요. 새로 고침해 주세요.',
      );
      expect(
        InviteMessages.forError(
          InviteErrorKind.unknownOutcome,
          InviteOp.create,
        ),
        '저장됐는지 확인하지 못했어요.',
      );
    });
  });
}
