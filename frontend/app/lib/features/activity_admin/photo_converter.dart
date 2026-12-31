import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 사진을 올릴 수 없는 이유
enum PhotoProblem {
  /// 서버가 받지 않는 형식이고 JPG로 바꿀 수도 없다
  unsupported,

  /// 손상됐거나 사진이 아니어서 읽을 수 없다
  unreadable,
}

/// 올릴 준비가 끝난 사진
class PreparedPhotos {
  const PreparedPhotos(List<String> this.paths, {this.converted = const []})
    : problem = null;

  /// 올릴 수 없는 사진이 있다
  const PreparedPhotos.rejected(PhotoProblem this.problem)
    : paths = null,
      converted = const [];

  /// 서버에 보낼 파일. 올릴 수 없는 사진이 하나라도 있으면 null (한 장도 올리지 않는다)
  final List<String>? paths;

  /// 올릴 수 없는 이유 ([paths]가 null일 때만 있다)
  final PhotoProblem? problem;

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
  Future<void> discard() =>
      PreparedPhotos(const [], converted: converted).deleteConverted();
  for (final path in paths) {
    final format = await _formatOf(path);
    if (format == _PhotoFormat.accepted) {
      ready.add(path);
      continue;
    }
    String? jpeg;
    var unreadable = false;
    try {
      jpeg = await _channel.invokeMethod<String>('toJpeg', {
        'path': path,
        'mime': format.mime,
      });
    } on PlatformException catch (e) {
      if (e.code != 'unreadable') {
        await discard();
        rethrow; // 저장 공간이 없는 등 사진 탓이 아니다
      }
      unreadable = true;
    }
    if (jpeg == null) {
      await discard();
      return PreparedPhotos.rejected(
        unreadable || format == _PhotoFormat.unknown
            ? PhotoProblem.unreadable
            : PhotoProblem.unsupported,
      );
    }
    ready.add(jpeg);
    converted.add(jpeg);
  }
  return PreparedPhotos(ready, converted: converted);
}

/// 서버가 사진을 거절한(400 INVALID_FILE) 이유. 서버는 형식이 다른 것과 손상된 것을 같은 코드로 알려서 파일의 첫 바이트로 나눈다:
/// 받지 않는 형식이 들어 있으면 그 탓이고, 모두 받는 형식이거나 사진으로 보이지 않으면 읽을 수 없는 사진이다
Future<PhotoProblem> photoProblemOf(List<String> paths) async {
  try {
    for (final path in paths) {
      final format = await _formatOf(path);
      if (format != _PhotoFormat.accepted && format != _PhotoFormat.unknown) {
        return PhotoProblem.unsupported;
      }
    }
  } on FileSystemException {
    // 파일이 사라졌다: 역시 읽을 수 없는 사진이다
  }
  return PhotoProblem.unreadable;
}

enum _PhotoFormat {
  /// 서버가 받는 형식 (JPG, PNG, GIF, WEBP)
  accepted(null),
  heic('image/heic'),
  avif('image/avif'),
  tiff('image/tiff'),
  bmp('image/bmp'),

  /// 아는 사진 형식이 아니다 (손상됐거나 사진이 아니다)
  unknown(null);

  const _PhotoFormat(this.mime);
  final String? mime;
}

/// 사진의 형식. 서버와 같이 이름이 아니라 파일의 첫 바이트로 본다
Future<_PhotoFormat> _formatOf(String path) async {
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
  if (has(0, const [0xFF, 0xD8, 0xFF]) || // JPG
      has(0, const [0x89, 0x50, 0x4E, 0x47]) || // PNG
      has(0, 'GIF8'.codeUnits) ||
      (has(0, 'RIFF'.codeUnits) && has(8, 'WEBP'.codeUnits))) {
    return _PhotoFormat.accepted;
  }
  if (has(4, 'ftyp'.codeUnits)) {
    return has(8, 'avi'.codeUnits) ? _PhotoFormat.avif : _PhotoFormat.heic;
  }
  if (has(0, const [0x49, 0x49, 0x2A, 0]) ||
      has(0, const [0x4D, 0x4D, 0, 0x2A])) {
    return _PhotoFormat.tiff;
  }
  return has(0, 'BM'.codeUnits) ? _PhotoFormat.bmp : _PhotoFormat.unknown;
}
