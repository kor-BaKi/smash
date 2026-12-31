import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/components/components.dart';
import '../../../core/design/tokens.dart';
import '../../home/provider/auth_provider.dart';
import '../auth_messages.dart';
import '../startup_check.dart';

/// 앱을 켤 때 로그인을 확인하는 동안의 화면 (`/start`). 확인이 끝나면 라우터가 홈이나 로그인 화면으로 보낸다.
///
/// - 금방 끝나면 빈 바탕만 보이다가 홈이 나온다 (번쩍이지 않게). [indicatorDelay]를 넘기면 불러오는 표시를 보인다
/// - 실패하면 까닭과 "다시 시도"를 보이고, [retryDelays] 간격으로 저절로 다시 한다. 앱이 화면으로 돌아와도 다시 한다.
///   보이지 않는 동안은 쉰다. 여러 사람의 요청이 한꺼번에 몰리지 않게 간격을 조금씩 어긋나게 한다
/// - 서버에 닿지 않아도 로그아웃할 수 있다
class StartupPage extends ConsumerStatefulWidget {
  const StartupPage({super.key});

  static const indicatorDelay = Duration(milliseconds: 500);

  /// 저절로 다시 하는 간격. 마지막 값을 되풀이한다 (배포로 서버가 멈추는 약 16초 뒤에 오래 기다리지 않게)
  static const retryDelays = [3, 4, 5, 6, 8, 10, 15];

  /// 연결이 끊긴 동안은 서버에 닿지 않으므로 더 자주 해서, 연결이 돌아오면 금방 들어간다
  static const maxOfflineDelay = 5;

  /// 간격을 이 비율까지 늘린다
  static const jitter = 0.25;

  /// 화면으로 돌아왔을 때도 마지막 확인에서 이만큼은 띄운다
  static const minInterval = Duration(seconds: 2);

  @override
  ConsumerState<StartupPage> createState() => _StartupPageState();
}

class _StartupPageState extends ConsumerState<StartupPage>
    with WidgetsBindingObserver {
  final _random = Random();
  late final Timer _indicatorTimer;
  bool _showIndicator = false;
  Timer? _retry;
  int _retries = 0;
  bool _visible = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _indicatorTimer = Timer(
      StartupPage.indicatorDelay,
      () => setState(() => _showIndicator = true),
    );
    ref.listenManual(
      authProvider.select((s) => s.startup.failed && !s.startupRetrying),
      (_, waiting) {
        if (waiting) _schedule();
      },
      fireImmediately: true,
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _indicatorTimer.cancel();
    _retry?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_visible) return;
      _visible = true;
      _retries = 0;
      _wait(StartupPage.minInterval);
    } else if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      _visible = false;
      _retry?.cancel();
    }
  }

  void _schedule() {
    var seconds = StartupPage
        .retryDelays[min(_retries++, StartupPage.retryDelays.length - 1)];
    if (ref.read(authProvider).startup == StartupCheck.offline) {
      seconds = min(seconds, StartupPage.maxOfflineDelay);
    }
    final stretch = 1 + _random.nextDouble() * StartupPage.jitter;
    _wait(Duration(milliseconds: (seconds * 1000 * stretch).round()));
  }

  void _wait(Duration delay) {
    _retry?.cancel();
    if (!_visible || !ref.read(authProvider).startup.failed) return;
    _retry = Timer(delay, _check);
  }

  void _check() {
    _retry?.cancel();
    ref.read(authProvider.notifier).checkToken();
  }

  void _retryNow() {
    _retries = 0;
    _check();
  }

  Future<void> _logout() async {
    final confirmed = await showSmashConfirm(
      context: context,
      title: '로그아웃',
      message: '이 기기에서 로그아웃 할까요?\n다시 쓰려면 연결된 뒤에 로그인해야 해요.',
      confirmLabel: '로그아웃',
    );
    if (!confirmed || !mounted) return;
    _retry?.cancel();
    await ref.read(authProvider.notifier).logoutFromStartup();
  }

  @override
  Widget build(BuildContext context) {
    final (startup, retrying) = ref.watch(
      authProvider.select((s) => (s.startup, s.startupRetrying)),
    );
    return SmashScaffold(
      body: startup.failed
          ? _failed(startup == StartupCheck.offline, retrying)
          : Center(
              child: _showIndicator
                  ? Semantics(
                      label: StartupMessages.checking,
                      liveRegion: true,
                      child: const CircularProgressIndicator(
                        color: SmashColors.brand,
                      ),
                    )
                  : null,
            ),
    );
  }

  Widget _failed(bool offline, bool retrying) => SmashFillScroll(
    alwaysScrollable: false,
    child: Padding(
      padding: const EdgeInsets.all(SmashSpacing.md),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SmashStateMessage(
            icon: offline ? Icons.wifi_off_outlined : Icons.cloud_off_outlined,
            title: offline
                ? StartupMessages.offlineTitle
                : StartupMessages.serverTitle,
            message: offline
                ? StartupMessages.offlineMessage
                : StartupMessages.serverMessage,
            liveRegion: true,
          ),
          SmashButton(
            label: '다시 시도',
            isLoading: retrying,
            onPressed: retrying ? null : _retryNow,
          ),
          const SizedBox(height: SmashSpacing.sm),
          SmashButton(
            label: '로그아웃',
            variant: SmashButtonVariant.secondary,
            onPressed: _logout,
          ),
        ],
      ),
    ),
  );
}
