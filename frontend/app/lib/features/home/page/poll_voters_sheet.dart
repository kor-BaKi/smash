import 'package:flutter/material.dart';

import '../../../core/design/colors.dart';
import '../../../core/design/components/components.dart';
import '../../../core/design/spacing.dart';
import '../../../core/design/typography.dart';
import '../model/poll_model.dart';

/// 내가 투표한 선택지를 보고 있다는 표시
const pollMyOptionLabel = '내가 투표한 선택지';

/// 투표자 시트를 연다 (기명 투표의 "투표자 보기"). 이미 받은 응답의 이름 데이터를 그대로 쓰고 서버를 부르지 않는다.
///
/// - 위에는 선택지 칩이 가로 한 줄로 놓인다 ([SmashChipRow], 칩마다 "선택지 이름 N명")
/// - 처음 선택은 내가 투표한 선택지, 없으면 첫 선택지다 ([initialOptionId]로 정할 수 있다: 갤러리와 테스트용)
/// - 아래는 선택한 선택지의 투표자 이름이 한 줄에 한 명씩 보이는 지연 생성 목록이다 (100명이어도 보이는 줄만 만든다).
///   시트 안에서 스크롤된다. 이름이 길어도 줄바꿈되어 잘리지 않는다
/// - 이름이 같은 부원은 구분 이름이 붙는다 ("김민준 (키 큰)")
/// - 내 줄에는 "나"가 붙는다. 누가 나인지는 서버가 준 값(`isMe`)으로만 안다 (이름이 같은 다른 부원과 헷갈리지 않게).
///   서버가 그 값을 주지 않으면 내가 투표한 선택지의 목록 위에 [pollMyOptionLabel]을 보인다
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

class _PollVotersSheet extends StatefulWidget {
  const _PollVotersSheet({required this.poll, this.initialOptionId});

  final PollInfo poll;
  final int? initialOptionId;

  @override
  State<_PollVotersSheet> createState() => _PollVotersSheetState();
}

class _PollVotersSheetState extends State<_PollVotersSheet> {
  late int _selected = _initialIndex();

  int _initialIndex() {
    final options = widget.poll.options;
    final wanted = widget.initialOptionId ?? widget.poll.myVotedOptionId;
    final index = options.indexWhere((o) => o.id == wanted);
    return index < 0 ? 0 : index;
  }

  @override
  Widget build(BuildContext context) {
    final poll = widget.poll;
    final options = poll.options;
    if (options.isEmpty) return const SizedBox.shrink();
    final option = options[_selected];
    final names = option.voters;
    final myIndex = option.myVoterIndex;
    final mine = option.id == poll.myVotedOptionId && myIndex == null;
    final maxListHeight = (MediaQuery.sizeOf(context).height * 0.4).clamp(
      160.0,
      420.0,
    );
    const rowHeight = 52.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SmashChipRow<int>(
          semanticLabel: '선택지, 하나를 골라 투표한 사람을 볼 수 있어요',
          selected: _selected,
          onChanged: (i) => setState(() => _selected = i),
          options: [
            for (final (i, o) in options.indexed)
              SmashChipOption(
                value: i,
                label: '${o.content} ${o.voters.length}명',
              ),
          ],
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
        if (mine) ...[
          const SizedBox(height: SmashSpacing.xs),
          const Align(
            alignment: AlignmentDirectional.centerStart,
            child: SmashBadge(label: pollMyOptionLabel),
          ),
        ],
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
              separatorBuilder: (_, _) => const Divider(
                height: 1,
                thickness: 0.5,
                color: SmashColors.line,
              ),
              itemBuilder: (context, index) =>
                  _VoterRow(name: names[index], mine: index == myIndex),
            ),
          ),
      ],
    );
  }
}

/// 투표자 한 줄. 이름이 길면 줄바꿈된다. 내 이름에는 "나" 배지가 붙는다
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
