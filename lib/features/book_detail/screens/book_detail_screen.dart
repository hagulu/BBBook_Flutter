import 'dart:developer' as developer;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/author_display.dart';
import '../../../shared/widgets/app_banner_ad.dart';
import '../../../shared/widgets/app_loading.dart';
import '../../../shared/widgets/app_section.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../../shared/widgets/app_snackbar.dart';
import '../../../shared/widgets/category_pill.dart';
import '../../../shared/widgets/community_content.dart';
import '../../auth/providers/auth_providers.dart';
import '../../book_community/screens/widgets/book_community_preview_section.dart';
import '../../book_record/providers/book_record_providers.dart';
import '../../book_record/screens/book_record_screen.dart';
import '../../book_record/screens/widgets/book_cover_band.dart';
import '../../book_record/screens/widgets/finish_confirm_dialog.dart';
import '../../book_record/screens/widgets/star_rating.dart';
import '../../bookshelf/models/book_status.dart';
import '../../bookshelf/models/record_patch.dart';
import '../../bookshelf/providers/bookshelf_providers.dart';
import '../../bookshelf/screens/widgets/book_cover.dart';
import '../providers/book_detail_providers.dart';
import 'widgets/add_status_dialog.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

/// 검색 결과 경유 책 상세 화면(`/books/[isbn]` 대응, book-detail.md).
/// `BookSearchScreen`의 검색 결과 카드에서 `Navigator.push`로 진입한다.
///
/// 책 정보 아래에 커뮤니티 미리보기(독자평/공개 독후감/주제 토론)를
/// 구성한다.
class BookDetailScreen extends ConsumerStatefulWidget {
  const BookDetailScreen({super.key, required this.isbn});

  final String isbn;

  @override
  ConsumerState<BookDetailScreen> createState() => _BookDetailScreenState();
}

class _BookDetailScreenState extends ConsumerState<BookDetailScreen> {
  Future<void> _addToShelf(BookDetailData data) async {
    final status = await showAddStatusDialog(context);
    if (status == null || !mounted) return;

    FinishConfirmResult? options;
    if (status == BookStatus.finished) {
      options = await showFinishConfirmDialog(
        context,
        showSource: true,
        showDifficulty: true,
        showRatingReview: true,
        showFinishedAt: true,
      );
      if (options == null || !mounted) return;
    }

    // 등록 중 화면을 닫아도 생성·명작 저장은 끝까지 하도록 화면 수명과 무관하게
    // 먼저 잡아 둔다. 화면 갱신·이동·안내는 mounted 확인 뒤에만 한다.
    final shelfRepository = ref.read(bookshelfRepositoryProvider);
    final recordRepository = ref.read(bookRecordRepositoryProvider);
    AppLoading.show(context);
    try {
      final result = await shelfRepository.createIsbnBook(
        isbn13: data.detail.isbn,
        title: data.detail.title,
        author: data.detail.author,
        publisher: data.detail.publisher,
        statsTotalPages: data.detail.pageCount == 0
            ? null
            : data.detail.pageCount,
        coverImageUrl: data.detail.coverUrl,
        categoryId: data.detail.categoryId,
        category: data.detail.category,
        status: status,
        sourceType: options?.sourceType?.apiValue,
        myRating: options?.myRating,
        shortReview: options?.shortReview,
        difficulty: options?.difficulty,
        wantToReread: options?.wantToReread ?? false,
        finishedAt: options?.finishedAt == null
            ? null
            : _formatDate(options!.finishedAt!),
      );
      // 명작은 생성 API가 받지 않으므로 생성 직후 로컬 우선 PATCH로 남긴다.
      // CREATE가 오프라인으로 대기 중이어도 dirty 필드가 보존돼, 생성 확정
      // 후 이어지는 PATCH 재시도에서 사용자가 고른 값을 반영한다.
      if (options?.isMasterpiece == true) {
        await recordRepository.updateRecord(
          result.userBookId,
          const RecordPatch(isMasterpiece: true),
        );
      }
      if (!mounted) return;
      ref.read(bookshelfSyncVersionProvider.notifier).state++;
      ref
          .read(bookDetailControllerProvider(widget.isbn).notifier)
          .markAddedToShelf(result.userBookId);
      // serverId는 서버 반영 여부일 뿐이라 로컬 저장 모드·오프라인에서는
      // 계속 null이다. 담기 자체는 로컬 저장으로 확정된다. 성공 안내는 따로
      // 하지 않는다 — 곧바로 방금 담은 책의 기록 화면으로 이동해 결과가
      // 화면에 드러난다.
      // 책 검색 → 책 상세 흐름에서 등록까지 끝나면 검색 결과는 다시 볼
      // 필요가 없다. 검색 화면과 현재 상세를 스택에서 함께 제거해, 기록
      // 상세에서 뒤로 가도 검색 결과로 돌아가지 않게 한다.
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(
          builder: (_) => BookRecordScreen(userBookId: result.userBookId),
        ),
        (route) => route.isFirst,
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.statusCode == 409) {
        ref.invalidate(bookDetailControllerProvider(widget.isbn));
      }
      AppSnackBar.error(context, e.message);
    } catch (e) {
      // ApiException만 잡으면 로컬 DB 예외 등은 안내 없이 조용히 사라진다
      // (finally의 AppLoading.hide()만 실행되고 화면은 그대로 멈춘 것처럼
      // 보인다) — 서버 요청까지 가지 못한 실패도 사용자에게 알린다.
      developer.log('[서재 추가] result=FAIL reason=${e.runtimeType}');
      if (mounted) AppSnackBar.error(context, '서재에 추가하지 못했습니다.');
    } finally {
      AppLoading.hide();
    }
  }

  Future<void> _openProductUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    bool launched;
    try {
      launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      launched = false;
    }
    if (!launched && mounted) {
      AppSnackBar.error(context, '구매 페이지를 열 수 없습니다.');
    }
  }

  String _formatDate(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(bookDetailControllerProvider(widget.isbn));

    // book_record_screen.dart와 동일한 패턴: hasValue를 우선 확인해 409 재조회
    // 등으로 잠깐 loading으로 전환되는 동안에도(이전 값이 있으면) 전체 화면을
    // "불러오는 중"으로 덮어쓰지 않고 오버레이만 얹는다.
    // 책 기록 상세와 같은 머리: 투명 앱바 아래로 표지를 번지게 한 띠가 이어지고,
    // 그 위에 표지 | 책 정보가 놓인다. 본문은 앱바 높이만큼 아래에서 시작한다.
    final topInset = bookBandTopInset(context);

    Widget body;
    Widget? bottomBar;
    if (state.hasValue) {
      final value = state.value!;
      final detail = value.detail;
      final description = detail.description;
      body = AppLoadingOverlay(
        isLoading: state.isLoading,
        child: SingleChildScrollView(
          // 앱바가 투명해 위로 튕기면 헤더 배경 위가 비어 보여 바운스를 막는다.
          physics: const ClampingScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 36),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(height: topInset),
              BookCoverBand(
                imageUrl: detail.coverUrl,
                title: detail.title,
                extendUp: topInset,
                child: _DetailHeader(data: value),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (description != null && description.isNotEmpty) ...[
                      const AppSectionHeading(title: '책 소개'),
                      _Description(description: description),
                      const AppBannerAd(topSpacing: 20),
                    ],
                    BookCommunityPreviewSection(
                      isbn13: detail.isbn,
                      bookTitle: detail.title,
                      userBookId: value.userBookId,
                      // 첫 구역이면 띠 바로 아래라 간격을 줄인다.
                      topSpacing: description != null && description.isNotEmpty
                          ? 28
                          : 4,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
      bottomBar = _BottomActionBar(
        data: value,
        onAddToShelf: () => _addToShelf(value),
        onBuy: detail.productUrl == null || detail.productUrl!.isEmpty
            ? null
            : () => _openProductUrl(detail.productUrl!),
      );
    } else if (state.hasError) {
      body = Padding(
        padding: EdgeInsets.only(top: topInset),
        child: CommunityContentErrorState(
          error: state.error,
          message: '책 정보를 불러오지 못했습니다.',
          onRetry: () {
            // 직전 연결 오류로 걸린 일시 대기를 풀어야 실제로 다시 요청한다.
            ref.read(apiClientProvider).requestUserRetry();
            ref.invalidate(bookDetailControllerProvider(widget.isbn));
          },
        ),
      );
    } else {
      body = _BookDetailSkeleton(topInset: topInset);
    }

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: const BookBandAppBar(),
      body: body,
      bottomNavigationBar: bottomBar,
    );
  }
}

/// 서재 담기/구매 버튼을 화면 하단에 고정하는 CTA 바.
class _BottomActionBar extends StatelessWidget {
  const _BottomActionBar({
    required this.data,
    required this.onAddToShelf,
    required this.onBuy,
  });

  final BookDetailData data;
  final VoidCallback onAddToShelf;
  final VoidCallback? onBuy;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        decoration: BoxDecoration(
          color: AppColors.of(context).pageBackground,
          border: Border(top: BorderSide(color: AppColors.of(context).border)),
        ),
        child: Row(
          children: [
            Expanded(
              child: ElevatedButton.icon(
                onPressed: data.existsInShelf ? null : onAddToShelf,
                icon: Icon(
                  data.existsInShelf
                      ? PhosphorIconsFill.checkCircle
                      : PhosphorIconsRegular.bookmarkSimple,
                  size: 18,
                ),
                label: Text(data.existsInShelf ? '이미 서재에 있음' : '서재 담기'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: onBuy,
                icon: const Icon(
                  PhosphorIconsRegular.shoppingCartSimple,
                  size: 18,
                ),
                label: const Text('구매'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 표지 번짐 띠 위 표지 | 책 정보 + 책 소개 구역 모양의 Skeleton.
class _BookDetailSkeleton extends StatelessWidget {
  const _BookDetailSkeleton({required this.topInset});

  /// 투명 앱바 아래까지 띠가 이어지도록 위쪽에 그만큼 채운다.
  final double topInset;

  @override
  Widget build(BuildContext context) {
    return AppSkeletonBody(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BookCoverBand(
            topPadding: topInset + 12,
            child: const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppSkeletonBookCover(width: bookBandCoverWidth),
                SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AppSkeletonLine(widthFactor: 0.25, height: 11),
                      SizedBox(height: 10),
                      AppSkeletonLine(height: 18),
                      SizedBox(height: 6),
                      AppSkeletonLine(widthFactor: 0.6, height: 18),
                      SizedBox(height: 10),
                      AppSkeletonLine(widthFactor: 0.4, height: 13),
                      SizedBox(height: 6),
                      AppSkeletonLine(widthFactor: 0.5, height: 12),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppSkeletonLine(widthFactor: 0.22, height: 14),
                SizedBox(height: 16),
                AppSkeletonParagraph(lines: 6, lineHeight: 14, spacing: 10),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 띠 위 머리: 표지 | 카테고리 알약 · 제목 · 저자 · 출판사와 쪽수·출간일 · 별점.
/// 책 기록 상세의 헤더와 같은 배치·글자 규격이다(여기서는 누르는 곳이 아니다).
class _DetailHeader extends ConsumerWidget {
  const _DetailHeader({required this.data});

  final BookDetailData data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = AppColors.of(context);
    final detail = data.detail;
    // 색을 맞출 카테고리가 없는 책이면 카테고리 목록 provider를 구독하지 않는다.
    Color? categoryColor;
    if (detail.category != null && detail.categoryId != null) {
      final categories = ref.watch(bookCategoriesProvider).valueOrNull;
      if (categories != null) {
        for (final category in categories) {
          if (category.id == detail.categoryId) {
            categoryColor = category.color;
            break;
          }
        }
      }
    }
    final metaParts = <String>[
      if (detail.publisher != null && detail.publisher!.isNotEmpty)
        detail.publisher!,
      if (detail.pageCount > 0) '${detail.pageCount}쪽',
      if (detail.pubDate != null && detail.pubDate!.isNotEmpty)
        _formatPublicationDate(detail.pubDate!),
    ];
    final rating = detail.displayRating;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: bookBandCoverWidth,
          child: BookCover(imageUrl: detail.coverUrl, title: detail.title),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (detail.category != null) ...[
                CategoryPill(label: detail.category!, color: categoryColor),
                const SizedBox(height: 8),
              ],
              Text(
                detail.title,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 18,
                  height: 1.3,
                  letterSpacing: -0.3,
                  color: colors.textStrong,
                ),
              ),
              if (detail.author.displayedAuthorOrNull case final author?) ...[
                const SizedBox(height: 6),
                Text(
                  author,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: colors.textBody,
                  ),
                ),
              ],
              if (metaParts.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  metaParts.join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: colors.textBody),
                ),
              ],
              if (rating != null) ...[
                const SizedBox(height: 8),
                Semantics(
                  label: '평균 별점 ${rating.toStringAsFixed(1)}',
                  excludeSemantics: true,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      StarRatingDisplay(rating: rating, size: 14),
                      const SizedBox(width: 6),
                      Text(
                        rating.toStringAsFixed(1),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: colors.textStrong,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  static String _formatPublicationDate(String value) {
    final date = value.trim();
    if (!RegExp(r'^\d{8}$').hasMatch(date)) return date;
    return '${date.substring(0, 4)}-${date.substring(4, 6)}-${date.substring(6, 8)}';
  }
}

/// 책 소개 본문. 카드 없이 구역 제목 아래 바로 놓고, 기본 7줄까지만 보이다가
/// 넘치면 브랜드색 "더보기/접기" 글자 링크로 펼친다.
class _Description extends StatefulWidget {
  const _Description({required this.description});

  final String description;

  static const int _collapsedMaxLines = 7;

  @override
  State<_Description> createState() => _DescriptionState();
}

class _DescriptionState extends State<_Description> {
  bool _expanded = false;

  void _toggle() => setState(() => _expanded = !_expanded);

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final span = TextSpan(
      style: TextStyle(fontSize: 14, color: colors.textBody, height: 1.6),
      children: _parseBoldSpans(widget.description),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final textScaler = MediaQuery.textScalerOf(context);
        final painter = TextPainter(
          text: span,
          maxLines: _Description._collapsedMaxLines,
          textDirection: TextDirection.ltr,
          textScaler: textScaler,
        )..layout(maxWidth: constraints.maxWidth);
        final isOverflowing = painter.didExceedMaxLines;
        painter.dispose();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 6),
            RichText(
              text: span,
              textScaler: textScaler,
              maxLines: _expanded ? null : _Description._collapsedMaxLines,
              overflow: _expanded
                  ? TextOverflow.visible
                  : TextOverflow.ellipsis,
            ),
            if (isOverflowing)
              Semantics(
                button: true,
                expanded: _expanded,
                label: _expanded ? '책 소개 접기' : '책 소개 더보기',
                onTap: _toggle,
                excludeSemantics: true,
                child: InkWell(
                  onTap: _toggle,
                  borderRadius: BorderRadius.circular(8),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 44),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _expanded ? '접기' : '더보기',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: colors.accentForeground,
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(
                            _expanded
                                ? PhosphorIconsRegular.caretUp
                                : PhosphorIconsRegular.caretDown,
                            size: 14,
                            color: colors.accentForeground,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  static final RegExp _boldTagPattern = RegExp(
    r'<b>(.*?)</b>',
    caseSensitive: false,
    dotAll: true,
  );

  /// `<b>` 태그만 진하게 표시하고 나머지 텍스트는 그대로 표시한다.
  static List<TextSpan> _parseBoldSpans(String text) {
    final spans = <TextSpan>[];
    var lastEnd = 0;
    for (final match in _boldTagPattern.allMatches(text)) {
      if (match.start > lastEnd) {
        spans.add(TextSpan(text: text.substring(lastEnd, match.start)));
      }
      spans.add(
        TextSpan(
          text: match.group(1),
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
      );
      lastEnd = match.end;
    }
    if (lastEnd < text.length) {
      spans.add(TextSpan(text: text.substring(lastEnd)));
    }
    return spans;
  }
}
