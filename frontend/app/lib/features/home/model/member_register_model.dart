import '../../../core/format/person_name.dart';

class RegisteredMember {
  final int id;
  final String name;

  /// 이름이 같은 부원이 있을 때의 구분 이름 (없으면 null)
  final String? distinctName;

  String get shownName => personName(name, distinctName);
  final String studentNo;
  final String status;
  final String? role;
  final int? groupId;

  RegisteredMember({
    required this.id,
    required this.name,
    this.distinctName,
    required this.studentNo,
    required this.status,
    this.role,
    this.groupId,
  });

  factory RegisteredMember.fromJson(Map<String, dynamic> json) {
    return RegisteredMember(
      id: json['id'],
      name: json['name'],
      distinctName: json['distinctName'] as String?,
      studentNo: json['studentNo'],
      status: json['status'],
      role: json['role'],
      groupId: json['groupId'],
    );
  }
}

class FailedMember {
  final String studentNo;
  final String reason;

  FailedMember({required this.studentNo, required this.reason});

  factory FailedMember.fromJson(Map<String, dynamic> json) {
    return FailedMember(studentNo: json['studentNo'], reason: json['reason']);
  }
}

class BulkRegisterResult {
  final List<RegisteredMember> succeeded;
  final List<FailedMember> failed;
  final int totalRequested;
  final int successCount;

  BulkRegisterResult({
    required this.succeeded,
    required this.failed,
    required this.totalRequested,
    required this.successCount,
  });

  factory BulkRegisterResult.fromJson(Map<String, dynamic> json) {
    return BulkRegisterResult(
      succeeded: (json['succeeded'] as List)
          .map((e) => RegisteredMember.fromJson(e))
          .toList(),
      failed: (json['failed'] as List)
          .map((e) => FailedMember.fromJson(e))
          .toList(),
      totalRequested: json['totalRequested'],
      successCount: json['successCount'],
    );
  }
}
