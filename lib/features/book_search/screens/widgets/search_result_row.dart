import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/author_display.dart';
import '../../../bookshelf/screens/widgets/book_cover.dart';
import '../../models/book_search_item.dart';

/// 검색 결과 목록의 표지 폭. 행 Skeleton(`AppSkeletonBookRows.flat`)도
/// 같은 값을 쓴다.
const double searchResultCoverWidth = 64;

/// 검색 결과 한 행: 표지 | 제목(두 줄까지) · 저자 · 출판사와 출간일. 카드·테두리
/// 없이 행 전체가 눌리고, 행 사이는 목록 쪽에서 옅은 구분선으로 나눈다(읽는 중
/// 목록과 같은 문법). book-search.md 기준.
class SearchResultRow extends StatelessWidget {
  const SearchResultRow({super.key, required this.item, required this.onTap});

  final BookSearchItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final author = item.author.displayedAuthorOrNull;
    final publisher = item.publisher;
    final pubDate = item.pubDate;
    final hasPublisher = publisher != null && publisher.isNotEmpty;
    final hasPubDate = pubDate != null && pubDate.isNotEmpty;
    final meta = [
      ?(hasPublisher ? publisher : null),
      ?(hasPubDate ? pubDate : null),
    ].join(' · ');
    final metaStyle = TextStyle(
      fontSize: 12,
      height: 1.3,
      color: AppColors.of(context).textMuted,
    );

    return Semantics(
      button: true,
      label: [item.title, ?author, if (meta.isNotEmpty) meta].join(', '),
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: searchResultCoverWidth,
                child: BookCover(imageUrl: item.coverUrl, title: item.title),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                        height: 1.3,
                        letterSpacing: -0.2,
                        color: colors.textStrong,
                      ),
                    ),
                    if (author != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        author,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.3,
                          color: colors.textMuted,
                        ),
                      ),
                    ],
                    if (meta.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      // 출판사와 출간일을 한 줄에 둔다. 출간일은 판본을 가리는
                      // 단서라 잘리지 않게 폭을 먼저 주고, 긴 출판사명만 줄인다.
                      Row(
                        children: [
                          if (hasPublisher)
                            Flexible(
                              child: Text(
                                publisher,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: metaStyle,
                              ),
                            ),
                          if (hasPubDate)
                            Text(
                              hasPublisher ? ' · $pubDate' : pubDate,
                              maxLines: 1,
                              style: metaStyle,
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
