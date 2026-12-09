import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../shared/widgets/community_content.dart';
import '../../../../shared/widgets/highlighted_text.dart';
import '../../../book_note/screens/book_note_detail_screen.dart';
import '../../../book_note/utils/memo_highlight.dart';
import '../../../bookshelf/models/book_item.dart';
import '../../../discussion/utils/discussion_date.dart';
import '../../../profile/models/my_content_book.dart';
import '../../../profile/screens/widgets/my_content_card_layout.dart';
import '../../models/unified_search.dart';
import '../../services/search_snippet.dart';

/// 통합 검색의 노트 결과 한 건(메모 하나). "내가 작성한 독후감" 목록 카드와
/// 같은 틀(책 제목 줄 · 표지 | 미리보기 · 작성일)에, 글 제목 자리에는 메모
/// 유형·노트 이름·쪽수를 둔다. 미리보기는 검색어 주변 문맥이다.
class MemoSearchResultCard extends StatelessWidget {
  const MemoSearchResultCard({
    super.key,
    required this.hit,
    required this.query,
    required this.onTap,
  });

  final MemoSearchHit hit;
  final String query;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final memo = hit.memo;
    final typeStyle = NoteMemoTypeStyle.of(context, memo.type);
    final pageLabel = memo.pageLabel;
    final muted = TextStyle(fontSize: 12, color: colors.textMuted);

    return CommunityContentCard(
      onTap: onTap,
      child: MyContentCardLayout(
        book: _bookRef(hit.book),
        dateLabel: formatRelativeDiscussionDateTime(memo.createdAt),
        title: Row(
          children: [
            Icon(typeStyle.icon, size: 14, color: typeStyle.foreground),
            const SizedBox(width: 5),
            Text(
              memo.type.label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: typeStyle.foreground,
              ),
            ),
            Text(' · ', style: muted),
            Flexible(
              child: Text(
                hit.note.displayTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: colors.textStrong,
                ),
              ),
            ),
            if (pageLabel != null) ...[
              const SizedBox(width: 8),
              Text(pageLabel, style: muted),
            ],
          ],
        ),
        content: _SnippetText(
          text: stripMemoHighlightMarkup(memo.content),
          query: query,
        ),
      ),
    );
  }
}

/// 통합 검색의 독후감 결과 한 건. "내가 작성한 독후감" 목록 카드와 같은 틀에
/// 제목·미리보기의 검색어를 굵게 표시하고, 미리보기는 검색어 주변 문맥이다.
class ReflectionSearchResultCard extends StatelessWidget {
  const ReflectionSearchResultCard({
    super.key,
    required this.hit,
    required this.query,
    required this.onTap,
  });

  final ReflectionSearchHit hit;
  final String query;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final reflection = hit.reflection;
    return CommunityContentCard(
      onTap: onTap,
      child: MyContentCardLayout(
        book: _bookRef(hit.book),
        dateLabel: formatRelativeDiscussionDateTime(reflection.createdAt),
        title: Text.rich(
          TextSpan(
            children: searchHighlightSpans(
              reflection.title ?? '',
              query,
              matchStyle: const TextStyle(fontWeight: FontWeight.w900),
            ),
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 16,
            height: 1.4,
            fontWeight: FontWeight.bold,
            color: colors.textStrong,
          ),
        ),
        content: _SnippetText(text: reflection.contentText ?? '', query: query),
      ),
    );
  }
}

MyContentBookRef _bookRef(BookItem book) => MyContentBookRef(
  title: book.title,
  author: book.author,
  coverImageUrl: book.coverImageUrl,
);

/// 검색어 주변 문맥 미리보기(최대 3줄, 검색어 굵게).
class _SnippetText extends StatelessWidget {
  const _SnippetText({required this.text, required this.query});

  final String text;
  final String query;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Text.rich(
      TextSpan(
        children: searchHighlightSpans(
          buildSearchSnippet(text, query),
          query,
          matchStyle: TextStyle(
            fontWeight: FontWeight.w700,
            color: colors.textStrong,
          ),
        ),
      ),
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 13, color: colors.textBody, height: 1.5),
    );
  }
}
