import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/components/components.dart';
import '../../core/design/tokens.dart';
import '../../core/error/error_messages.dart';
import '../home/model/activity_photo_model.dart';
import 'activity_confirm_sheet.dart';
import 'activity_photos_provider.dart';

/// 갤러리에서 한 장면을 바로 보이려는 값 (앱에서는 쓰지 않는다)
class ActivityPhotosPreset {
  const ActivityPhotosPreset({
    this.snack,
    this.openDeleteConfirm = false,
    this.autoSave = false,
  });

  /// 사진을 받으면 저장을 한 번 자동으로 누른다 (저장 중, 성공, 권한 거부, 실패 장면을 바로 보이려는 것)
  final bool autoSave;

  final String? snack;

  /// 열자마자 첫 사진의 크게 보기에서 삭제 확인 시트를 연다
  final bool openDeleteConfirm;
}

/// 활동 사진: 격자로 훑고, 사진을 누르면 크게 보고 지울 수 있고, 아래에서 사진을 올린다 (여러 장).
///
/// - 사진은 **임원만** 볼 수 있는 기록이다 (서버가 사진 파일을 임원에게만 준다). 부원 화면에는 보이지 않는다
/// - 올리기: 한 번에 여러 장을 한 요청으로 보낸다. 올리는 중에는 단추가 잠기고 "N장을 올리는 중이에요"를 알린다
///   (JPG, PNG, GIF, WEBP만 되고, 한 장은 20MB, 한 번에 100MB까지)
/// - 지우기는 되돌릴 수 없어서 확인 시트를 거친다
/// - 입력창이 없어서 나가기 보호는 쓰지 않는다
class ActivityPhotosPage extends ConsumerStatefulWidget {
  const ActivityPhotosPage({
    super.key,
    required this.activityId,
    required this.activityTitle,
    this.preset,
  });

  final int activityId;

  /// "12월 10일 목 1-3시"
  final String activityTitle;
  final ActivityPhotosPreset? preset;

  @override
  ConsumerState<ActivityPhotosPage> createState() => _ActivityPhotosPageState();
}

class _ActivityPhotosPageState extends ConsumerState<ActivityPhotosPage>
    with WidgetsBindingObserver {
  ActivityPhotosNotifier get _notifier =>
      ref.read(activityPhotosProvider(widget.activityId).notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _notifier.load();
      final snack = widget.preset?.snack;
      if (snack != null) showSmashSnackBar(context, snack);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        !ref.read(activityPhotosProvider(widget.activityId)).busy) {
      _notifier.load(silent: true);
    }
  }

  /// 손상된 사진. iPhone은 고르는 중에 `invalid_image`로 알리기도 한다
  static const _unreadable = '사진을 읽을 수 없어요. 다른 사진을 골라 주세요.';

  void _toast(String message, {SmashSnackTone tone = SmashSnackTone.info}) {
    if (mounted) showSmashSnackBar(context, message, tone: tone);
  }

  Future<void> _upload() async {
    final state = ref.read(activityPhotosProvider(widget.activityId));
    if (state.busy) return;
    List<String> paths;
    try {
      paths = await ref.read(photoPickerProvider)();
    } on PlatformException catch (e) {
      // 사진 접근 권한이 없을 때 (iOS "photo_access_denied", Android "photo_access_denied" 등)
      final denied = e.code.contains('denied') || e.code.contains('permission');
      _toast(
        denied
            ? '사진 접근 권한이 없어요. 설정에서 사진 접근을 허용해 주세요.'
            : e.code == 'invalid_image'
            ? _unreadable
            : '사진을 고르지 못했어요. 잠시 후 다시 시도해 주세요.',
        tone: SmashSnackTone.error,
      );
      return;
    } catch (_) {
      _toast('사진을 고르지 못했어요. 잠시 후 다시 시도해 주세요.', tone: SmashSnackTone.error);
      return;
    }
    if (paths.isEmpty || !mounted) return;
    final result = await _notifier.upload(paths);
    if (!mounted) return;
    switch (result) {
      case UploadResult.done:
        _toast('사진 ${paths.length}장을 올렸어요.');
      case UploadResult.unsupported:
        _toast(
          '이 형식의 사진은 올릴 수 없어요. JPG로 바꾸거나 그 사진을 빼고 다시 골라 주세요. 한 장도 올리지 않았어요.',
          tone: SmashSnackTone.error,
        );
      case UploadResult.unreadable:
        _toast(_unreadable, tone: SmashSnackTone.error);
      case UploadResult.invalidFile:
        _toast(
          'JPG, PNG, GIF, WEBP 이미지만 올릴 수 있어요. 다른 형식은 빼고 다시 골라 주세요.',
          tone: SmashSnackTone.error,
        );
      case UploadResult.tooLarge:
        _toast(
          '사진이 너무 커요. 한 장은 20MB, 한 번에 올리는 전체는 100MB 이하여야 해요.',
          tone: SmashSnackTone.error,
        );
      case UploadResult.concurrent:
        _toast(ErrorMessages.concurrent, tone: SmashSnackTone.error);
      case UploadResult.failed:
        _toast(
          '사진을 올리지 못했어요. 서버의 사진 목록을 다시 확인했어요. 잠시 후 다시 올려 주세요.',
          tone: SmashSnackTone.error,
        );
      case UploadResult.ignored:
        break;
    }
  }

  void _open(List<ActivityPhotoInfo> photos, int index) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ActivityPhotoViewerPage(
          activityId: widget.activityId,
          initialPhotoId: photos[index].id,
          preset: widget.preset,
        ),
      ),
    );
  }

  Widget _tile(ActivityPhotosState state, int index) {
    final photo = state.photos[index];
    final loader = ref.read(photoBytesLoaderProvider);
    return SmashPhotoTile(
      photoKey: photo.id,
      loader: (cancel) => loader(photo.url),
      semanticLabel: '활동 사진 ${state.photos.length}장 중 ${index + 1}번째',
      caption: photo.createdAt.length >= 10
          ? photo.createdAt.substring(5, 10).replaceAll('-', '/')
          : null,
      onTap: () => _open(state.photos, index),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(activityPhotosProvider(widget.activityId));
    final large = MediaQuery.textScalerOf(context).scale(16) / 16 >= 1.3;

    final Widget content;
    switch (state.phase) {
      case PhotosPhase.loading:
        content = Semantics(
          container: true,
          label: '사진을 불러오고 있어요',
          child: const ExcludeSemantics(
            child: SmashSkeletonPulse(child: SmashSkeleton(height: 200)),
          ),
        );
      case PhotosPhase.failed:
        content = SmashPanel(
          child: SmashStateMessage(
            icon: Icons.error_outline,
            title: '사진을 불러오지 못했어요',
            message: ErrorMessages.of(state.loadError),
            actionLabel: '다시 시도',
            onAction: _notifier.load,
            liveRegion: true,
          ),
        );
      case PhotosPhase.gone:
        content = SmashPanel(
          child: SmashStateMessage(
            icon: Icons.event_busy_outlined,
            title: '활동을 찾을 수 없어요',
            message: '활동이 바뀌었거나 없어졌을 수 있어요. 날짜별 활동 관리에서 다시 열어 주세요.',
            liveRegion: true,
          ),
        );
      case PhotosPhase.ready:
        content = state.photos.isEmpty
            ? SmashPanel(
                child: SmashStateMessage(
                  icon: Icons.photo_library_outlined,
                  title: '아직 사진이 없어요',
                  message: '아래 "사진 올리기"로 이 활동의 사진을 올려요.',
                  liveRegion: true,
                ),
              )
            : LayoutBuilder(
                builder: (context, c) {
                  final columns = large || c.maxWidth < 300 ? 2 : 3;
                  final gap = SmashSpacing.sm;
                  final size = (c.maxWidth - gap * (columns - 1)) / columns;
                  return Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: [
                      for (var i = 0; i < state.photos.length; i++)
                        SizedBox(
                          width: size,
                          height: size,
                          child: _tile(state, i),
                        ),
                    ],
                  );
                },
              );
    }

    final ready = state.phase == PhotosPhase.ready;
    return SmashScaffold(
      appBar: SmashAppBar(
        title: '활동 사진',
        onBack: () => Navigator.of(context).maybePop(),
      ),
      bottom: ready
          ? SmashBottomBar(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (state.uploading)
                    Padding(
                      padding: const EdgeInsets.only(bottom: SmashSpacing.sm),
                      child: Semantics(
                        liveRegion: true,
                        child: SmashLabel(
                          '사진 ${state.uploadingCount}장을 올리는 중이에요. 잠시만 기다려 주세요.',
                          style: SmashText.caption.copyWith(
                            color: SmashColors.brandDeep,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  SmashButton(
                    label: '사진 올리기',
                    icon: Icons.add_photo_alternate_outlined,
                    isLoading: state.uploading,
                    onPressed: state.busy ? null : _upload,
                  ),
                ],
              ),
            )
          : null,
      body: RefreshIndicator(
        onRefresh: () => _notifier.load(silent: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(SmashSpacing.md),
          children: [
            SmashLabel(widget.activityTitle, style: SmashText.heading),
            const SizedBox(height: SmashSpacing.xs),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 2),
                  child: Icon(
                    Icons.lock_outline,
                    size: 16,
                    color: SmashColors.textSecondary,
                  ),
                ),
                const SizedBox(width: SmashSpacing.xs),
                Expanded(
                  child: SmashLabel(
                    '사진은 임원만 볼 수 있어요. 부원에게는 보이지 않아요.',
                    style: SmashText.caption.copyWith(
                      color: SmashColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: SmashSpacing.md),
            if (ready && state.photos.isNotEmpty)
              SmashSectionHeader(title: '사진 ${state.photos.length}장'),
            content,
          ],
        ),
      ),
    );
  }
}

/// 사진 크게 보기: 확대할 수 있고 옆으로 넘기고 지울 수 있다. 지우기는 확인 시트를 거친다 (되돌릴 수 없다)
class ActivityPhotoViewerPage extends ConsumerStatefulWidget {
  const ActivityPhotoViewerPage({
    super.key,
    required this.activityId,
    required this.initialPhotoId,
    this.preset,
  });

  final int activityId;
  final int initialPhotoId;
  final ActivityPhotosPreset? preset;

  @override
  ConsumerState<ActivityPhotoViewerPage> createState() =>
      _ActivityPhotoViewerPageState();
}

class _ActivityPhotoViewerPageState
    extends ConsumerState<ActivityPhotoViewerPage> {
  late int _currentId = widget.initialPhotoId;
  bool _presetShown = false;
  bool _autoSaved = false;
  bool _saving = false;

  /// 사진마다 한 번만 받고(다시 그려도 다시 받지 않는다), 받은 원본 바이트를 저장 단추가 쓴다
  final Map<int, Future<Uint8List>> _futures = {};
  final Map<int, Uint8List> _bytes = {};
  final Set<int> _failed = {};

  Future<Uint8List> _futureFor(ActivityPhotoInfo photo) {
    return _futures.putIfAbsent(photo.id, () {
      final f = ref.read(photoBytesLoaderProvider)(photo.url);
      f.then(
        (b) {
          if (mounted) setState(() => _bytes[photo.id] = b);
        },
        onError: (Object _) {
          if (mounted) setState(() => _failed.add(photo.id));
        },
      );
      return f;
    });
  }

  /// 지금 보고 있는 사진의 원본 바이트를 갤러리에 저장한다. 저장 중에는 다시 눌러도 무시한다
  Future<void> _save(ActivityPhotoInfo photo) async {
    final bytes = _bytes[photo.id];
    if (bytes == null || _saving) return;
    setState(() => _saving = true);
    final result = await savePhotoBytes(ref.read(photoSaverProvider), bytes);
    if (!mounted) return;
    setState(() => _saving = false);
    switch (result) {
      case PhotoSaveResult.done:
        showSmashSnackBar(context, '사진을 저장했어요.');
      case PhotoSaveResult.denied:
        showSmashSnackBar(
          context,
          '사진 저장 권한이 필요해요. 설정에서 허용해 주세요.',
          tone: SmashSnackTone.error,
        );
      case PhotoSaveResult.failed:
        showSmashSnackBar(
          context,
          '저장하지 못했어요. 다시 시도해 주세요.',
          tone: SmashSnackTone.error,
        );
    }
  }

  int _indexOf(List<ActivityPhotoInfo> photos) {
    final i = photos.indexWhere((p) => p.id == _currentId);
    return i < 0 ? 0 : i;
  }

  Future<void> _delete(ActivityPhotoInfo photo) async {
    final ok = await showActivityConfirmSheet(context, deletePhotoConfirm());
    if (!ok || !mounted) return;
    final notifier = ref.read(
      activityPhotosProvider(widget.activityId).notifier,
    );
    final result = await notifier.delete(photo.id);
    if (!mounted) return;
    switch (result) {
      case DeleteResult.done:
      case DeleteResult.alreadyGone:
        showSmashSnackBar(
          context,
          result == DeleteResult.done ? '사진을 지웠어요.' : '이미 지워진 사진이에요.',
        );
        final left = ref.read(activityPhotosProvider(widget.activityId)).photos;
        if (left.isEmpty) {
          Navigator.of(context).maybePop();
        } else {
          setState(() => _currentId = left.first.id);
        }
      case DeleteResult.concurrent:
        showSmashSnackBar(
          context,
          ErrorMessages.concurrent,
          tone: SmashSnackTone.error,
        );
      case DeleteResult.failed:
        showSmashSnackBar(
          context,
          '사진을 지우지 못했어요. 서버의 사진 목록을 다시 확인했어요.',
          tone: SmashSnackTone.error,
        );
      case DeleteResult.ignored:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(activityPhotosProvider(widget.activityId));
    final photos = state.photos;
    if (photos.isEmpty) {
      return SmashScaffold(
        appBar: SmashAppBar(
          title: '사진',
          onBack: () => Navigator.of(context).maybePop(),
        ),
        body: const SizedBox.shrink(),
      );
    }
    final index = _indexOf(photos);
    final photo = photos[index];
    final deleting = state.deletingIds.contains(photo.id);
    final future = _futureFor(photo);
    final ready = _bytes.containsKey(photo.id);
    final loadFailed = _failed.contains(photo.id);
    if (ready && !_autoSaved && (widget.preset?.autoSave ?? false)) {
      _autoSaved = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _save(photo);
      });
    }
    if (!_presetShown && (widget.preset?.openDeleteConfirm ?? false)) {
      _presetShown = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) showActivityConfirmSheet(context, deletePhotoConfirm());
      });
    }
    return SmashScaffold(
      appBar: SmashAppBar(
        title: '사진 ${index + 1} / ${photos.length}',
        onBack: () => Navigator.of(context).maybePop(),
      ),
      // 글자가 크면 단추가 많아 화면을 다 덮으므로 높이를 줄이고 넘치면 안에서 스크롤한다 (안내 막대가 보일 자리를 남긴다)
      bottom: SmashBottomBar(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.4,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SmashLabel(
                  '${photo.uploaderName}님이 ${photo.createdAt.replaceFirst('T', ' ')}에 올렸어요',
                  style: SmashText.caption.copyWith(
                    color: SmashColors.textSecondary,
                  ),
                ),
                const SizedBox(height: SmashSpacing.sm),
                Row(
                  children: [
                    Expanded(
                      child: SmashButton(
                        label: '이전',
                        icon: Icons.chevron_left,
                        variant: SmashButtonVariant.secondary,
                        size: SmashButtonSize.medium,
                        onPressed: index > 0
                            ? () => setState(
                                () => _currentId = photos[index - 1].id,
                              )
                            : null,
                      ),
                    ),
                    const SizedBox(width: SmashSpacing.sm),
                    Expanded(
                      child: SmashButton(
                        label: '다음',
                        icon: Icons.chevron_right,
                        variant: SmashButtonVariant.secondary,
                        size: SmashButtonSize.medium,
                        onPressed: index < photos.length - 1
                            ? () => setState(
                                () => _currentId = photos[index + 1].id,
                              )
                            : null,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: SmashSpacing.sm),
                SmashButton(
                  label: '사진 저장',
                  icon: Icons.download_outlined,
                  variant: SmashButtonVariant.secondary,
                  size: SmashButtonSize.medium,
                  isLoading: _saving,
                  onPressed: (ready && !_saving && !deleting)
                      ? () => _save(photo)
                      : null,
                ),
                if (!ready)
                  Padding(
                    padding: const EdgeInsets.only(top: SmashSpacing.xs),
                    child: Semantics(
                      liveRegion: true,
                      child: SmashLabel(
                        loadFailed
                            ? '사진을 불러오지 못해서 저장할 수 없어요.'
                            : '사진을 불러오는 중이라 아직 저장할 수 없어요.',
                        style: SmashText.caption.copyWith(
                          color: SmashColors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: SmashSpacing.sm),
                SmashButton(
                  label: '이 사진 지우기',
                  icon: Icons.delete_outline,
                  variant: SmashButtonVariant.danger,
                  size: SmashButtonSize.medium,
                  isLoading: deleting,
                  onPressed: deleting ? null : () => _delete(photo),
                ),
              ],
            ),
          ),
        ),
      ),
      body: Center(
        child: InteractiveViewer(
          child: Semantics(
            image: true,
            label: '활동 사진 ${photos.length}장 중 ${index + 1}번째',
            child: FutureBuilder<Uint8List>(
              key: ValueKey(photo.id),
              future: future,
              builder: (context, snap) {
                if (snap.hasData) {
                  return Image.memory(
                    snap.data!,
                    fit: BoxFit.contain,
                    errorBuilder: (context, error, stack) => const Padding(
                      padding: EdgeInsets.all(SmashSpacing.lg),
                      child: SmashStateMessage(
                        icon: Icons.broken_image_outlined,
                        title: '사진을 표시하지 못했어요',
                      ),
                    ),
                  );
                }
                if (snap.hasError) {
                  return const Padding(
                    padding: EdgeInsets.all(SmashSpacing.lg),
                    child: SmashStateMessage(
                      icon: Icons.broken_image_outlined,
                      title: '사진을 불러오지 못했어요',
                    ),
                  );
                }
                return const SmashSkeletonPulse(
                  child: SmashSkeleton(height: 240),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
