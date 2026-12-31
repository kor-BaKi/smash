import 'package:app/app.dart';
import 'package:app/core/api/api_client.dart';
import 'package:app/dev/screens/fake_activity.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/dev/screens/fake_profile.dart';
import 'package:app/dev/screens/fake_push.dart';
import 'package:app/dev/screens/home_tab_states.dart';
import 'package:app/features/auth/model/auth_model.dart';
import 'package:app/features/home/provider/activity_provider.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:app/features/home/provider/profile_data_source.dart';
import 'package:app/features/home/provider/transport_provider.dart';
import 'package:app/features/push/push_source.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_http.dart';

/// 진짜 앱 껍데기([SmashApp]: 라우터, 테마, 알림 배너)를 가짜 로그인, 가짜 서버, 가짜 알림 통로로 띄운다
class RealApp {
  RealApp._(this.auth, this.push, this.http);

  final FakeAuthNotifier auth;
  final FakePushSource push;
  final FakeHttpAdapter http;

  static Future<RealApp> start(
    WidgetTester tester, {
    UserInfo? user,
    bool loggedIn = true,
    Size size = const Size(390, 844),
    double textScale = 1,
    Map<String, Object?>? initialPush,
  }) async {
    FlutterSecureStorage.setMockInitialValues({});
    final before = ApiClient.instance.httpClientAdapter;
    final http = FakeHttpAdapter((o) async {
      Object? data;
      if (o.method == 'GET' && RegExp(r'/polls/\d+$').hasMatch(o.path)) {
        data = _poll;
      } else if (o.method == 'GET' && o.path.endsWith('/polls')) {
        data = <Object?>[];
      } else {
        return jsonResponse(404, {
          'success': false,
          'error': {'code': 'RESOURCE_NOT_FOUND', 'message': '없음'},
        });
      }
      return jsonResponse(200, {'success': true, 'data': data});
    });
    ApiClient.instance.httpClientAdapter = http;
    final push = FakePushSource(initial: initialPush);
    addTearDown(() {
      ApiClient.instance.httpClientAdapter = before;
      return push.close();
    });
    final auth = FakeAuthNotifier(
      initial: loggedIn
          ? AuthState(user: user ?? galleryMemberWithGroup)
          : const AuthState(),
    );
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((r) => auth),
          pushSourceProvider.overrideWithValue(push),
          profileDataSourceProvider.overrideWithValue(FakeProfileDataSource()),
          activityProvider.overrideWith((r) => FakeActivityNotifier()),
          transportByActivityProvider.overrideWith(
            (r, id) => FakeTransportNotifier(),
          ),
        ],
        child: const SmashApp(),
      ),
    );
    await tester.pumpAndSettle();
    return RealApp._(auth, push, http);
  }

  static const _poll = {
    'id': 1,
    'title': '가짜 투표',
    'description': null,
    'isAnonymous': false,
    'isClosed': false,
    'isExpired': false,
    'closedAt': null,
    'createdAt': '2026-12-01T10:00:00',
    'myVotedOptionId': null,
    'options': <Object?>[],
  };
}
