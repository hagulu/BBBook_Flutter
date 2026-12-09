import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../shared/widgets/app_section.dart';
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

/// 책 검색 상세의 커뮤니티 미리보기 영역.
///
/// "생각나눔" 구역 제목 아래에 독자평·공개 독후감·토론 진입 행을 잇는다. 독자평
/// 행에는 평균 별점을, 그 아래에 최근 독자평 한 건을 대표로 붙인다. 개수는
/// community-preview 응답에서 얻는다. 독후감·토론 둘 다 0건이면 두 행을 접고,
/// 최근 독자평이 없으면 독자평 행을 숨기며, 셋 다 없으면 구역 자체를 접는다.
///
/// [userBookId]를 넘기면(이미 서재에 있는 책이면 넘긴다) 독후감 배지에서 내가
/// 이미 쓴 공개 독후감 수를 뺀다. 공개 독후감 목록 API(`GET .../reflections`)는
/// 로그인한 본인 글을 제외하고 내려주므로, 빼지 않으면 배지 숫자와 그 목록으로
/// 진입했을 때 실제로 보이는 글 수가 어긋난다. 서버에 아직 반영되지 않은 글(로컬
/// 저장 모드, 또는 push 대기 중인 dirty 행)은 community 응답의 개수에 포함돼
/// 있지 않으므로 빼지 않는다.
class BookCommunityPreviewSection extends ConsumerWidget {
  const BookCommunityPreviewSection({
    super.key,
    required this.isbn13,
    required this.bookTitle,
    this.userBookId,
    this.topSpacing = 28,
  });

  final String isbn13;
  final String bookTitle;
  final int? userBookId;

  /// 위 구역과의 간격. 보여줄 내용이 없어 구역이 접히면 간격도 함께 사라진다.
  final double topSpacing;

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

    // 독후감·토론 둘 다 0건이면 두 진입 행을 접는다.
    final showEntryRows =
        preview != null &&
        (preview.reflectionCount > 0 || preview.discussionCount > 0);
    // 최근 독자평이 없으면 독자평 행을 숨긴다(안내 문구도 없음).
    final showReviews = preview != null && preview.reviewItems.isNotEmpty;

    final List<Widget> rows;
    if (showEntryRows || showReviews) {
      rows = [
        if (showReviews) ...[
          EntryButton(
            label: '독자평',
            rating: preview.averageRating,
            onTap: () => _open(context, ref, BookCommunityTarget.reviews),
          ),
          // 최근 독자평은 대표로 하나만 보여주고, 나머지는 위 행에서 목록으로 본다.
          _ReviewPreview(
            item: preview.reviewItems.first,
            onTap: () => _open(context, ref, BookCommunityTarget.reviews),
          ),
        ],
        if (showEntryRows) ...[
          if (showReviews) const AppRowDivider(),
          EntryButton(
            label: '공개 독후감',
            count: reflectionCount,
            onTap: () => _open(context, ref, BookCommunityTarget.reflections),
          ),
          const AppRowDivider(),
          EntryButton(
            label: '토론',
            count: preview.discussionCount,
            onTap: () => _open(context, ref, BookCommunityTarget.discussions),
          ),
        ],
      ];
    } else if (previewState.hasError) {
      rows = [
        AppStateView.error(
          error: previewState.error,
          title: '커뮤니티 정보를 불러오지 못했습니다.',
          onRetry: () => ref.invalidate(previewProvider),
          compact: true,
        ),
      ];
    } else if (preview == null) {
      // 진입 행 두 줄이 들어올 자리.
      rows = const [
        AppSkeleton(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(height: 16),
              AppSkeletonLine(widthFactor: 0.3, height: 16),
              SizedBox(height: 32),
              AppSkeletonLine(widthFactor: 0.2, height: 16),
              SizedBox(height: 16),
            ],
          ),
        ),
      ];
    } else {
      // 독자평·독후감·토론이 모두 없으면 구역 자체를 접는다.
      return const SizedBox.shrink();
    }

    // 책 기록 상세와 같은 구역 문법: "제목 + 옆으로 이어지는 가는 선" 아래에 진입
    // 행을 옅은 구분선으로 잇는다.
    return Padding(
      padding: EdgeInsets.only(top: topSpacing),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AppSectionHeading(title: '생각나눔', bottomSpacing: 0),
          ...rows,
        ],
      ),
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

/// 독자평 행 아래에 붙는 대표 독자평 한 건(작성자·별점 / 본문 두 줄 / 공감 수).
/// 누르면 독자평 목록으로 간다.
class _ReviewPreview extends StatelessWidget {
  const _ReviewPreview({required this.item, required this.onTap});

  final BookCommunityReviewPreview item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 16),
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
