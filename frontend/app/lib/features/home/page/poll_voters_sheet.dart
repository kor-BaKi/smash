import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/colors.dart';
import '../../../core/design/components/components.dart';
import '../../../core/design/spacing.dart';
import '../../../core/design/typography.dart';
import '../model/poll_model.dart';
import '../provider/auth_provider.dart';

/// 투표자 시트를 연다 (기명 투표의 "투표자 보기"). 이미 받은 응답의 이름 데이터를 그대로 쓰고 서버를 부르지 않는다.
///
/// - 위에는 선택지 칩이 가로로 놓인다 (칩마다 "선택지 이름 N명"). 칩이 많으면 가로로 스크롤되고 선택된 칩이 보이는 자리로 맞춰진다
/// - 처음 선택은 내가 투표한 선택지, 없으면 첫 선택지다 ([initialOptionId]로 정할 수 있다: 갤러리와 테스트용)
/// - 아래는 선택한 선택지의 투표자 이름이 한 줄에 한 명씩 보이는 지연 생성 목록이다 (100명이어도 보이는 줄만 만든다).
///   시트 안에서 스크롤된다. 이름이 길어도 줄바꿈되어 잘리지 않는다
/// - 내 이름은 "나" 배지가 붙는다 (색뿐 아니라 글자로도 구분한다)
/// - 투표자가 없는 선택지는 "아직 투표한 사람이 없어요"를 보인다
/// - 투표 상세와 결과 시트가 공개하는 범위와 같다 (기명이면 투표 전에도 보인다). 익명 투표에는 열지 않는다
Future<void> showPollVotersSheet(
  BuildContext context, {
  required PollInfo poll,
  int? initialOptionId,
}) {
  return showSmashSheet<void>(
    context: context,
    title: '투표자 보기',
    builder: (_) =>
        _PollVotersSheet(poll: poll, initialOptionId: initialOptionId),
  );
}

class _PollVotersSheet extends ConsumerStatefulWidget {
  const _PollVotersSheet({required this.poll, this.initialOptionId});

  final PollInfo poll;
  final int? initialOptionId;

  @override
  ConsumerState<_PollVotersSheet> createState() => _PollVotersSheetState();
}

class _PollVotersSheetState extends ConsumerState<_PollVotersSheet> {
  late int _selected = _initialIndex();
  late final List<GlobalKey> _chipKeys = [
    for (final _ in widget.poll.options) GlobalKey(),
  ];

  int _initialIndex() {
    final options = widget.poll.options;
    final wanted = widget.initialOptionId ?? widget.poll.myVotedOptionId;
    final index = options.indexWhere((o) => o.id == wanted);
    return index < 0 ? 0 : index;
  }

  @override
  void initState() {
    super.initState();
    _scrollToSelected(animate: false);
  }

  /// 선택된 칩이 보이는 위치로 가로 스크롤을 맞춘다
  void _scrollToSelected({bool animate = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = _chipKeys[_selected].currentContext;
      if (context == null || !context.mounted) return;
      Scrollable.ensureVisible(
        context,
        alignment: 0.5,
        duration: animate ? const Duration(milliseconds: 200) : Duration.zero,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final poll = widget.poll;
    final options = poll.options;
    if (options.isEmpty) return const SizedBox.shrink();
    final option = options[_selected];
    final names = option.voters;
    final myName = ref.watch(authProvider.select((s) => s.user?.name));
    // 내 이름은 내가 투표한 선택지에서만, 같은 이름이 여럿이어도 한 줄에만 "나"를 붙인다
    final myIndex = option.id == poll.myVotedOptionId && myName != null
        ? names.indexOf(myName)
        : -1;
    final maxListHeight = (MediaQuery.sizeOf(context).height * 0.4).clamp(
      160.0,
      420.0,
    );
    const rowHeight = 52.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          container: true,
          label: '선택지, 하나를 골라 투표한 사람을 볼 수 있어요',
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (var i = 0; i < options.length; i++)
                  Padding(
                    key: _chipKeys[i],
                    padding: EdgeInsets.only(
                      right: i == options.length - 1 ? 0 : SmashSpacing.sm,
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 260),
                      child: SmashChip(
                        label:
                            '${options[i].content} ${options[i].voters.length}명',
                        selected: i == _selected,
                        onPressed: () {
                          setState(() => _selected = i);
                          _scrollToSelected();
                        },
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: SmashSpacing.md),
        Semantics(
          header: true,
          child: SmashLabel(
            '${option.content}에 투표한 사람 ${names.length}명',
            style: SmashText.caption.copyWith(
              fontWeight: FontWeight.w600,
              color: SmashColors.textSecondary,
            ),
          ),
        ),
        const SizedBox(height: SmashSpacing.xs),
        if (names.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: SmashSpacing.xl),
            child: Center(
              child: SmashLabel(
                '아직 투표한 사람이 없어요',
                style: SmashText.body,
                textAlign: TextAlign.center,
              ),
            ),
          )
        else
          SizedBox(
            height: (names.length * rowHeight).clamp(rowHeight, maxListHeight),
            child: ListView.separated(
              key: ValueKey('voters-${option.id}'),
              itemCount: names.length,
              separatorBuilder: (_, _) =>
                  const Divider(height: 1, color: SmashColors.line),
              itemBuilder: (context, index) =>
                  _VoterRow(name: names[index], mine: index == myIndex),
            ),
          ),
      ],
    );
  }
}

/// 투표자 한 줄. 이름이 길면 줄바꿈된다. 내 이름은 "나" 배지가 붙는다
class _VoterRow extends StatelessWidget {
  const _VoterRow({required this.name, required this.mine});

  final String name;
  final bool mine;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: mine ? '$name, 나' : name,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: SmashSpacing.sm + 2),
        child: Row(
          children: [
            Expanded(child: SmashLabel(name, style: SmashText.body)),
            if (mine) ...[
              const SizedBox(width: SmashSpacing.sm),
              const SmashBadge(
                label: '나',
                tone: SmashBadgeTone.info,
                showIcon: false,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
