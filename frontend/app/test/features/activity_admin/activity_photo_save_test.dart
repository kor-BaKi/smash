import 'dart:async';
import 'dart:convert';

import 'package:app/core/api/activity_photo_api.dart';
import 'package:app/core/api/api_client.dart';
import 'package:app/core/design/components/components.dart';
import 'package:app/dev/screens/fake_activity_admin.dart';
import 'package:app/features/activity_admin/activity_photos_page.dart';
import 'package:app/features/activity_admin/activity_photos_provider.dart';
import 'package:app/features/home/model/activity_photo_model.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gal/gal.dart';

import '../../support/fake_http.dart';
import '../../support/screen_pump.dart';

/// 크게 보기의 사진 저장: 현재 사진의 원본 바이트로 한 번만, 권한 거부와 실패 구분, 사진 받기 경로 불변
void main() {
  setUpAll(loadPretendard);

  ActivityPhotoInfo ph(int id) => ActivityPhotoInfo(
    id: id,
    url: 'https://x.test/files/photos/$id.jpg',
    uploadedBy: '임원',
    createdAt: '2026-12-10T15:00',
  );

  Uint8List bytesOf(int id) => Uint8List.fromList(utf8.encode('photo-$id'));

  Finder save() => find.widgetWithText(SmashButton, '사진 저장');

  Future<void> open(
    WidgetTester tester, {
    required PhotoSaver saver,
    PhotoBytesLoader? loader,
    List<String>? loaded,
    int initial = 2,
    bool settle = true,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final fake = FakeActivityPhotosNotifier(
      1,
      initial: ActivityPhotosState(
        phase: PhotosPhase.ready,
        photos: [ph(1), ph(2), ph(3)],
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          activityPhotosProvider.overrideWith((r, id) => fake),
          photoBytesLoaderProvider.overrideWithValue(
            loader ??
                (url) async {
                  loaded?.add(url);
                  return bytesOf(
                    int.parse(
                      RegExp(r'/(\d+)\.jpg').firstMatch(url)!.group(1)!,
                    ),
                  );
                },
          ),
          photoSaverProvider.overrideWithValue(saver),
        ],
        child: MaterialApp(
          home: ActivityPhotoViewerPage(activityId: 1, initialPhotoId: initial),
        ),
      ),
    );
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  GalException gal(GalExceptionType type) => GalException(
    type: type,
    platformException: PlatformException(code: 'x'),
    stackTrace: StackTrace.empty,
  );

  group('저장 호출', () {
    testWidgets('현재 사진의 원본 바이트로 한 번 저장하고 성공 안내를 한다', (tester) async {
      final saved = <Uint8List>[];
      await open(tester, saver: (b) async => saved.add(b));
      await tester.tap(save());
      await tester.pumpAndSettle();
      expect(saved, hasLength(1));
      expect(
        saved.single,
        bytesOf(2),
        reason: '보고 있는 사진(2번)의 받은 바이트 그대로 (다시 압축하지 않는다)',
      );
      expect(find.text('사진을 저장했어요.'), findsOneWidget);
    });

    testWidgets('저장 중에는 단추가 잠기고 연타해도 한 번만 저장한다', (tester) async {
      final gate = Completer<void>();
      var calls = 0;
      await open(
        tester,
        saver: (b) {
          calls++;
          return gate.future;
        },
      );
      await tester.tap(save());
      await tester.pump();
      expect(tester.widget<SmashButton>(save()).isLoading, isTrue);
      await tester.tap(save(), warnIfMissed: false);
      await tester.tap(save(), warnIfMissed: false);
      await tester.pump();
      expect(calls, 1);
      gate.complete();
      await tester.pumpAndSettle();
      expect(tester.widget<SmashButton>(save()).isLoading, isFalse);
      expect(calls, 1);
    });

    testWidgets('이전과 다음으로 넘기면 지금 보는 사진이 저장된다', (tester) async {
      final saved = <Uint8List>[];
      await open(tester, saver: (b) async => saved.add(b));
      await tester.tap(find.widgetWithText(SmashButton, '다음'));
      await tester.pumpAndSettle();
      await tester.tap(save());
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(SmashButton, '이전'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(SmashButton, '이전'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5)); // 안내가 사라지게
      await tester.tap(save());
      await tester.pumpAndSettle();
      expect(saved, [bytesOf(3), bytesOf(1)]);
    });

    testWidgets('사진은 사진마다 한 번만 받는다 (저장하거나 넘겨서 다시 그려도 다시 받지 않는다)', (
      tester,
    ) async {
      final loaded = <String>[];
      await open(tester, saver: (b) async {}, loaded: loaded);
      await tester.tap(save());
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(SmashButton, '다음'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(SmashButton, '이전'));
      await tester.pumpAndSettle();
      expect(loaded.where((u) => u.endsWith('/2.jpg')), hasLength(1));
      expect(loaded.where((u) => u.endsWith('/3.jpg')), hasLength(1));
    });
  });

  group('안내', () {
    testWidgets('권한 거부는 다음 행동이 있는 안내', (tester) async {
      await open(
        tester,
        saver: (b) async => throw gal(GalExceptionType.accessDenied),
      );
      await tester.tap(save());
      await tester.pumpAndSettle();
      expect(find.text('사진 저장 권한이 필요해요. 설정에서 허용해 주세요.'), findsOneWidget);
      expect(find.text('저장하지 못했어요. 다시 시도해 주세요.'), findsNothing);
      expect(
        tester.widget<SmashButton>(save()).onPressed,
        isNotNull,
        reason: '다시 누를 수 있다',
      );
    });

    testWidgets('그 밖의 실패는 다시 시도 안내', (tester) async {
      await open(
        tester,
        saver: (b) async => throw gal(GalExceptionType.unexpected),
      );
      await tester.tap(save());
      await tester.pumpAndSettle();
      expect(find.text('저장하지 못했어요. 다시 시도해 주세요.'), findsOneWidget);
      expect(find.textContaining('권한'), findsNothing);
    });

    testWidgets('갤러리 예외가 아닌 오류도 실패 안내 (삼키지 않고 구분)', (tester) async {
      await open(tester, saver: (b) async => throw StateError('x'));
      await tester.tap(save());
      await tester.pumpAndSettle();
      expect(find.text('저장하지 못했어요. 다시 시도해 주세요.'), findsOneWidget);
    });

    testWidgets('사진을 아직 못 받았으면 저장을 누를 수 없고 이유를 알린다', (tester) async {
      var calls = 0;
      final never = Completer<Uint8List>();
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await open(
        tester,
        saver: (b) async => calls++,
        loader: (url) => never.future,
        settle: false,
      );
      expect(tester.widget<SmashButton>(save()).onPressed, isNull);
      expect(find.text('사진을 불러오는 중이라 아직 저장할 수 없어요.'), findsOneWidget);
      await tester.tap(save(), warnIfMissed: false);
      await tester.pump();
      expect(calls, 0);
    });

    testWidgets('사진을 받지 못했으면 그 이유로 알린다', (tester) async {
      await open(
        tester,
        saver: (b) async {},
        loader: (url) => Future.error('x'),
      );
      expect(tester.widget<SmashButton>(save()).onPressed, isNull);
      expect(find.text('사진을 불러오지 못해서 저장할 수 없어요.'), findsOneWidget);
    });

    testWidgets('스크린리더 이름은 "사진 저장"이고 저장 중에는 처리 중이 붙는다', (tester) async {
      final gate = Completer<void>();
      await open(tester, saver: (b) => gate.future);
      expect(find.bySemanticsLabel('사진 저장'), findsOneWidget);
      await tester.tap(save());
      await tester.pump();
      expect(find.bySemanticsLabel('사진 저장, 처리 중'), findsOneWidget);
      gate.complete();
      await tester.pumpAndSettle();
    });
  });

  group('저장 함수와 서버 호출', () {
    test('savePhotoBytes: 결과를 종류로 나눈다', () async {
      final b = Uint8List.fromList([1]);
      expect(await savePhotoBytes((x) async {}, b), PhotoSaveResult.done);
      expect(
        await savePhotoBytes(
          (x) async => throw gal(GalExceptionType.accessDenied),
          b,
        ),
        PhotoSaveResult.denied,
      );
      expect(
        await savePhotoBytes(
          (x) async => throw gal(GalExceptionType.notEnoughSpace),
          b,
        ),
        PhotoSaveResult.failed,
      );
      expect(
        await savePhotoBytes((x) async => throw 'x', b),
        PhotoSaveResult.failed,
      );
    });

    test('기본 사진 받기는 기존 API 그대로이고 GET으로 바이트를 받는다 (경로 불변)', () async {
      FlutterSecureStorage.setMockInitialValues({});
      final original = ApiClient.instance.httpClientAdapter;
      addTearDown(() => ApiClient.instance.httpClientAdapter = original);
      final http = FakeHttpAdapter(
        (o) async => ResponseBody.fromBytes([9, 8, 7], 200),
      );
      ApiClient.instance.httpClientAdapter = http;
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(
        container.read(photoBytesLoaderProvider),
        same(ActivityPhotoApi.fetchPhotoBytes),
      );
      final got = await container.read(photoBytesLoaderProvider)(
        'https://x.test/files/photos/5.jpg',
      );
      expect(got, [9, 8, 7]);
      expect(http.requests.single.method, 'GET');
      expect(
        http.requests.single.uri.toString(),
        'https://x.test/files/photos/5.jpg',
      );
      expect(http.requests.single.responseType, ResponseType.bytes);
    });
  });
}
