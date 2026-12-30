import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 올릴 준비가 끝난 사진
class PreparedPhotos {
  const PreparedPhotos(this.paths, {this.converted = const []});

  /// 서버에 보낼 파일. 바꿀 수 없는 사진이 하나라도 있으면 null (한 장도 올리지 않는다)
  final List<String>? paths;

  /// JPG로 바꾸면서 새로 만든 파일 (다 올리면 지운다)
  final List<String> converted;

  Future<void> deleteConverted() async {
    for (final path in converted) {
      try {
        await File(path).delete();
      } on FileSystemException {
        // 임시 폴더라서 남아도 시스템이 지운다
      }
    }
  }
}

/// 고른 사진을 서버가 받는 형식으로 맞춘다. 테스트와 갤러리는 이것을 바꿔 끼운다
typedef PhotoPreparer = Future<PreparedPhotos> Function(List<String> paths);

final photoPreparerProvider = Provider<PhotoPreparer>((ref) => preparePhotos);

const _channel = MethodChannel('smash/photo_converter');

/// Android: 서버가 받지 않는 형식(HEIC 등)만 기기의 기능으로 JPG로 바꾼다 (`PhotoConverter.kt`). 받는 형식은 원본 그대로 둔다.
/// iPhone은 사진을 고를 때 시스템이 이미 JPG로 바꿔 주므로 아무것도 하지 않는다
Future<PreparedPhotos> preparePhotos(List<String> paths) async {
  if (defaultTargetPlatform != TargetPlatform.android) {
    return PreparedPhotos(paths);
  }
  final ready = <String>[];
  final converted = <String>[];
  for (final path in paths) {
    if (await _isAccepted(path)) {
      ready.add(path);
      continue;
    }
    String? jpeg;
    try {
      jpeg = await _channel.invokeMethod<String>('toJpeg', {'path': path});
    } on PlatformException {
      jpeg = null;
    }
    if (jpeg == null) {
      await PreparedPhotos(null, converted: converted).deleteConverted();
      return const PreparedPhotos(null);
    }
    ready.add(jpeg);
    converted.add(jpeg);
  }
  return PreparedPhotos(ready, converted: converted);
}

/// 서버가 받는 형식(JPG, PNG, GIF, WEBP)인가. 서버와 같이 이름이 아니라 파일의 첫 바이트로 본다
Future<bool> _isAccepted(String path) async {
  final file = await File(path).open();
  final Uint8List head;
  try {
    head = await file.read(12);
  } finally {
    await file.close();
  }
  bool has(int offset, List<int> bytes) =>
      head.length >= offset + bytes.length &&
      listEquals(head.sublist(offset, offset + bytes.length), bytes);
  return has(0, const [0xFF, 0xD8, 0xFF]) || // JPG
      has(0, const [0x89, 0x50, 0x4E, 0x47]) || // PNG
      has(0, 'GIF8'.codeUnits) ||
      (has(0, 'RIFF'.codeUnits) && has(8, 'WEBP'.codeUnits));
}
