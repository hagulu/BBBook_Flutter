import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/preview_text.dart';
import '../../../../shared/widgets/community_content.dart';
import '../../../discussion/utils/discussion_date.dart';
import '../../models/book_reflection.dart';

/// 독후감 한 줄. 카드 없이 제목 · 본문 미리보기 · 날짜(공개 표시)만 둔다.
///
/// [compact]는 책 기록 상세 안의 인라인 구역용이다 — 본문 미리보기를 한 줄로
/// 줄이고 여백을 덜어, 여러 개가 있어도 구역이 길어지지 않게 한다. 전체 목록은
/// 3줄 미리보기를 쓴다.
class BookReflectionRow extends StatelessWidget {
  const BookReflectionRow({
    super.key,
    required this.reflection,
    required this.showVisibility,
    required this.onTap,
    this.compact = false,
  });

  final BookReflection reflection;

  /// 공개/비공개 구분은 서버에 올린 독후감에만 의미가 있다 — 계정이 없으면
  /// 모두 이 기기에만 있는 글이라 표시를 감춘다.
  final bool showVisibility;
  final VoidCallback? onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final title = reflection.title?.trim();
    final hasTitle = title != null && title.isNotEmpty;
    final preview = flattenPreviewText(reflection.contentText);
    final hasPreview = preview != null && preview.isNotEmpty;
    final isPublic = showVisibility && reflection.isPublic;
    final dateLabel = formatRelativeDiscussionDate(reflection.createdAt);

    return Semantics(
      button: onTap != null,
      label:
          '독후감, ${hasTitle ? title : '제목 없음'}, $dateLabel'
          '${isPublic ? ', 공개 독후감' : ''}',
      onTap: onTap,
      excludeSemantics: true,
      child: CommunityContentCard(
        onTap: onTap,
        padding: compact
            ? const EdgeInsets.symmetric(vertical: 14)
            : const EdgeInsets.only(top: 24, bottom: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              hasTitle ? title : '제목 없음',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.textStrong,
                fontSize: compact ? 15 : 16,
                height: 1.4,
                letterSpacing: -0.2,
                fontWeight: compact ? FontWeight.w600 : FontWeight.bold,
              ),
            ),
            if (hasPreview) ...[
              SizedBox(height: compact ? 4 : 8),
              Text(
                preview,
                maxLines: compact ? 1 : 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colors.textBody,
                  fontSize: 13,
                  height: 1.5,
                ),
              ),
            ],
            SizedBox(height: compact ? 6 : 12),
            Row(
              children: [
                Text(
                  dateLabel,
                  style: TextStyle(color: colors.textMuted, fontSize: 11),
                ),
                if (isPublic) ...[
                  const Spacer(),
                  Icon(
                    PhosphorIconsRegular.globe,
                    size: 14,
                    color: colors.textMuted,
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
