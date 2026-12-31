import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gal/gal.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/api/activity_photo_api.dart';
import '../../core/error/error_messages.dart';
import '../home/model/activity_photo_model.dart';
import 'photo_converter.dart';

/// 사진 고르기 (여러 장). 권한이 없으면 [PlatformException]을 던진다. 테스트와 갤러리는 이것을 바꿔 끼운다
typedef PhotoPicker = Future<List<String>> Function();

Future<List<String>> _pickWithImagePicker() async {
  final picked = await ImagePicker().pickMultiImage(imageQuality: 100);
  return [for (final x in picked) x.path];
}

final photoPickerProvider = Provider<PhotoPicker>(
  (ref) => _pickWithImagePicker,
);

/// 사진 바이트 가져오기 (사진 파일은 임원만 받을 수 있어서 로그인 정보가 붙은 같은 클라이언트로 받는다)
typedef PhotoBytesLoader = Future<Uint8List> Function(String url);

final photoBytesLoaderProvider = Provider<PhotoBytesLoader>(
  (ref) => ActivityPhotoApi.fetchPhotoBytes,
);

/// 사진 바이트를 기기 갤러리에 저장하는 함수. 권한이 없으면 [GalException](accessDenied)을 던진다. 테스트와 갤러리는 이것을 바꿔 끼운다
typedef PhotoSaver = Future<void> Function(Uint8List bytes);

/// 원본 바이트를 그대로 SMASH 앨범에 저장한다 (다시 압축하지 않는다)
Future<void> _saveWithGal(Uint8List bytes) =>
    Gal.putImageBytes(bytes, album: 'SMASH');

final photoSaverProvider = Provider<PhotoSaver>((ref) => _saveWithGal);

enum PhotoSaveResult {
  /// 저장했다
  done,

  /// 사진 접근 권한이 없다 (설정에서 허용해야 한다)
  denied,

  /// 그 밖의 이유로 저장하지 못했다
  failed,
}

/// [saver]로 저장하고 결과를 종류로 나눈다 (예외를 삼키지 않고 권한 거부와 실패를 구분한다)
Future<PhotoSaveResult> savePhotoBytes(
  PhotoSaver saver,
  Uint8List bytes,
) async {
  try {
    await saver(bytes);
    return PhotoSaveResult.done;
  } on GalException catch (e) {
    return e.type == GalExceptionType.accessDenied
        ? PhotoSaveResult.denied
        : PhotoSaveResult.failed;
  } catch (_) {
    return PhotoSaveResult.failed;
  }
}

enum PhotosPhase { loading, ready, failed, gone }

enum UploadResult {
  /// 올렸다
  done,

  /// 서버가 받지 않는 형식인데 JPG로 바꾸지도 못한 사진이 있어서 한 장도 올리지 않았다 (Android)
  unsupported,

  /// 손상돼서 읽을 수 없는 사진이 있어서 한 장도 올리지 않았다
  unreadable,

  /// JPG, PNG, GIF, WEBP가 아닌 파일이 있어서 서버가 모두 거절했다 (400 INVALID_FILE)
  invalidFile,

  /// 파일이 너무 크다 (413)
  tooLarge,

  /// 다른 요청과 겹쳐서 올리지 못했다 (409 CONCURRENT_REQUEST)
  concurrent,

  /// 올리지 못했다. 서버의 사진 목록을 다시 받아 맞췄다
  failed,

  /// 이미 올리는 중이거나 고른 사진이 없어 아무것도 하지 않았다
  ignored,
}

enum DeleteResult {
  /// 지웠다
  done,

  /// 이미 없는 사진이다 (404): 지운 것과 같다
  alreadyGone,

  /// 다른 요청과 겹쳐서 지우지 못했다 (409 CONCURRENT_REQUEST)
  concurrent,

  /// 지우지 못했다. 서버의 사진 목록을 다시 받아 맞췄다
  failed,

  /// 이미 지우는 중이라 아무것도 하지 않았다
  ignored,
}

class ActivityPhotosState {
  const ActivityPhotosState({
    this.phase = PhotosPhase.loading,
    this.photos = const [],
    this.uploading = false,
    this.uploadingCount = 0,
    this.deletingIds = const {},
    this.loadError,
  });

  final PhotosPhase phase;
  final List<ActivityPhotoInfo> photos;
  final bool uploading;

  /// 올리는 중인 사진 수
  final int uploadingCount;
  final Set<int> deletingIds;
  final Object? loadError;

  bool get busy => uploading || deletingIds.isNotEmpty;

  ActivityPhotosState copyWith({
    PhotosPhase? phase,
    List<ActivityPhotoInfo>? photos,
    bool? uploading,
    int? uploadingCount,
    Set<int>? deletingIds,
    Object? loadError,
    bool clearLoadError = false,
  }) {
    return ActivityPhotosState(
      phase: phase ?? this.phase,
      photos: photos ?? this.photos,
      uploading: uploading ?? this.uploading,
      uploadingCount: uploadingCount ?? this.uploadingCount,
      deletingIds: deletingIds ?? this.deletingIds,
      loadError: clearLoadError ? null : (loadError ?? this.loadError),
    );
  }
}

int? _statusOf(Object e) => e is DioException ? e.response?.statusCode : null;

/// 활동 사진 (임원 전용 기록). 서버 호출은 [ActivityPhotoApi]와 같다:
/// 목록 `GET /admin/activities/{id}/photos`, 올리기 `POST` (여러 장을 한 요청으로), 지우기 `DELETE /admin/activities/photos/{id}`.
/// 올리기와 지우기가 실패하면 서버의 사진 목록을 다시 받아 화면이 서버와 어긋나지 않게 한다
class ActivityPhotosNotifier extends StateNotifier<ActivityPhotosState> {
  ActivityPhotosNotifier(this.activityId, {this.prepare = preparePhotos})
    : super(const ActivityPhotosState());

  final int activityId;
  final PhotoPreparer prepare;
  int _seq = 0;

  Future<void> load({bool silent = false}) async {
    final seq = ++_seq;
    if (!silent && state.photos.isEmpty) {
      state = state.copyWith(phase: PhotosPhase.loading, clearLoadError: true);
    }
    try {
      final data = await ActivityPhotoApi.getPhotos(activityId);
      if (seq != _seq) return;
      state = state.copyWith(
        phase: PhotosPhase.ready,
        photos: [
          for (final e in data)
            ActivityPhotoInfo.fromJson(e as Map<String, dynamic>),
        ],
        clearLoadError: true,
      );
    } catch (e) {
      if (seq != _seq) return;
      if (_statusOf(e) == 404) {
        state = state.copyWith(phase: PhotosPhase.gone, loadError: e);
      } else if (!(silent && state.phase == PhotosPhase.ready)) {
        state = state.copyWith(phase: PhotosPhase.failed, loadError: e);
      }
    }
  }

  /// 고른 사진을 한 요청으로 올린다 (서버는 저장 전에 모든 파일을 검사한다)
  Future<UploadResult> upload(List<String> paths) async {
    if (paths.isEmpty || state.uploading) return UploadResult.ignored;
    state = state.copyWith(uploading: true, uploadingCount: paths.length);
    PreparedPhotos? prepared;
    try {
      prepared = await prepare(paths);
      final ready = prepared.paths;
      if (ready == null) {
        state = state.copyWith(uploading: false, uploadingCount: 0);
        return prepared.problem == PhotoProblem.unreadable
            ? UploadResult.unreadable
            : UploadResult.unsupported;
      }
      final data = await ActivityPhotoApi.uploadPhotos(activityId, ready);
      state = state.copyWith(
        uploading: false,
        uploadingCount: 0,
        phase: PhotosPhase.ready,
        photos: [
          for (final e in data)
            ActivityPhotoInfo.fromJson(e as Map<String, dynamic>),
        ],
      );
      return UploadResult.done;
    } catch (e) {
      state = state.copyWith(uploading: false, uploadingCount: 0);
      final status = _statusOf(e);
      final code = ErrorMessages.codeOf(e);
      await load(silent: true); // 일부만 저장됐을 수 있어서 서버 목록으로 맞춘다
      if (ErrorMessages.isConcurrent(e)) return UploadResult.concurrent;
      if (status == 413) return UploadResult.tooLarge;
      if (status == 400 && code == 'INVALID_FILE') {
        return await photoProblemOf(prepared?.paths ?? paths) ==
                PhotoProblem.unreadable
            ? UploadResult.unreadable
            : UploadResult.invalidFile;
      }
      return UploadResult.failed;
    } finally {
      await prepared?.deleteConverted();
    }
  }

  /// 사진 한 장을 지운다 (확인은 부르는 쪽이 먼저 받는다)
  Future<DeleteResult> delete(int photoId) async {
    if (state.deletingIds.contains(photoId)) return DeleteResult.ignored;
    state = state.copyWith(deletingIds: {...state.deletingIds, photoId});
    try {
      await ActivityPhotoApi.deletePhoto(photoId);
      state = state.copyWith(
        deletingIds: {...state.deletingIds}..remove(photoId),
        photos: [
          for (final p in state.photos)
            if (p.id != photoId) p,
        ],
      );
      return DeleteResult.done;
    } catch (e) {
      state = state.copyWith(
        deletingIds: {...state.deletingIds}..remove(photoId),
      );
      if (_statusOf(e) == 404) {
        state = state.copyWith(
          photos: [
            for (final p in state.photos)
              if (p.id != photoId) p,
          ],
        );
        return DeleteResult.alreadyGone;
      }
      await load(silent: true);
      return ErrorMessages.isConcurrent(e)
          ? DeleteResult.concurrent
          : DeleteResult.failed;
    }
  }
}

final activityPhotosProvider = StateNotifierProvider.autoDispose
    .family<ActivityPhotosNotifier, ActivityPhotosState, int>(
      (ref, activityId) => ActivityPhotosNotifier(
        activityId,
        prepare: ref.watch(photoPreparerProvider),
      ),
    );
