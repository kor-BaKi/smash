import '../../../core/format/person_name.dart';

class PollOptionResult {
  final int id;
  final String content;
  final int orderIndex;
  final int voteCount;

  /// 투표한 사람들의 화면 이름 (구분 이름이 붙어 있다). 익명 투표이면 비어 있다
  final List<String> voters;

  /// [voters] 중 몇 번째가 나인가. 서버가 알려 주지 않았거나 내가 없으면 null (이름으로 찾지 않는다)
  final int? myVoterIndex;

  PollOptionResult({
    required this.id,
    required this.content,
    required this.orderIndex,
    required this.voteCount,
    required this.voters,
    this.myVoterIndex,
  });

  factory PollOptionResult.fromJson(Map<String, dynamic> json) {
    return PollOptionResult(
      id: json['id'],
      content: json['content'],
      orderIndex: json['orderIndex'],
      voteCount: json['voteCount'],
      voters: _voters(json),
      myVoterIndex: _myIndex(json),
    );
  }

  static int? _myIndex(Map<String, dynamic> json) {
    final details = json['voterDetails'];
    if (details is! List) return null;
    final index = details.indexWhere((v) => (v as Map)['isMe'] == true);
    return index < 0 ? null : index;
  }

  /// `voterDetails`(이름과 구분 이름)를 쓰고, 그것을 주지 않는 서버이면 `voters`(이름만)를 쓴다
  static List<String> _voters(Map<String, dynamic> json) {
    final details = json['voterDetails'];
    if (details is List) {
      return [
        for (final v in details)
          personName(
            ((v as Map)['name'] ?? '') as String,
            v['distinctName'] as String?,
          ),
      ];
    }
    return List<String>.from(json['voters'] ?? []);
  }
}

class PollInfo {
  final int id;
  final String title;
  final String? description;
  final bool isAnonymous;
  final bool isClosed;
  final bool isExpired;
  final String? closedAt;
  final String createdAt;
  final List<PollOptionResult> options;
  final int? myVotedOptionId;

  PollInfo({
    required this.id,
    required this.title,
    this.description,
    required this.isAnonymous,
    required this.isClosed,
    required this.isExpired,
    this.closedAt,
    required this.createdAt,
    required this.options,
    this.myVotedOptionId,
  });

  factory PollInfo.fromJson(Map<String, dynamic> json) {
    return PollInfo(
      id: json['id'],
      title: json['title'],
      description: json['description'],
      isAnonymous: json['isAnonymous'],
      isClosed: json['isClosed'],
      isExpired: json['isExpired'],
      closedAt: json['closedAt'],
      createdAt: json['createdAt'],
      options: (json['options'] as List)
          .map((e) => PollOptionResult.fromJson(e))
          .toList(),
      myVotedOptionId: json['myVotedOptionId'],
    );
  }

  int get totalVotes => options.fold(0, (sum, o) => sum + o.voteCount);
}
