import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../shared/widgets/app_skeleton.dart';
import '../../../../shared/widgets/app_state_view.dart';
import '../../../../shared/widgets/community_content.dart';
import '../../../book_detail/screens/book_review_list_screen.dart';
import '../../../book_record/screens/widgets/entry_button.dart';
import '../../../book_record/screens/widgets/star_rating.dart';
import '../../../book_reflection/providers/book_reflection_providers.dart';
import '../../../discussion/screens/discussion_list_screen.dart';
import '../../../discussion/utils/discussion_date.dart';
import '../../../public_reflection/screens/public_reflection_list_screen.dart';
import '../../models/book_community.dart';
import '../../providers/book_community_providers.dart';

/// 책 검색 상세·책 기록 상세(생각나눔 탭)가 공유하는 커뮤니티 미리보기 영역.
///
/// 독후감/토론 개수는 항상 community-preview 응답에서 얻는다(그 응답의
/// `reflections.count`/`discussions.count`가 community-counts의 값과
/// 정의가 같다). 독자평 전체 개수(`reviewCount`)만 community-preview에
/// 없어서, 그 값이 실제로 필요한 화면([showReviewButton] true)에서만
/// community-counts를 추가로 부른다 — 두 요청은 서로 독립된 provider라 한쪽이
/// 실패해도 다른 쪽 데이터는 그대로 표시된다. 독자평 평균 별점도 이때 같은
/// community-counts 응답의 `averageRating`을 함께 쓴다.
///
/// 독후감/토론은 세로로 쌓은 큼직한 진입 버튼이다.
///
/// 책 검색 상세([showReviewButton] 기본값 false)에서는 독자평도 평균
/// 별점·최근 3건을 화면에 직접 보여주고 하단 "더보기"로 전체 목록에
/// 진입하며, 독후감·토론 둘 다 0건이면 진입 버튼 자체를 접고, 최근
/// 독자평이 없으면 미리보기 섹션도 통째로 숨겨 어색한 빈 공간을 만들지
/// 않는다.
///
/// 책 기록 상세의 생각나눔 탭([showReviewButton] true)에서는 이미 내 책장에
/// 있는 책이라 세 진입 버튼(독자평 포함)을 개수와 무관하게 항상 보여주고,
/// 독자평은 진입 버튼만 두어 최근 독자평 미리보기는 보여주지 않는다(사용자
/// 확인 사항).
///
/// [userBookId]를 넘기면(두 화면 모두 가능 — 검색 상세도 이미 서재에 있는
/// 책이면 넘긴다) 독후감 배지에서 내가 이미 쓴 공개 독후감 수를 뺀다.
/// 공개 독후감 목록 API(`GET .../reflections`)는 로그인한 본인 글을
/// 제외하고 내려주므로, 빼지 않으면 배지 숫자와 그 목록으로 진입했을 때
/// 실제로 보이는 글 수가 어긋난다(생각나눔 탭은 그 책의 독후감 탭에 자기
/// 글이 따로 보이므로 "다른 사람이 쓴 개수"만 의미가 있다는 점도 같다).
/// 서버에 아직 반영되지 않은 글(로컬 저장 모드, 또는 push 대기 중인 dirty
/// 행)은 community 응답의 개수에 포함돼 있지 않으므로 빼지 않는다.
class BookCommunityPreviewSection extends ConsumerWidget {
  const BookCommunityPreviewSection({
    super.key,
    required this.isbn13,
    required this.bookTitle,
    this.userBookId,
    this.showReviewButton = false,
  });

  final String isbn13;
  final String bookTitle;
  final int? userBookId;
  final bool showReviewButton;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final previewProvider = bookCommunityPreviewProvider(isbn13);
    final previewState = ref.watch(previewProvider);
    final preview = previewState.valueOrNull;

    final reviewCounts = showReviewButton
        ? ref.watch(bookCommunityCountsProvider(isbn13)).valueOrNull
        : null;
    final reviewCount = reviewCounts?.reviewCount;
    final reviewAverageRating = reviewCounts?.averageRating;

    final myPublicReflectionCount = userBookId == null
        ? 0
        : (ref.watch(bookReflectionListProvider(userBookId!)).valueOrNull ??
                  const [])
              .where(
                (r) =>
                    r.isPublic &&
                    !r.isHidden &&
                    r.serverId != null &&
                    !r.isDirty,
              )
              .length;
    final reflectionCount = preview == null
        ? null
        : math.max(0, preview.reflectionCount - myPublicReflectionCount);

    // 생각나눔 탭은 항상 세 버튼을 보여준다. 검색 상세는 독후감·토론 둘 다
    // 0건이면 진입 버튼 자체를 접는다(사용자 확인 사항).
    final showEntryButtons =
        showReviewButton ||
        (preview != null &&
            (preview.reflectionCount > 0 || preview.discussionCount > 0));
    // 책 검색 상세에서만 최근 독자평 미리보기를 보여준다. 생각나눔 탭은
    // 이미 독자평 진입 버튼이 있으므로 미리보기를 중복 노출하지 않는다
    // (사용자 확인 사항). 최근 독자평이 없으면 섹션 자체를 숨긴다(안내
    // 문구도 없음).
    final showReviews =
        !showReviewButton && preview != null && preview.reviewItems.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showEntryButtons)
          _EntryButtons(
            reviewCount: reviewCount,
            reviewAverageRating: reviewAverageRating,
            reflectionCount: reflectionCount,
            discussionCount: preview?.discussionCount,
            showReviewButton: showReviewButton,
            onOpenReviews: () => _openReviews(context, ref),
            onOpenReflections: () => _openReflections(context, ref),
            onOpenDiscussions: () => _openDiscussions(context, ref),
          ),
        if (showEntryButtons && showReviews) const SizedBox(height: 20),
        if (showReviews)
          _ReviewsPreview(
            preview: preview,
            onOpenReviews: () => _openReviews(context, ref),
          ),
        if (!showEntryButtons && !showReviews) ...[
          if (previewState.hasError)
            AppStateView.error(
              error: previewState.error,
              title: '커뮤니티 정보를 불러오지 못했습니다.',
              onRetry: () => ref.invalidate(previewProvider),
              compact: true,
            )
          else if (preview == null)
            // 독후감·토론 두 칸 메뉴([_EntryButtons])가 들어올 자리.
            const AppSkeleton(
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AppSkeletonLine(width: 40, height: 13),
                        SizedBox(height: 10),
                        AppSkeletonLine(width: 28, height: 22),
                      ],
                    ),
                  ),
                  SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AppSkeletonLine(width: 28, height: 13),
                        SizedBox(height: 10),
                        AppSkeletonLine(width: 28, height: 22),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }

  /// 진입 화면에서 돌아오면 새 리뷰 작성 등으로 개수가 바뀌었을 수 있어
  /// 커뮤니티 정보를 다시 불러온다.
  Future<void> _openReviews(BuildContext context, WidgetRef ref) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) =>
            BookReviewListScreen(isbn13: isbn13, bookTitle: bookTitle),
      ),
    );
    if (!context.mounted) return;
    _invalidate(ref);
  }

  Future<void> _openReflections(BuildContext context, WidgetRef ref) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) =>
            PublicReflectionListScreen(isbn13: isbn13, bookTitle: bookTitle),
      ),
    );
    if (!context.mounted) return;
    _invalidate(ref);
  }

  Future<void> _openDiscussions(BuildContext context, WidgetRef ref) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) =>
            DiscussionListScreen(isbn13: isbn13, bookTitle: bookTitle),
      ),
    );
    if (!context.mounted) return;
    _invalidate(ref);
  }

  void _invalidate(WidgetRef ref) {
    ref.invalidate(bookCommunityPreviewProvider(isbn13));
    ref.invalidate(bookCommunityCountsProvider(isbn13));
  }
}

/// 독자평(생각나눔 탭만)/독후감/토론 진입 버튼. 각 버튼은 전체 폭을 차지하며
/// 아이콘 + 라벨(1줄) + 평점/개수(2줄)로 구성된 2줄 규격이다(사용자 확인
/// 사항). 각 개수가 아직 로딩 전(null)이면 배지 없이 버튼만 먼저 보여준다.
class _EntryButtons extends StatelessWidget {
  const _EntryButtons({
    required this.reviewCount,
    required this.reviewAverageRating,
    required this.reflectionCount,
    required this.discussionCount,
    required this.showReviewButton,
    required this.onOpenReviews,
    required this.onOpenReflections,
    required this.onOpenDiscussions,
  });

  final int? reviewCount;
  final double? reviewAverageRating;

  /// 독후감 배지에 표시할 값. 생각나눔 탭에서는 내가 이미 쓴 공개 독후감
  /// 수를 뺀 값이 들어온다.
  final int? reflectionCount;
  final int? discussionCount;
  final bool showReviewButton;
  final VoidCallback onOpenReviews;
  final VoidCallback onOpenReflections;
  final VoidCallback onOpenDiscussions;

  @override
  Widget build(BuildContext context) {
    final border = AppColors.of(context).border;
    if (!showReviewButton) {
      // 책 검색 상세: 폭의 절반씩 쓰는 두 칸. 위아래 가는 선 안에 가운데 선
      // 하나만 두어 카드 없이 한 덩어리로 읽히게 한다.
      return DecoratedBox(
        decoration: BoxDecoration(
          border: Border.symmetric(horizontal: BorderSide(color: border)),
        ),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: EntryButton(
                  label: '독후감',
                  count: reflectionCount,
                  onTap: onOpenReflections,
                  stacked: true,
                  padding: const EdgeInsets.fromLTRB(4, 14, 12, 14),
                ),
              ),
              VerticalDivider(width: 1, thickness: 1, color: border),
              Expanded(
                child: EntryButton(
                  label: '토론',
                  count: discussionCount,
                  onTap: onOpenDiscussions,
                  stacked: true,
                  padding: const EdgeInsets.fromLTRB(16, 14, 4, 14),
                ),
              ),
            ],
          ),
        ),
      );
    }

    // 생각나눔 탭: 전체 폭 세 줄. 줄 사이만 옅은 선으로 나눈다.
    final divider = Divider(height: 1, color: border.withValues(alpha: 0.6));
    return Column(
      children: [
        EntryButton(
          label: '독자평',
          description: '다른 독자들이 남긴 한 줄 평',
          count: reviewCount,
          rating: reviewAverageRating,
          onTap: onOpenReviews,
        ),
        divider,
        EntryButton(
          label: '독후감',
          description: '공개된 독후감 읽어 보기',
          count: reflectionCount,
          onTap: onOpenReflections,
        ),
        divider,
        EntryButton(
          label: '토론',
          description: '책을 두고 나누는 이야기',
          count: discussionCount,
          onTap: onOpenDiscussions,
        ),
      ],
    );
  }
}

/// 독자평 미리보기: 평균 별점(전체 기준) + 최근 3건 + 전체 목록 진입.
///
/// 호출부가 이미 `reviewItems.isNotEmpty`일 때만 이 위젯을 렌더링한다(최근
/// 독자평이 없으면 안내 문구도 없이 섹션 전체를 숨긴다 — 사용자 확인 사항).
class _ReviewsPreview extends StatelessWidget {
  const _ReviewsPreview({required this.preview, required this.onOpenReviews});

  final BookCommunityPreview preview;
  final VoidCallback onOpenReviews;

  @override
  Widget build(BuildContext context) {
    final items = preview.reviewItems;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '독자평',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                  color: AppColors.of(context).textStrong,
                ),
              ),
            ),
            if (preview.averageRating != null) ...[
              StarRatingDisplay(
                rating: preview.averageRating!,
                size: 14,
                filledColor: AppColors.of(context).accentGraphic,
              ),
              const SizedBox(width: 6),
              Text(
                preview.averageRating!.toStringAsFixed(1),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.of(context).textStrong,
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 4),
        for (var i = 0; i < items.length; i++) ...[
          if (i != 0) Divider(height: 1, color: AppColors.of(context).border),
          _ReviewPreviewCard(item: items[i], onTap: onOpenReviews),
        ],
        const SizedBox(height: 8),
        Center(
          child: TextButton(
            onPressed: onOpenReviews,
            style: TextButton.styleFrom(
              foregroundColor: AppColors.of(context).accentForeground,
            ),
            child: const Text(
              '더보기',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ),
      ],
    );
  }
}

class _ReviewPreviewCard extends StatelessWidget {
  const _ReviewPreviewCard({required this.item, required this.onTap});

  final BookCommunityReviewPreview item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CommunityAuthorRow(
              nickname: item.user.nickname,
              profileImageUrl: item.user.profileImageUrl,
              dateLabel: formatRelativeDiscussionDate(item.createdAt),
              avatarRadius: 12,
              trailing: item.rating != null
                  ? StarRatingDisplay(
                      rating: item.rating!,
                      size: 12,
                      filledColor: AppColors.of(context).accentGraphic,
                    )
                  : null,
            ),
            const SizedBox(height: 8),
            Text(
              item.content,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                color: AppColors.of(context).textBody,
                height: 1.4,
              ),
            ),
            if (item.likeCount > 0) ...[
              const SizedBox(height: 8),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    PhosphorIconsRegular.heart,
                    size: 13,
                    color: AppColors.of(context).controlInactive,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '공감 ${item.likeCount}',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.of(context).textMuted,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
