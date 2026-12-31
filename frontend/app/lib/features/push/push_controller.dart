import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app.dart';
import '../home/provider/activity_provider.dart';
import '../home/provider/auth_provider.dart';
import '../home/provider/poll_provider.dart';
import '../home/provider/transport_provider.dart';
import 'open_routes.dart';
import 'push_source.dart';
import 'push_state.dart';
import 'push_target.dart';

/// 푸시 알림을 눌렀을 때의 이동과, 앱을 보는 중에 온 알림의 표시와 조용한 갱신.
///
/// | 앱 상태 | 받는 곳 | 하는 일 |
/// |---|---|---|
/// | 꺼져 있다가 알림을 눌러 시작 | [PushSource.initialMessage] | 로그인이 확인된 뒤 대상 화면으로 이동 |
/// | 앱이 켜져 있을 때 시스템 알림을 누름 | [PushSource.opened] | 대상 화면으로 이동. 하던 일이 사라질 수 있으면 먼저 묻는다 |
/// | 앱을 보는 중에 알림 도착 | [PushSource.foreground] | 화면을 바꾸지 않고 해당 데이터만 조용히 갱신. Android는 화면 위에 잠깐 보여 준다 (iPhone은 시스템이 보여 준다) |
///
/// - **이동은 항상 "홈 탭 위에 대상 화면을 쌓는" 모양**이다: 뒤로 가면 홈 탭이다. 열려 있던 다른 화면(시트, 쌓인 화면)은 먼저 닫는다
/// - 로그인이 풀려 있으면 로그인 화면이 뜨고, **로그인하면 원래 가려던 곳으로** 간다 (한 번만. 앱이 완전히 꺼지면 사라진다)
/// - 모르는 종류나 잘못된 알림은 앱을 열기만 하고 어디로도 보내지 않는다
/// - 알림은 대부분 부원도 받는 것이라 권한 확인은 서버(화면의 API 오류)에 맡긴다. 임원 전용 알림이 생기면 여기서 막는다
class PushController {
  PushController(this._ref, this._source);

  final Ref _ref;
  final PushSource _source;

  StreamSubscription<Map<String, Object?>>? _openedSub;
  StreamSubscription<PushMessage>? _foregroundSub;

  /// 로그인이 풀려 있어서 기다리는 이동
  PushTarget? _pending;
  int _noticeSeq = 0;
  int _bannerSeq = 0;
  bool _disposed = false;
  _OnResume? _onResume;

  /// 받기를 시작한다 (프로바이더가 만들어질 때 한 번)
  void start() {
    final onResume = _onResume = _OnResume(
      () => _ref.read(authProvider.notifier).retryPushRegistration(),
    );
    WidgetsBinding.instance.addObserver(onResume);
    _openedSub = _source.opened.listen(handleOpened);
    _foregroundSub = _source.foreground.listen(handleForeground);
    _source
        .initialMessage()
        .then((data) {
          if (!_disposed && data != null) _open(PushTarget.fromData(data));
        })
        .catchError((Object _) {});
    // 로그인되면 기다리던 이동을 한다
    _ref.listen<bool>(authProvider.select((state) => state.isLoggedIn), (
      previous,
      next,
    ) {
      if (next) {
        _dispatchPending();
      } else {
        _banner = null; // 다른 사람이 로그인했을 때 앞사람의 알림이 보이지 않게
      }
    });
  }

  void dispose() {
    _disposed = true;
    final onResume = _onResume;
    if (onResume != null) WidgetsBinding.instance.removeObserver(onResume);
    _openedSub?.cancel();
    _foregroundSub?.cancel();
  }

  /// 앱이 켜져 있는데 시스템 알림을 눌렀다 (백그라운드에서 돌아왔거나, iPhone에서 앱을 보는 중에 뜬 배너를 눌렀다).
  /// 하던 일이 사라질 수 있으면 화면 위에서 먼저 묻고, 아니면 바로 간다
  void handleOpened(Map<String, Object?> data) {
    final target = PushTarget.fromData(data);
    if (target != null &&
        _ref.read(authProvider).isLoggedIn &&
        _ref.read(openRoutesProvider).hasUnfinishedWork) {
      _banner = PushBanner(
        title: '', // 방금 누른 알림이라 내용은 다시 보이지 않고 묻기만 한다
        body: '',
        target: target,
        seq: ++_bannerSeq,
        asking: true,
      );
      return;
    }
    _open(target);
  }

  void _open(PushTarget? target) {
    if (target == null) return;
    _pending = target;
    _dispatchPending();
  }

  /// 앱을 보는 중에 알림이 왔다: 화면은 바꾸지 않고 해당 데이터만 조용히 맞춘다
  /// (Android에서는 화면 위에 알림을 보여 준다)
  void handleForeground(PushMessage message) {
    if (!_ref.read(authProvider).isLoggedIn) return;
    final target = PushTarget.fromData(message.data);
    _showBanner(message, target);
    switch (target) {
      case PollPushTarget():
        _ref.read(pollProvider.notifier).loadOpenPolls(silent: true);
      case ActivityPushTarget(:final activityId):
        _ref.read(activityProvider.notifier).loadTodayActivities(silent: true);
        _reloadTransport(activityId);
      case SettlementPushTarget():
      // 정산은 열 때 서버에서 받는다
      case HomePushTarget():
      // 회비와 개강 알림은 화면을 바꾸지 않고 따로 갱신할 것이 없다
      case null:
        break;
    }
  }

  set _banner(PushBanner? value) =>
      _ref.read(pushBannerProvider.notifier).state = value;

  /// Android는 앱을 보는 중에 온 알림을 시스템이 보여 주지 않아서 앱이 직접 보여 준다.
  /// iPhone은 시스템 배너가 이미 뜨므로(`main.dart`) 앱이 또 보여 주지 않는다
  void _showBanner(PushMessage message, PushTarget? target) {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    final title = message.title.trim();
    final body = message.body.trim();
    if (title.isEmpty && body.isEmpty) return;
    _banner = PushBanner(
      title: title,
      body: body,
      target: target,
      seq: ++_bannerSeq,
    );
  }

  /// 보이는 알림을 눌렀다: 하던 일이 사라질 수 있으면 먼저 묻고, 아니면 바로 간다 (갈 곳이 없는 알림은 닫기만 한다)
  void tapBanner() {
    final banner = _ref.read(pushBannerProvider);
    if (banner == null) return;
    if (banner.target != null &&
        _ref.read(openRoutesProvider).hasUnfinishedWork) {
      _banner = banner.ask();
    } else {
      openBanner();
    }
  }

  /// 보이는 알림이 가리키는 곳으로 간다 (알림을 눌러 들어온 것과 같다)
  void openBanner() {
    final target = _ref.read(pushBannerProvider)?.target;
    _banner = null;
    _open(target);
  }

  /// 홈 카드가 이미 보여 주고 있는 호차를 다시 받는다 (호차 배정도 활동 알림으로 온다. 카드는 처음 뜰 때만 호차를 받는다).
  /// 아직 보인 적이 없으면 카드가 뜰 때 받으므로 아무것도 하지 않는다
  void _reloadTransport(int activityId) {
    final transport = transportByActivityProvider(activityId);
    if (_ref.exists(transport)) {
      _ref.read(transport.notifier).loadGroups(activityId, silent: true);
    }
  }

  void _dispatchPending() {
    final target = _pending;
    if (target == null) return;
    // 로그인이 풀려 있으면 기다린다 (라우터가 로그인 화면을 보인다. 로그인하면 이어서 간다)
    if (!_ref.read(authProvider).isLoggedIn) return;
    _pending = null;
    _go(target);
  }

  void _notify(String message) {
    _ref.read(pushNoticeProvider.notifier).state = PushNotice(
      message,
      ++_noticeSeq,
    );
  }

  Future<void> _go(PushTarget target) async {
    final router = _ref.read(routerProvider);
    // 열려 있던 쌓인 화면, 시트, 대화상자를 닫고 홈 탭을 맨 아래로 둔다
    router.routerDelegate.navigatorKey.currentState?.popUntil(
      (route) => route.isFirst,
    );
    _ref.read(pushShowHomeTabProvider.notifier).state = true;
    router.go('/home');
    switch (target) {
      case PollPushTarget(:final pollId):
        await router.push('/home/poll/$pollId');
        // 상세에서 돌아왔다: 아래에 그대로 있던 홈의 "진행 중인 투표"를 서버 값으로 맞춘다
        if (_disposed || !_ref.read(authProvider).isLoggedIn) return;
        _ref.read(pollProvider.notifier).loadOpenPolls(silent: true);
      case SettlementPushTarget(:final activityId, :final transportGroupId):
        router.push('/home/settlement/$activityId/$transportGroupId');
      case HomePushTarget():
        // 홈 탭만 보인다 (위에서 이미 홈으로 갔다)
        break;
      case ActivityPushTarget(:final activityId):
        // 오늘 활동 카드가 있는 홈 탭에 둔다. 그 활동이 목록에 없으면(지났거나 취소) 알려 준다
        final notifier = _ref.read(activityProvider.notifier);
        _reloadTransport(activityId);
        await notifier.loadTodayActivities(silent: true);
        if (_disposed) return;
        final state = _ref.read(activityProvider);
        final found = state.activities.any((a) => a.activityId == activityId);
        if (!found && state.loadError == null) {
          _notify(PushMessages.activityGone);
        }
    }
  }
}

/// 로그인한 사용자가 바뀌어도 하나만 있고, 라우터가 만들 때 함께 시작한다
final pushControllerProvider = Provider<PushController>((ref) {
  final controller = PushController(ref, ref.watch(pushSourceProvider));
  controller.start();
  ref.onDispose(controller.dispose);
  return controller;
});

/// 앱이 화면으로 돌아올 때마다 [action]을 부른다
class _OnResume with WidgetsBindingObserver {
  _OnResume(this.action);

  final VoidCallback action;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) action();
  }
}
