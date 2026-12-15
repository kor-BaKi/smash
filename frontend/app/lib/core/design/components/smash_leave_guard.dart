import 'package:flutter/material.dart';

import 'smash_dialog.dart';
import 'smash_snack_bar.dart';

/// 입력 중 보호: 입력이 바뀐 화면(시트)에서 실수로 나가 내용이 사라지지 않도록, 나가기 전에 확인을 받는다.
///
/// - **입력이 처음 상태와 달라졌을 때만**([isDirty]) 막는다. 입력이 없거나 처음으로 되돌렸으면 확인 없이 나간다
///   (한 글자라도 바뀌었으면 막고, 짧은 입력까지 막지 않으려고 이 컴포넌트를 쓸 화면을 고른다)
/// - 막는 길: 상단 뒤로 가기(`maybePop`), 안드로이드 뒤로 가기, **iOS 가장자리 밀기**(입력이 바뀐 동안은 왼쪽 가장자리에서
///   오른쪽으로 밀면 같은 확인이 뜬다. 기본 뒤로 밀기는 막힌 동안 꺼지기 때문이다), 시트의 닫기와 취소 버튼(`maybePop`을 부를 때)
/// - 확인이 뜨기 전에 키보드를 내리고(포커스를 잠시 놓고), "계속 작성하기"를 누르면 포커스를 돌려 키보드가 다시 올라온다
/// - 확인은 [showSmashConfirm]이다: "나가기"(위험 색, 글자로 하는 일이 드러난다)와 "계속 작성하기"(처음 포커스)
/// - [busy](등록 중)에는 나가지 못하고 안내만 보인다
/// - **저장이나 등록에 성공한 뒤에는 확인 없이 나가야 하므로 `Navigator.pop()`으로 닫는다** (`pop`은 이 보호를 거치지 않는다.
///   `maybePop`과 시스템 뒤로 가기만 거친다)
/// - 시트는 아래로 끌기와 바깥 누르기로 닫히지 않게 연다 (`showSmashSheet(enableDrag: false, isDismissible: false)`):
///   끌어서 닫기는 이 보호를 거치지 않기 때문이다
class SmashLeaveGuard extends StatefulWidget {
  const SmashLeaveGuard({
    super.key,
    required this.isDirty,
    required this.child,
    this.changes,
    this.busy = false,
    this.busyMessage = '처리하는 중이에요. 잠시만 기다려 주세요.',
    this.title = '나갈까요?',
    this.message = '작성 중인 내용이 사라져요.',
    this.leaveLabel = '나가기',
    this.stayLabel = '계속 작성하기',
  });

  /// 입력이 처음 상태와 달라졌는가. 그릴 때와 나가려 할 때 부른다
  final bool Function() isDirty;

  /// 입력이 바뀔 때마다 알리는 것 (입력 컨트롤러들). 이 값이 바뀌면 막을지 다시 정한다
  final Listenable? changes;

  /// 등록 중이라 나갈 수 없다
  final bool busy;
  final String busyMessage;

  final String title;
  final String message;
  final String leaveLabel;
  final String stayLabel;
  final Widget child;

  /// iOS 가장자리 밀기를 받는 폭
  static const double edgeWidth = 20;

  @override
  State<SmashLeaveGuard> createState() => _SmashLeaveGuardState();
}

class _SmashLeaveGuardState extends State<SmashLeaveGuard> {
  bool _asking = false;

  /// 가장자리에서 오른쪽으로 민 거리
  double _edgeDx = 0;

  Future<void> _attempt([Object? result]) async {
    if (_asking || !mounted) return;
    if (widget.busy) {
      showSmashSnackBar(context, widget.busyMessage);
      return;
    }
    if (!widget.isDirty()) {
      Navigator.of(context).pop(result);
      return;
    }
    _asking = true;
    // 키보드가 올라와 있으면 내려서 확인창과 겹치지 않게 한다 (계속 작성하면 포커스를 돌려줘서 키보드가 다시 올라온다)
    // (글자를 쓰던 입력창에 포커스가 있었을 때만 돌려준다. 버튼에 포커스가 있었다면 돌려줄 곳이 없다)
    final current = FocusManager.instance.primaryFocus;
    final focus =
        current?.context?.findAncestorWidgetOfExactType<EditableText>() != null
        ? current
        : null;
    current?.unfocus();
    final leave = await showSmashConfirm(
      context: context,
      title: widget.title,
      message: widget.message,
      confirmLabel: widget.leaveLabel,
      cancelLabel: widget.stayLabel,
      destructive: true,
    );
    _asking = false;
    if (!mounted) return;
    if (leave) {
      Navigator.of(context).pop(result);
    } else if (focus != null) {
      // 확인창이 완전히 닫힌 다음 프레임에 포커스를 돌린다 (닫히는 동안에는 이 화면의 포커스 범위가 아직 비활성이다)
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && focus.context != null) focus.requestFocus();
      });
    }
  }

  Widget _guarded(BuildContext context) {
    final dirty = widget.isDirty();
    final blocked = dirty || widget.busy;
    final ios = Theme.of(context).platform == TargetPlatform.iOS;
    final body = PopScope<Object?>(
      canPop: !blocked,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _attempt(result);
      },
      child: widget.child,
    );
    if (!ios) return body;
    // iOS: 막힌 동안은 기본 뒤로 밀기가 꺼지므로, 왼쪽 가장자리에서 오른쪽으로 밀면 같은 확인을 띄운다.
    // 막힘 여부와 상관없이 항상 Stack으로 감싸고 [body]를 첫 자리에 둔다: 입력이 처음 바뀌는 순간(첫 글자)에
    // 감싸는 위젯이 바뀌면 안쪽 입력창이 새로 만들어져 포커스와 키보드를 잃는다. 가장자리 영역만 막힌 동안 붙는다
    return Stack(
      fit: StackFit.passthrough,
      clipBehavior: Clip.none,
      children: [
        body,
        if (blocked)
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: SmashLeaveGuard.edgeWidth,
            child: GestureDetector(
              key: const ValueKey('leave-guard-edge'),
              behavior: HitTestBehavior.translucent,
              onHorizontalDragStart: (_) => _edgeDx = 0,
              onHorizontalDragUpdate: (details) => _edgeDx += details.delta.dx,
              onHorizontalDragEnd: (details) {
                // 충분히 밀었거나(40) 빠르게 튕겼으면 나가려는 것이다
                if (_edgeDx > 40 || (details.primaryVelocity ?? 0) > 300) {
                  _attempt();
                }
                _edgeDx = 0;
              },
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final changes = widget.changes;
    if (changes == null) return _guarded(context);
    return ListenableBuilder(
      listenable: changes,
      builder: (context, _) => _guarded(context),
    );
  }
}
