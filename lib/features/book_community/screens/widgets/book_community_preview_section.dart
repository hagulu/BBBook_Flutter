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

/// 책 검색 상세의 커뮤니티 미리보기 영역.
///
/// 독후감/토론 개수는 community-preview 응답에서 얻는다. 독후감·토론 둘 다
/// 0건이면 진입 버튼 자체를 접고, 최근 독자평이 없으면 미리보기 섹션도 통째로
/// 숨겨 어색한 빈 공간을 만들지 않는다. 독자평은 평균 별점·최근 3건을 화면에
/// 직접 보여주고 하단 "더보기"로 전체 목록에 진입한다.
///
/// [userBookId]를 넘기면(이미 서재에 있는 책이면 넘긴다) 독후감 배지에서 내가
/// 이미 쓴 공개 독후감 수를 뺀다. 공개 독후감 목록 API(`GET .../reflections`)는
/// 로그인한 본인 글을 제외하고 내려주므로, 빼지 않으면 배지 숫자와 그 목록으로
/// 진입했을 때 실제로 보이는 글 수가 어긋난다. 서버에 아직 반영되지 않은 글(로컬
/// 저장 모드, 또는 push 대기 중인 dirty 행)은 community 응답의 개수에 포함돼
/// 있지 않으므로 빼지 않는다.
/// 커뮤니티 진입 행이 여는 목적지.
enum BookCommunityTarget { reviews, reflections, discussions }

/// [target]의 목록 화면을 연다.
Future<void> openBookCommunityTarget(
  BuildContext context, {
  required String isbn13,
  required String bookTitle,
  required BookCommunityTarget target,
}) {
  final Widget screen = switch (target) {
    BookCommunityTarget.reviews => BookReviewListScreen(
      isbn13: isbn13,
      bookTitle: bookTitle,
    ),
    BookCommunityTarget.reflections => PublicReflectionListScreen(
      isbn13: isbn13,
      bookTitle: bookTitle,
    ),
    BookCommunityTarget.discussions => DiscussionListScreen(
      isbn13: isbn13,
      bookTitle: bookTitle,
    ),
  };
  return Navigator.of(
    context,
  ).push<void>(MaterialPageRoute(builder: (_) => screen));
}

class BookCommunityPreviewSection extends ConsumerWidget {
  const BookCommunityPreviewSection({
    super.key,
    required this.isbn13,
    required this.bookTitle,
    this.userBookId,
  });

  final String isbn13;
  final String bookTitle;
  final int? userBookId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final previewProvider = bookCommunityPreviewProvider(isbn13);
    final previewState = ref.watch(previewProvider);
    final preview = previewState.valueOrNull;

    // 내 독후감의 공개 범위가 바뀌면 서버가 세는 공개 독후감 수도 달라진다.
    // 로컬 목록만 갱신되면 "서버 총수 − 내 공개 수" 계산이 어긋나므로, 저장·공개
    // 전환이 서버에 반영돼 동기화 버전이 오를 때 개수를 다시 불러온다.
    if (userBookId != null) {
      ref.listen<int>(bookReflectionSyncVersionProvider, (previous, next) {
        if (previous != next) ref.invalidate(previewProvider);
      });
    }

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

    // 독후감·토론 둘 다 0건이면 진입 버튼 자체를 접는다.
    final showEntryButtons =
        preview != null &&
        (preview.reflectionCount > 0 || preview.discussionCount > 0);
    // 최근 독자평이 없으면 섹션 자체를 숨긴다(안내 문구도 없음).
    final showReviews = preview != null && preview.reviewItems.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showEntryButtons)
          _EntryButtons(
            reflectionCount: reflectionCount,
            discussionCount: preview.discussionCount,
            onOpenReflections: () =>
                _open(context, ref, BookCommunityTarget.reflections),
            onOpenDiscussions: () =>
                _open(context, ref, BookCommunityTarget.discussions),
          ),
        if (showEntryButtons && showReviews) const SizedBox(height: 20),
        if (showReviews)
          _ReviewsPreview(
            preview: preview,
            onOpenReviews: () =>
                _open(context, ref, BookCommunityTarget.reviews),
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
  Future<void> _open(
    BuildContext context,
    WidgetRef ref,
    BookCommunityTarget target,
  ) async {
    await openBookCommunityTarget(
      context,
      isbn13: isbn13,
      bookTitle: bookTitle,
      target: target,
    );
    if (!context.mounted) return;
    ref.invalidate(bookCommunityPreviewProvider(isbn13));
  }
}

/// 독후감/토론 진입 버튼. 폭의 절반씩 쓰는 두 칸(라벨 위·개수 아래)이고, 위아래
/// 가는 선 안에 가운데 선 하나만 두어 카드 없이 한 덩어리로 읽히게 한다. 각 개수가
/// 아직 로딩 전(null)이면 배지 없이 버튼만 먼저 보여준다.
class _EntryButtons extends StatelessWidget {
  const _EntryButtons({
    required this.reflectionCount,
    required this.discussionCount,
    required this.onOpenReflections,
    required this.onOpenDiscussions,
  });

  /// 독후감 배지에 표시할 값. 내가 이미 쓴 공개 독후감 수를 뺀 값이 들어온다.
  final int? reflectionCount;
  final int? discussionCount;
  final VoidCallback onOpenReflections;
  final VoidCallback onOpenDiscussions;

  @override
  Widget build(BuildContext context) {
    final border = AppColors.of(context).border;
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
