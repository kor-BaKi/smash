import 'dart:io';

import 'package:app/core/api/api_client.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_activity_admin.dart';
import 'package:app/features/activity_admin/activity_photos_page.dart';
import 'package:app/features/activity_admin/activity_photos_provider.dart';
import 'package:app/features/activity_admin/photo_converter.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http.dart';

/// 서버가 받지 않는 형식의 사진(HEIC 등)을 올리기 전에 JPG로 바꾸기: 무엇을 바꾸는가, 바꾸지 못할 때, iPhone은 그대로
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('smash/photo_converter');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  const jpg = [0xFF, 0xD8, 0xFF, 0xE0, 0, 0, 0, 0, 0, 0, 0, 0];
  const png = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0];
  final gif = 'GIF89a......'.codeUnits;
  final webp = 'RIFF....WEBP'.codeUnits;
  final wav = 'RIFF....WAVE'.codeUnits;
  final heic = [0, 0, 0, 0x18, ...'ftypheic'.codeUnits];

  late Directory dir;
  late List<String> asked;

  File file(String name, List<int> bytes) =>
      File('${dir.path}/$name')..writeAsBytesSync(bytes);

  void native(Object? Function(String path) answer) =>
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'toJpeg');
        final path = (call.arguments as Map)['path'] as String;
        asked.add(path.split('/').last);
        return answer(path);
      });

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('s18');
    asked = [];
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
  });
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(channel, null);
    dir.deleteSync(recursive: true);
  });

  test('서버가 받는 형식은 이름과 상관없이 원본 그대로 올린다', () async {
    native((_) => fail('바꾸지 않아야 한다'));
    final paths = [
      file('a.heic', jpg).path, // 이름이 아니라 내용으로 본다
      file('b.png', png).path,
      file('c.gif', gif).path,
      file('d.webp', webp).path,
    ];
    final p = await preparePhotos(paths);
    expect(p.paths, paths);
    expect(p.converted, isEmpty);
  });

  test('HEIC만 JPG로 바꾸고 고른 순서를 지킨다. 다 쓰면 새로 만든 파일만 지운다', () async {
    final made = file('made.jpg', jpg);
    native((_) => made.path);
    final a = file('a.jpg', jpg),
        b = file('b.jpg', heic),
        c = file('c.png', png);
    final p = await preparePhotos([a.path, b.path, c.path]);
    expect(asked, ['b.jpg']);
    expect(p.paths, [a.path, made.path, c.path]);
    await p.deleteConverted();
    expect(made.existsSync(), isFalse);
    expect(a.existsSync() && b.existsSync() && c.existsSync(), isTrue);
    await p.deleteConverted(); // 이미 없어도 오류가 아니다
  });

  test('바꿀 수 없는 사진이 있으면 한 장도 올리지 않고, 앞에서 만든 파일을 지운다', () async {
    // 형식을 모르는 파일은 기기가 못 읽는다고만 해도 읽을 수 없는 사진이다
    for (final failure in <Object? Function()>[
      () => null,
      () => throw PlatformException(code: 'unreadable'),
    ]) {
      final made = file('made.jpg', jpg);
      native((path) => path.endsWith('a.heic') ? made.path : failure());
      final p = await preparePhotos([
        file('a.heic', heic).path,
        file('b.wav', wav).path,
        file('c.jpg', jpg).path,
      ]);
      expect(p.paths, isNull);
      expect(p.problem, PhotoProblem.unreadable);
      expect(made.existsSync(), isFalse);
    }
  });

  test('HEIC: 기기가 모르는 형식이면 unsupported, 읽을 줄 아는데 손상됐으면 unreadable이다', () async {
    for (final (failure, problem) in <(Object? Function(), PhotoProblem)>[
      (() => null, PhotoProblem.unsupported),
      (
        () => throw PlatformException(code: 'unreadable'),
        PhotoProblem.unreadable,
      ),
    ]) {
      native((_) => failure());
      final p = await preparePhotos([file('a.heic', heic).path]);
      expect(p.paths, isNull);
      expect(p.problem, problem);
    }
  });

  test('사진 탓이 아닌 실패(저장 공간 등)는 앞에서 만든 파일을 지우고 그대로 알린다', () async {
    final made = file('made.jpg', jpg);
    native(
      (path) => path.endsWith('a.heic')
          ? made.path
          : throw PlatformException(code: 'save_failed'),
    );
    await expectLater(
      preparePhotos([file('a.heic', heic).path, file('b.heic', heic).path]),
      throwsA(isA<PlatformException>()),
    );
    expect(made.existsSync(), isFalse);
  });

  test('기기에 사진의 형식을 알려 준다', () async {
    final mimes = <Object?>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      mimes.add((call.arguments as Map)['mime']);
      return file('made.jpg', jpg).path;
    });
    await preparePhotos([
      file('a', heic).path,
      file('b', [0, 0, 0, 0x18, ...'ftypavif'.codeUnits]).path,
      file('c', [0x49, 0x49, 0x2A, 0, 0, 0]).path,
      file('d', [0x4D, 0x4D, 0, 0x2A, 0, 0]).path,
      file('e', 'BM....'.codeUnits).path,
      file('f', wav).path,
    ]);
    expect(mimes, [
      'image/heic',
      'image/avif',
      'image/tiff',
      'image/tiff',
      'image/bmp',
      null,
    ]);
  });

  test('서버가 거절하면(400 INVALID_FILE) 두 기기 모두 실제 이유로 나눈다', () async {
    final original = ApiClient.instance.httpClientAdapter;
    addTearDown(() => ApiClient.instance.httpClientAdapter = original);
    ApiClient.instance.httpClientAdapter = FakeHttpAdapter(
      (o) async => o.method == 'GET'
          ? jsonResponse(200, {'success': true, 'data': <Object?>[]})
          : jsonResponse(400, {
              'success': false,
              'error': {'code': 'INVALID_FILE', 'message': '서버 문구'},
            }),
    );
    final good = file('a.jpg', jpg).path;
    // Android: 받는 형식인데 거절됐으면 손상된 것이다
    expect(
      await ActivityPhotosNotifier(7).upload([good]),
      UploadResult.unreadable,
    );
    // iPhone: 앱이 미리 보지 않으므로 거절된 뒤에 나눈다
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    for (final (paths, result) in [
      ([good], UploadResult.unreadable),
      ([good, file('empty', []).path], UploadResult.unreadable),
      ([good, file('b.heic', heic).path], UploadResult.invalidFile),
    ]) {
      expect(await ActivityPhotosNotifier(7).upload(paths), result);
    }
  });

  test('비었거나 아주 짧은 파일도 오류 없이 받지 않는 형식으로 본다', () async {
    native((_) => null);
    for (final bytes in [
      <int>[],
      [0xFF, 0xD8],
      'RIFF'.codeUnits,
    ]) {
      expect((await preparePhotos([file('x', bytes).path])).paths, isNull);
    }
  });

  test('iPhone은 고른 그대로 올린다 (바꾸지도, 읽어 보지도 않는다)', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    native((_) => fail('부르지 않아야 한다'));
    final p = await preparePhotos(['/없는/파일.heic']);
    expect(p.paths, ['/없는/파일.heic']);
  });

  test('올리기: 바꾸지 못하면 서버에 보내지 않고 이유를 나눈다', () async {
    for (final (problem, result) in [
      (PhotoProblem.unsupported, UploadResult.unsupported),
      (PhotoProblem.unreadable, UploadResult.unreadable),
    ]) {
      final n = ActivityPhotosNotifier(
        7,
        prepare: (_) async => PreparedPhotos.rejected(problem),
      );
      expect(await n.upload(['/a']), result);
      expect(n.state.uploading, isFalse);
    }
  });

  test('올리기가 실패해도 새로 만든 파일은 지운다', () async {
    final original = ApiClient.instance.httpClientAdapter;
    addTearDown(() => ApiClient.instance.httpClientAdapter = original);
    ApiClient.instance.httpClientAdapter = FakeHttpAdapter(
      (_) async => jsonResponse(500),
    );
    final made = file('made.jpg', jpg);
    final n = ActivityPhotosNotifier(
      7,
      prepare: (_) async =>
          PreparedPhotos(const ['/없는/파일.jpg'], converted: [made.path]),
    );
    expect(await n.upload(['/a']), UploadResult.failed);
    expect(made.existsSync(), isFalse);
  });

  test('올리기와 지우기가 다른 요청과 겹치면(409 CONCURRENT_REQUEST) 다른 실패와 구분한다', () async {
    final original = ApiClient.instance.httpClientAdapter;
    addTearDown(() => ApiClient.instance.httpClientAdapter = original);
    ApiClient.instance.httpClientAdapter = FakeHttpAdapter(
      (o) async => o.method == 'GET'
          ? jsonResponse(200, {'success': true, 'data': <Object?>[]})
          : jsonResponse(409, {
              'success': false,
              'error': {'code': 'CONCURRENT_REQUEST', 'message': '서버 문구'},
            }),
    );
    final n = ActivityPhotosNotifier(7);
    expect(await n.upload([file('a.jpg', jpg).path]), UploadResult.concurrent);
    expect(await n.delete(3), DeleteResult.concurrent);
    expect(n.state.busy, isFalse);
  });

  for (final (name, result, picked, message) in [
    (
      '바꾸지 못했을 때',
      UploadResult.unsupported,
      () async => ['/a.heic'],
      '이 형식의 사진은 올릴 수 없어요. JPG로 바꾸거나 그 사진을 빼고 다시 골라 주세요. 한 장도 올리지 않았어요.',
    ),
    (
      '읽을 수 없는 사진',
      UploadResult.unreadable,
      () async => ['/a.jpg'],
      '사진을 읽을 수 없어요. 다른 사진을 골라 주세요.',
    ),
    (
      'iPhone이 고른 사진을 읽지 못했을 때',
      UploadResult.done,
      () async => throw PlatformException(code: 'invalid_image'),
      '사진을 읽을 수 없어요. 다른 사진을 골라 주세요.',
    ),
  ]) {
    testWidgets('안내: $name', (tester) async {
      debugDefaultTargetPlatformOverride = null;
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            activityPhotosProvider.overrideWith((r, id) => _Fixed(result)),
            photoPickerProvider.overrideWithValue(picked),
          ],
          child: const MaterialApp(
            home: ActivityPhotosPage(activityId: 1, activityTitle: '활동'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(SmashButton, '사진 올리기'));
      await tester.pumpAndSettle();
      expect(find.text(message), findsOneWidget);
    });
  }
}

class _Fixed extends FakeActivityPhotosNotifier {
  _Fixed(this.result)
    : super(1, initial: const ActivityPhotosState(phase: PhotosPhase.ready));

  final UploadResult result;

  @override
  Future<UploadResult> upload(List<String> paths) async => result;
}
