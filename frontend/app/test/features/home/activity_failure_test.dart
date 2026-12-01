import 'package:app/core/error/error_messages.dart';
import 'package:app/features/home/activity_failure.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

DioException _server(int status, String code, [String message = '서버 문구']) =>
    DioException(
      requestOptions: RequestOptions(path: '/x'),
      type: DioExceptionType.badResponse,
      response: Response(
        requestOptions: RequestOptions(path: '/x'),
        statusCode: status,
        data: {
          'success': false,
          'error': {'code': code, 'message': message},
        },
      ),
    );

/// 활동 응답 실패 문구: 서버 코드별로 앱의 해요체 문구를 쓰고, 모르는 코드는 중앙 문구로 떨어진다.
void main() {
  group('ErrorMessages.codeOf', () {
    test('서버 응답의 오류 코드를 읽는다', () {
      expect(ErrorMessages.codeOf(_server(400, 'VOTE_CLOSED')), 'VOTE_CLOSED');
    });

    test('응답이 붙어 있어도 서버가 거절한 응답(badResponse)이 아니면 null이다', () {
      final e = DioException(
        requestOptions: RequestOptions(path: '/x'),
        type: DioExceptionType.cancel,
        response: Response(
          requestOptions: RequestOptions(path: '/x'),
          statusCode: 400,
          data: {
            'error': {'code': 'VOTE_CLOSED'},
          },
        ),
      );
      expect(ErrorMessages.codeOf(e), isNull);
    });

    test('서버 응답이 아니거나 코드가 없으면 null이다', () {
      expect(ErrorMessages.codeOf(null), isNull);
      expect(ErrorMessages.codeOf(Exception('x')), isNull);
      expect(
        ErrorMessages.codeOf(
          DioException(
            requestOptions: RequestOptions(path: '/x'),
            type: DioExceptionType.connectionError,
          ),
        ),
        isNull,
      );
      expect(
        ErrorMessages.codeOf(
          DioException(
            requestOptions: RequestOptions(path: '/x'),
            type: DioExceptionType.badResponse,
            response: Response(
              requestOptions: RequestOptions(path: '/x'),
              statusCode: 500,
              data: 'html',
            ),
          ),
        ),
        isNull,
      );
    });
  });

  group('코드별 문구와 다시 불러오기', () {
    const table = <String, (String, bool)>{
      'VOTE_CLOSED': ('마감됐어요. 응답은 바꿀 수 없어요.', true),
      'INVALID_CARRYOVER_TARGET': ('이 날짜로는 이월할 수 없어요. 다른 날짜를 골라 주세요.', true),
      'INVALID_REQUEST': ('지금은 응답할 수 없어요.', true),
      'NOT_PARTICIPATED': ('먼저 참여를 응답해 주세요.', true),
    };

    for (final entry in table.entries) {
      test('${entry.key} → "${entry.value.$1}", 서버 문구는 쓰지 않는다', () {
        final f = ActivityFailure.from(
          _server(400, entry.key, '서버가 준 다른 문구예요.'),
          ActivityAction.participate,
        );
        expect(f.code, entry.key);
        expect(f.message, entry.value.$1);
        expect(f.reload, entry.value.$2, reason: '서버와 어긋난 것이니 다시 불러온다');
      });
    }

    test('RESOURCE_NOT_FOUND: 취소 중이면 응답 기록, 그 밖에는 활동을 찾을 수 없다고 알린다', () {
      final cancel = ActivityFailure.from(
        _server(404, 'RESOURCE_NOT_FOUND'),
        ActivityAction.cancel,
      );
      expect(cancel.message, '응답한 기록이 없어요. 화면을 새로 불러왔어요.');
      expect(cancel.reload, isTrue);
      final other = ActivityFailure.from(
        _server(404, 'RESOURCE_NOT_FOUND'),
        ActivityAction.participate,
      );
      expect(other.message, '활동을 찾을 수 없어요. 화면을 새로 불러왔어요.');
    });

    test('이월 실패도 같은 코드 문구를 쓴다', () {
      final f = ActivityFailure.from(
        _server(400, 'INVALID_CARRYOVER_TARGET'),
        ActivityAction.carryover,
      );
      expect(f.message, '이 날짜로는 이월할 수 없어요. 다른 날짜를 골라 주세요.');
    });
  });

  group('모르는 코드와 연결 문제는 중앙 문구', () {
    test('연결 실패는 오프라인 문구이고 다시 불러오지 않는다', () {
      final f = ActivityFailure.from(
        DioException(
          requestOptions: RequestOptions(path: '/x'),
          type: DioExceptionType.connectionError,
        ),
        ActivityAction.participate,
      );
      expect(f.message, ErrorMessages.offline);
      expect(f.code, isNull);
      expect(f.reload, isFalse);
    });

    test('시간 초과와 5xx도 중앙 문구이고 다시 불러오지 않는다', () {
      final timeout = ActivityFailure.from(
        DioException(
          requestOptions: RequestOptions(path: '/x'),
          type: DioExceptionType.receiveTimeout,
        ),
        ActivityAction.cancel,
      );
      expect(timeout.message, ErrorMessages.timeout);
      expect(timeout.reload, isFalse);
      final server = ActivityFailure.from(
        _server(500, 'SERVER_ERROR'),
        ActivityAction.travelType,
      );
      expect(server.message, ErrorMessages.server);
      expect(server.reload, isFalse);
    });

    test('표에 없는 코드는 서버의 한글 문구가 아니라 중앙 규칙을 따른다 (4xx 한글 문구는 그대로)', () {
      final f = ActivityFailure.from(
        _server(400, 'SOMETHING_NEW', '새로운 사유예요.'),
        ActivityAction.participate,
      );
      expect(
        f.message,
        ErrorMessages.of(_server(400, 'SOMETHING_NEW', '새로운 사유예요.')),
      );
      expect(f.code, 'SOMETHING_NEW');
      expect(f.reload, isFalse);
    });

    test('예외가 아닌 오류도 일반 문구다 (예외 글자를 보이지 않는다)', () {
      final f = ActivityFailure.from(
        StateError('내부 오류 글자'),
        ActivityAction.participate,
      );
      expect(f.message, ErrorMessages.generic);
      expect(f.message.contains('StateError'), isFalse);
    });
  });
}
