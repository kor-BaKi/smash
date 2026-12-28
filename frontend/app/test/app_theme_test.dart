import 'package:app/core/design/smash_theme.dart';
import 'package:app/core/design/components/smash_sheet.dart';
import 'package:app/app.dart';
import 'package:app/core/api/api_client.dart';
import 'package:app/core/design/colors.dart';
import 'package:app/dev/screens/fake_auth.dart';
import 'package:app/features/home/provider/auth_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_http.dart';
import 'support/screen_pump.dart';

/// 앱에는 라이트 테마 하나뿐이다: 기기가 다크 모드여도 색이 바뀌지 않는다
void main() {
  setUpAll(loadPretendard);

  for (final device in Brightness.values) {
    testWidgets('기기가 $device여도 앱은 밝은 화면이다', (tester) async {
      final original = ApiClient.instance.httpClientAdapter;
      ApiClient.instance.httpClientAdapter = FakeHttpAdapter(
        (o) async => jsonResponse(500),
      );
      addTearDown(() => ApiClient.instance.httpClientAdapter = original);
      tester.platformDispatcher.platformBrightnessTestValue = device;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [authProvider.overrideWith((r) => FakeAuthNotifier())],
          child: const SmashApp(),
        ),
      );
      await tester.pumpAndSettle();
      final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(app.themeMode, ThemeMode.light);
      expect(app.darkTheme, isNull);
      final theme = Theme.of(tester.element(find.byType(Scaffold).first));
      expect(theme.brightness, Brightness.light);
      expect(theme.scaffoldBackgroundColor, SmashColors.background);
      expect(theme.colorScheme.primary, SmashColors.brand);
    });
  }

  testWidgets('시트의 둥근 모서리는 한 번만 자른다 (테마의 clipBehavior를 쓰지 않는다)', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: SmashTheme.light(),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showSmashSheet<void>(
              context: context,
              title: '제목',
              builder: (_) => const SizedBox(height: 100),
            ),
            child: const Text('열기'),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(TextButton));
    await tester.pumpAndSettle();
    final sheet = tester.widget<BottomSheet>(find.byType(BottomSheet));
    expect(sheet.clipBehavior, Clip.none);
  });
}
