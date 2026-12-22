import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../features/invite_code_admin/invite_code_messages.dart';
import '../../features/invite_code_admin/invite_code_page.dart';
import '../../features/invite_code_admin/invite_code_provider.dart';
import '../../features/invite_code_admin/invite_code_remote.dart';
import 'fake_invite_code.dart';
import 'screen_entry.dart';

final _preset = Provider<InviteCodePreset?>((ref) => null);

InviteCodeState _ready({
  bool active = true,
  bool noCode = false,
  InviteBusy busy = InviteBusy.none,
  bool? pending,
  InviteError? error,
}) => InviteCodeState(
  phase: InvitePhase.ready,
  code: noCode ? null : fakeInviteCode(active: active),
  busy: busy,
  pendingActive: pending,
  error: error,
);

List<Override> _o({
  InviteCodeState initial = const InviteCodeState(),
  FakeInviteCodeRemote? remote,
  InviteCodePreset? preset,
}) {
  final r = remote ?? FakeInviteCodeRemote();
  return [
    inviteCodeRemoteProvider.overrideWithValue(r),
    inviteCodeAdminProvider.overrideWith(
      (ref) => PresetInviteCodeNotifier(remote: r, initial: initial),
    ),
    _preset.overrideWithValue(preset),
  ];
}

final inviteCodeScreenEntry = ScreenEntry(
  name: '가입코드 관리 (S11b)',
  description:
      '모든 가입자가 가입할 때 입력하는 공용 코드 하나를 본다. 코드는 항상 보이고 4글자씩 끊어 보이며, "복사"는 끊김 없는 원래 코드를 복사한다(꺼져 있어도 된다). 상태 칩("사용 중"/"꺼져 있어요")과 스위치로 켜고 끄고(바로 저장, 실패하면 되돌림), "코드 다시 만들기"는 확인 시트를 거친다(이전 코드는 바로 쓸 수 없게 되고 꺼 둔 코드도 켜진다). 오류는 코드별 문구를 토스트와 화면(시트) 안에 함께 보인다. 실기기에서 "다시 만들기"를 누르면 실제 운영 가입코드가 바뀐다. 갤러리의 장면은 서버에 쓰지 않는다',
  path: '/admin/invite-code',
  builder: (_) => Theme(
    data: AppTheme.dark(),
    child: Consumer(
      builder: (context, ref, _) =>
          InviteCodeAdminPage(preset: ref.watch(_preset)),
    ),
  ),
  states: [
    ScreenState('불러오는 중', overrides: _o()),
    ScreenState(
      '불러오기 실패 (다시 시도)',
      overrides: _o(initial: const InviteCodeState(phase: InvitePhase.failed)),
    ),
    ScreenState('가입코드 없음 (만들기)', overrides: _o(initial: _ready(noCode: true))),
    ScreenState('사용 중 (코드가 4글자씩 끊어 보임)', overrides: _o(initial: _ready())),
    ScreenState(
      '꺼져 있어요 (코드는 그대로 보이고 복사할 수 있음)',
      overrides: _o(initial: _ready(active: false)),
    ),
    ScreenState(
      '다시 만들기 확인 시트',
      overrides: _o(
        initial: _ready(),
        preset: const InviteCodePreset(openReissue: true),
      ),
    ),
    ScreenState(
      '다시 만들기 확인 시트: 실패 문구 (시트 안)',
      overrides: _o(
        initial: _ready(),
        preset: const InviteCodePreset(
          openReissue: true,
          sheetError: InviteMessages.createFailed,
        ),
      ),
    ),
    ScreenState(
      '다시 만들기 확인 시트: 만드는 중',
      overrides: _o(
        initial: _ready(),
        remote: FakeInviteCodeRemote(hangWrite: true),
        preset: const InviteCodePreset(openReissue: true),
      ),
    ),
    ScreenState(
      '켜기/끄기 저장 중',
      overrides: _o(
        initial: _ready(
          active: false,
          busy: InviteBusy.toggling,
          pending: true,
        ),
        remote: FakeInviteCodeRemote(hangWrite: true),
      ),
    ),
    ScreenState(
      '발급 직후 (토스트 "새 가입코드를 만들었어요.")',
      overrides: _o(
        initial: _ready(),
        preset: const InviteCodePreset(snack: InviteMessages.created),
      ),
    ),
    ScreenState(
      '오류: 만들지 못함 (화면 안 문구 + 토스트)',
      overrides: _o(
        initial: _ready(
          error: const InviteError(InviteErrorKind.failed, InviteOp.create),
        ),
        preset: const InviteCodePreset(snack: InviteMessages.createFailed),
      ),
    ),
    ScreenState(
      '오류: 상태를 바꾸지 못함 (되돌려짐)',
      overrides: _o(
        initial: _ready(
          error: const InviteError(InviteErrorKind.failed, InviteOp.toggle),
        ),
        preset: const InviteCodePreset(snack: InviteMessages.toggleFailed),
      ),
    ),
    ScreenState(
      '오류: 가입코드를 찾을 수 없음 404',
      overrides: _o(
        initial: _ready(
          error: const InviteError(InviteErrorKind.notFound, InviteOp.toggle),
        ),
        preset: const InviteCodePreset(snack: InviteMessages.notFound),
      ),
    ),
    ScreenState(
      '오류: 저장됐는지 확인하지 못함',
      overrides: _o(
        initial: _ready(
          error: const InviteError(
            InviteErrorKind.unknownOutcome,
            InviteOp.toggle,
          ),
        ),
        preset: const InviteCodePreset(snack: InviteMessages.unknown),
      ),
    ),
  ],
);
