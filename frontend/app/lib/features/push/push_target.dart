/// 푸시 알림이 담아 보내는 이동 정보 (서버 `PushData`와 같은 키와 값).
///
/// 서버가 보내는 알림은 다섯 종류다. 값은 모두 문자열로 오고, 모르는 종류나 잘못된 값이면 [fromData]가 null을 돌려준다
/// (그 알림은 앱만 열고 어디로도 보내지 않는다).
///
/// | type | 담긴 값 | 알림 |
/// |---|---|---|
/// | `POLL` | `pollId` | 새 투표 등록 |
/// | `ACTIVITY` | `activityId` | 오늘 활동 마감 임박 (응답하지 않은 부원), 오늘 활동의 호차가 정해지거나 바뀜 (호차가 바뀐 부원) |
/// | `SETTLEMENT` | `activityId`, `transportGroupId` | 택시비 정산 요청 |
/// | `DUES` | (`roundId`) | 회비 안내와 독촉: 홈으로 간다 (내 회비 화면은 아직 없다) |
/// | `SEMESTER` | | 개강 전 조 미배정 안내(임원): 홈으로 간다 |
sealed class PushTarget {
  const PushTarget();

  static const keyType = 'type';
  static const keyPollId = 'pollId';
  static const keyActivityId = 'activityId';
  static const keyTransportGroupId = 'transportGroupId';

  /// 알림의 data에서 이동 정보를 읽는다. 알 수 없으면 null
  static PushTarget? fromData(Map<String, Object?>? data) {
    if (data == null) return null;
    int? id(String key) {
      final value = data[key];
      final parsed = value is int ? value : int.tryParse('${value ?? ''}');
      return parsed != null && parsed > 0 ? parsed : null;
    }

    switch (data[keyType]) {
      case 'POLL':
        final pollId = id(keyPollId);
        return pollId == null ? null : PollPushTarget(pollId);
      case 'ACTIVITY':
        final activityId = id(keyActivityId);
        return activityId == null ? null : ActivityPushTarget(activityId);
      case 'SETTLEMENT':
        final activityId = id(keyActivityId);
        final groupId = id(keyTransportGroupId);
        return activityId == null || groupId == null
            ? null
            : SettlementPushTarget(activityId, groupId);
      case 'DUES':
      case 'SEMESTER':
        // 이 알림이 갈 화면이 아직 없어서 값은 읽지 않고 홈으로 보낸다
        return const HomePushTarget();
      default:
        return null;
    }
  }
}

/// 회비 안내와 개강 알림: 홈 탭으로 간다 (그 화면들이 생기면 여기서 나눈다)
class HomePushTarget extends PushTarget {
  const HomePushTarget();

  @override
  bool operator ==(Object other) => other is HomePushTarget;

  @override
  int get hashCode => 'home'.hashCode;
}

/// 새 투표 알림: 투표 상세로 간다
class PollPushTarget extends PushTarget {
  const PollPushTarget(this.pollId);

  final int pollId;

  @override
  bool operator ==(Object other) =>
      other is PollPushTarget && other.pollId == pollId;

  @override
  int get hashCode => Object.hash('poll', pollId);
}

/// 활동 마감 임박과 호차 배정 알림: 홈 탭의 오늘 활동(응답 단추와 내 호차가 있는 카드)으로 간다
class ActivityPushTarget extends PushTarget {
  const ActivityPushTarget(this.activityId);

  final int activityId;

  @override
  bool operator ==(Object other) =>
      other is ActivityPushTarget && other.activityId == activityId;

  @override
  int get hashCode => Object.hash('activity', activityId);
}

/// 택시비 정산 요청 알림: 그 활동의 그 호차의 정산 화면으로 간다
class SettlementPushTarget extends PushTarget {
  const SettlementPushTarget(this.activityId, this.transportGroupId);

  final int activityId;
  final int transportGroupId;

  @override
  bool operator ==(Object other) =>
      other is SettlementPushTarget &&
      other.activityId == activityId &&
      other.transportGroupId == transportGroupId;

  @override
  int get hashCode => Object.hash('settlement', activityId, transportGroupId);
}
