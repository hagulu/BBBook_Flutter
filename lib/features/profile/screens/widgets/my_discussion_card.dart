import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/preview_text.dart';
import '../../../../shared/widgets/community_content.dart';
import '../../../discussion/utils/discussion_date.dart';
import '../../models/my_discussion_summary.dart';
import 'my_content_card_layout.dart';

/// "내가 작성한 토론" 목록 카드(`my-content-screens.md` §4-1).
class MyDiscussionCard extends StatelessWidget {
  const MyDiscussionCard({
    super.key,
    required this.discussion,
    required this.onTap,
  });

  final MyDiscussionSummary discussion;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final opacity = discussion.isClosed ? 0.5 : 1.0;

    return CommunityContentCard(
      onTap: onTap,
      child: MyContentCardLayout(
        book: discussion.book,
        dateLabel: formatRelativeDiscussionDateTime(discussion.createdAt),
        title: Opacity(
          opacity: opacity,
          child: Text(
            discussion.title ?? '',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 16,
              height: 1.4,
              fontWeight: FontWeight.bold,
              color: AppColors.of(context).textStrong,
            ),
          ),
        ),
        coverOverlay: discussion.isClosed
            ? ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: ColoredBox(
                  color: AppColors.mediaBackdrop.withValues(alpha: 0.55),
                  child: const Center(
                    child: Text(
                      '마감',
                      style: TextStyle(
                        color: AppColors.mediaForeground,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              )
            : null,
        // 마감 표시는 썸네일 오버레이만으로 하고, 텍스트 영역은 딤
        // 처리로만 마감 상태를 함께 드러낸다(별도 배지는 두지 않는다).
        content: Opacity(
          opacity: opacity,
          child: Text(
            discussion.isSpoiler
                ? '스포일러가 포함된 토론입니다'
                : (flattenPreviewText(discussion.previewText) ?? ''),
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              color: AppColors.of(context).textBody,
              height: 1.5,
            ),
          ),
        ),
      ),
    );
  }
}
