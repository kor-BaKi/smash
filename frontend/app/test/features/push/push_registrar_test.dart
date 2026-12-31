import 'dart:async';

import 'package:app/features/push/push_registrar.dart';
import 'package:dio/dio.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';

/// 알림 토큰 등록의 재시도: 간격, 멈추는 때, 다시 시작하는 때
void main() {
  late StreamController<String> changes;
  late List<(String, CancelToken)> saved;
  late int asked;
  late Duration now;
  Future<String?> Function()? token;
  Future<void> Function()? save;

  Object playServicesMissing() => FirebaseException(
    plugin: 'firebase_messaging',
    code: 'unknown',
    message: 'java.io.IOException: MISSING_INSTANCEID_SERVICE',
  );

  setUp(() {
    changes = StreamController<String>.broadcast(sync: true);
    addTearDown(changes.close);
    saved = [];
    asked = 0;
    now = Duration.zero;
    token = null;
    save = null;
  });

  PushRegistrar make({Stream<String> Function()? tokenChanges}) {
    final r = PushRegistrar(
      token: () {
        asked++;
        return token?.call() ?? Future.value('t');
      },
      tokenChanges: tokenChanges ?? () => changes.stream,
      save: (t, cancel) {
        saved.add((t, cancel));
        return save?.call() ?? Future.value();
      },
      uptime: () => now,
    );
    addTearDown(r.stop);
    return r;
  }

  Future<void> pass(WidgetTester tester, Duration d) async {
    now += d;
    await tester.pump(d);
    await tester.pump();
  }

  Future<void> fail() async => throw StateError('x');
  const ms = Duration(milliseconds: 1);
  final total = PushRegistrar.retryDelays.fold(Duration.zero, (a, b) => a + b);

  testWidgets('실패하면 간격을 늘리며 정한 횟수만 다시 하고 멈춘다', (tester) async {
    save = fail;
    await make().start();
    expect(saved, hasLength(1));
    var n = 1;
    Duration? before;
    for (final d in PushRegistrar.retryDelays) {
      expect(before == null || d > before, isTrue);
      before = d;
      await pass(tester, d - ms);
      expect(saved, hasLength(n));
      await pass(tester, ms);
      expect(saved, hasLength(++n));
    }
    await pass(tester, const Duration(days: 1));
    expect(saved, hasLength(n));
  });

  testWidgets('성공하면 멈추고, 화면 복귀나 연결 복귀에도 다시 보내지 않는다', (tester) async {
    save = fail;
    final r = make();
    await r.start();
    save = null;
    await pass(tester, PushRegistrar.retryDelays.first);
    expect(saved, hasLength(2));
    await pass(tester, total);
    r
      ..retry()
      ..connectionChanged(false)
      ..connectionChanged(true);
    await pass(tester, total);
    expect(saved, hasLength(2));
  });

  testWidgets('토큰을 받지 못하거나 응답이 없어도 다시 시도한다', (tester) async {
    Future<String?> hangs() => Completer<String?>().future;
    for (final failure in <Future<String?> Function()>[
      () async => null,
      () async => '',
      () async => throw FirebaseException(
        plugin: 'firebase_messaging',
        message: 'java.io.IOException: SERVICE_NOT_AVAILABLE',
      ),
      hangs,
    ]) {
      asked = 0;
      saved.clear();
      token = failure;
      final r = make();
      unawaited(r.start());
      await tester.pump();
      if (failure == hangs) await pass(tester, PushRegistrar.tokenTimeout);
      expect(saved, isEmpty);
      token = null;
      await pass(tester, PushRegistrar.retryDelays.first);
      expect(saved.map((s) => s.$1), ['t']);
      r.stop();
    }
  });

  testWidgets('모두 실패한 뒤: 화면으로 돌아오면 처음부터 다시 한다', (tester) async {
    save = fail;
    final r = make();
    await r.start();
    for (final d in PushRegistrar.retryDelays) {
      await pass(tester, d);
    }
    final n = saved.length;
    // 바로 돌아오면 최소 간격까지 기다렸다가 한 번만 한다
    r
      ..retry()
      ..retry();
    await pass(tester, PushRegistrar.minRetryInterval - ms);
    expect(saved, hasLength(n));
    await pass(tester, ms);
    expect(saved, hasLength(n + 1));
    await pass(tester, PushRegistrar.retryDelays.first);
    expect(saved, hasLength(n + 2), reason: '재시도 간격도 처음부터이다');
    r.stop();
  });

  testWidgets('화면 복귀가 이미 곧 할 재시도를 늦추지 않는다', (tester) async {
    save = fail;
    final r = make();
    await r.start();
    r.retry();
    await pass(tester, PushRegistrar.retryDelays.first);
    expect(saved, hasLength(2));
    r.stop();
  });

  testWidgets('연결 복귀: 끊겼다가 돌아온 때만 다시 한다. 오류 응답이 이어지는 것은 복귀가 아니다', (
    tester,
  ) async {
    save = fail;
    final r = make();
    await r.start();
    for (final d in PushRegistrar.retryDelays) {
      await pass(tester, d);
    }
    final n = saved.length;
    await pass(tester, const Duration(minutes: 1));
    r
      ..connectionChanged(true)
      ..connectionChanged(true)
      ..connectionChanged(false)
      ..connectionChanged(false);
    await pass(tester, ms);
    expect(saved, hasLength(n));
    save = null;
    r.connectionChanged(true);
    await pass(tester, ms);
    expect(saved, hasLength(n + 1));
  });

  testWidgets('멈추면 남은 재시도와 보내던 요청을 취소하고, 늦게 받은 토큰도 보내지 않는다', (tester) async {
    save = fail;
    final r = make();
    await r.start();
    r.stop();
    await pass(tester, total);
    r
      ..retry()
      ..connectionChanged(false)
      ..connectionChanged(true);
    changes.add('new');
    await pass(tester, total);
    expect(saved, hasLength(1));

    final gate = Completer<void>();
    save = () => gate.future;
    unawaited(r.start());
    await tester.pump();
    expect(saved, hasLength(2));
    r.stop();
    expect(saved.last.$2.isCancelled, isTrue);
    expect(r.sentToken, 't', reason: '로그아웃이 지울 수 있게 남긴다');
    gate.completeError(StateError('cancelled'));
    await pass(tester, total);
    expect(saved, hasLength(2));

    final late = Completer<String?>();
    token = () => late.future;
    unawaited(r.start());
    await tester.pump();
    r.stop();
    late.complete('old');
    await pass(tester, total);
    expect(saved, hasLength(2));
  });

  testWidgets('다시 시작하면(다른 계정) 앞 시도는 아무것도 하지 않는다', (tester) async {
    final first = Completer<String?>();
    token = () => first.future;
    final r = make();
    unawaited(r.start());
    token = () async => 'second';
    await r.start();
    first.complete('first');
    await pass(tester, total);
    expect(saved.map((s) => s.$1), ['second']);
    expect(changes.hasListener, isTrue);
  });

  testWidgets('등록이 실패해도 토큰 변경을 듣고, 새 토큰은 처음부터 시도한다', (tester) async {
    token = () async => throw StateError('x');
    final r = make();
    await r.start();
    changes.add('new');
    await tester.pump();
    expect(saved.map((s) => s.$1), ['new']);
    expect(r.sentToken, 'new');
    changes.add('new');
    await pass(tester, total);
    expect(saved, hasLength(1), reason: '이미 등록한 토큰이다');
    changes.add('newer');
    await tester.pump();
    expect(saved.map((s) => s.$1), ['new', 'newer']);
  });

  testWidgets('보내는 중에 토큰이 바뀌면 앞 요청을 취소하고 새 토큰을 보낸다', (tester) async {
    save = () => Completer<void>().future;
    final r = make();
    unawaited(r.start());
    await tester.pump();
    changes.add('t');
    await tester.pump();
    expect(saved, hasLength(1), reason: '보내는 중인 토큰이다');
    save = null;
    changes.add('new');
    await tester.pump();
    expect(saved.first.$2.isCancelled, isTrue);
    expect(saved.map((s) => s.$1), ['t', 'new']);
  });

  testWidgets('알림 서비스를 쓸 수 없어도 오류를 내지 않는다', (tester) async {
    token = () => throw StateError('no firebase');
    final r = make(tokenChanges: () => throw StateError('no firebase'));
    await r.start();
    expect(saved, isEmpty);
    r.stop();
  });

  testWidgets('Google Play 서비스가 없으면 더 시도하지 않는다. 토큰이 오면 등록한다', (tester) async {
    token = () async => throw playServicesMissing();
    final r = make();
    await r.start();
    await pass(tester, total);
    r
      ..retry()
      ..connectionChanged(false)
      ..connectionChanged(true);
    await pass(tester, total);
    expect(asked, 1);
    changes.add('t');
    await tester.pump();
    expect(saved, hasLength(1));
  });
}
