import 'package:flutter/material.dart';

import '../../core/design/components/components.dart';
import '../../features/push/push_banner.dart';
import '../../features/push/push_state.dart';
import '../../features/push/push_target.dart';
import 'screen_entry.dart';

/// 앱을 보는 중에 온 알림의 배너 (Android). 앱에서는 모든 화면 위에 잠깐 떴다가 사라진다
class _PushBannerDemo extends StatelessWidget {
  const _PushBannerDemo(this.banner);

  final PushBanner banner;

  @override
  Widget build(BuildContext context) => SmashScaffold(
    body: Align(
      alignment: Alignment.topCenter,
      child: MediaQuery(
        // 이 화면의 틀이 이미 상태 표시줄을 피했다
        data: MediaQuery.of(context).removePadding(removeTop: true),
        child: PushBannerCard(
          banner: banner,
          onOpen: () {},
          onConfirm: () {},
          onClose: () {},
        ),
      ),
    ),
  );
}

ScreenEntry _entry(String name, PushBanner banner) => ScreenEntry(
  name: '알림 배너: $name',
  description: '앱을 보는 중에 온 알림 (Android)',
  path: '/push-banner',
  builder: (_) => _PushBannerDemo(banner),
  states: const [ScreenState('보임', overrides: [])],
);

const _short = PushBanner(
  title: '새 투표가 열렸어요',
  body: 'MT 날짜 정하기',
  target: PollPushTarget(1),
  seq: 1,
);

final List<ScreenEntry> pushBannerScreenEntries = [
  _entry('짧은 글', _short),
  _entry(
    '긴 글',
    const PushBanner(
      title: '다음 달 정기 모임 장소와 시간을 함께 정해 봐요, 모두 꼭 참여해 주세요',
      body:
          '아직 응답하지 않았어요. 오늘 오후 1시 30분까지 참여 여부를 알려 주면 호차를 정할 수 있어요. 늦으면 같이 이동하지 못할 수 있어요.',
      target: HomePushTarget(),
      seq: 1,
    ),
  ),
  _entry('이동할지 묻기', _short.ask()),
];
