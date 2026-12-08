import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../../../core/storage/local_image_store.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../shared/widgets/book_thumbnail_frame.dart';
import '../../data/finished_cover_cache_manager.dart';
import '../../services/book_cover_image_store.dart';

/// 책장 그리드에서 표지가 차지하는 셀 너비의 비율.
const bookshelfGridCoverWidthFactor = 0.95;

/// 책 표지 썸네일. 이미지가 없거나 로드에 실패하면 제목으로 대체한다.
///
/// [imageUrl]은 서버 URL이 보통이지만, 로컬 저장 모드에서 사용자가 직접 고른
/// 표지는 로컬 파일 경로(`book_covers/...`)다([bookCoverImageStore]) — 그
/// 경우 네트워크 대신 로컬 파일에서 읽는다.
class BookCover extends StatelessWidget {
  const BookCover({
    super.key,
    required this.imageUrl,
    required this.title,
    this.imageFile,
    this.overlay,
    this.useDiskCache = false,
    this.plain = false,
  });

  final String? imageUrl;
  final String title;

  /// 새로 선택한 이미지 파일. 지정하면 저장된 [imageUrl]보다 우선한다.
  final File? imageFile;

  /// 표지 위에 표시하는 상태 표시 등. 표지와 같은 모서리로 잘린다.
  final Widget? overlay;

  /// true면 원본 이미지를 디스크에 캐시하고 표시할 크기로 디코딩한다.
  final bool useDiskCache;

  /// 표지를 확대해 배경에 사용할 때 이미지 층만 그린다.
  final bool plain;

  @override
  Widget build(BuildContext context) {
    final url = imageUrl;
    final localFile =
        imageFile ??
        (url == null || LocalImageStore.isRemote(url)
            ? null
            : bookCoverImageStore.resolveSync(url));
    final image = localFile != null
        ? _buildLocalImage(localFile)
        : url == null || url.isEmpty
        ? _placeholder()
        : _buildNetworkImage(url);

    if (plain) {
      return AspectRatio(
        aspectRatio: BookThumbnailFrame.aspectRatio,
        child: image,
      );
    }
    return BookThumbnailFrame(
      child: overlay == null
          ? image
          : Stack(fit: StackFit.expand, children: [image, overlay!]),
    );
  }

  Widget _buildLocalImage(File file) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // 직접 등록한 표지도 표시 크기로 디코딩해 화면 전환 시 캐시를 재사용한다.
        final width = _pixelWidth(context, constraints)?.ceil();
        return Image.file(
          file,
          fit: BoxFit.cover,
          cacheWidth: width == null ? null : _cacheWidthBucket(width),
          gaplessPlayback: true,
          errorBuilder: (context, error, stackTrace) => _placeholder(),
        );
      },
    );
  }

  Widget _buildNetworkImage(String url) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = _pixelWidth(context, constraints)?.round();
        if (!useDiskCache || width == null) {
          return Image.network(
            url,
            fit: BoxFit.cover,
            cacheWidth: width,
            errorBuilder: (context, error, stackTrace) => _placeholder(),
            loadingBuilder: _loadingImage,
          );
        }

        // 원본 바이트만 디스크에 캐시하고 디코딩 크기는 ResizeImage로 제한한다.
        // 디스크에서 리사이즈하면 콜드 캐시에서 디코딩과 인코딩이 추가된다.
        return Image(
          image: ResizeImage.resizeIfNeeded(
            _cacheWidthBucket(width),
            null,
            CachedNetworkImageProvider(
              url,
              cacheManager: FinishedCoverCacheManager.instance,
            ),
          ),
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) => _placeholder(),
          loadingBuilder: _loadingImage,
        );
      },
    );
  }

  // 폭이 1px 단위로 흔들려도 같은 디코딩 캐시 항목을 재사용한다.
  static int _cacheWidthBucket(int width) => ((width + 7) ~/ 8) * 8;

  static double? _pixelWidth(BuildContext context, BoxConstraints constraints) {
    return constraints.maxWidth.isFinite
        ? constraints.maxWidth * MediaQuery.devicePixelRatioOf(context)
        : null;
  }

  Widget _loadingImage(
    BuildContext context,
    Widget child,
    ImageChunkEvent? progress,
  ) {
    if (progress == null) return child;
    if (plain) return const SizedBox.shrink();
    return ColoredBox(color: AppColors.of(context).border);
  }

  Widget _placeholder() =>
      plain ? const SizedBox.shrink() : _CoverPlaceholder(title: title);
}

class _CoverPlaceholder extends StatelessWidget {
  const _CoverPlaceholder({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(color: AppColors.of(context).accentFill),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(8),
      child: Text(
        title,
        textAlign: TextAlign.center,
        maxLines: 4,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: AppColors.of(context).textStrong,
          fontWeight: FontWeight.bold,
          fontSize: 12,
        ),
      ),
    );
  }
}
