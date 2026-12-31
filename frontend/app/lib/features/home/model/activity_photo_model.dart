import '../../../core/format/person_name.dart';

class ActivityPhotoInfo {
  final int id;
  final String url;
  final String uploadedBy;

  /// 올린 사람의 구분 이름 (없으면 null)
  final String? uploadedByDistinctName;

  String get uploaderName => personName(uploadedBy, uploadedByDistinctName);
  final String createdAt;

  ActivityPhotoInfo({
    required this.id,
    required this.url,
    required this.uploadedBy,
    this.uploadedByDistinctName,
    required this.createdAt,
  });

  factory ActivityPhotoInfo.fromJson(Map<String, dynamic> json) {
    return ActivityPhotoInfo(
      id: json['id'],
      url: json['url'],
      uploadedBy: json['uploadedBy'],
      uploadedByDistinctName: json['uploadedByDistinctName'] as String?,
      createdAt: json['createdAt'],
    );
  }
}
