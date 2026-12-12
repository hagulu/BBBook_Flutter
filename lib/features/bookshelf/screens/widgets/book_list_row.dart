import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/author_display.dart';
import '../../../../shared/widgets/highlighted_text.dart';
import '../../models/book_item.dart';
import 'book_cover.dart';

/// 리스트 행 한 줄의 고정 높이(시스템 글자 배율 1.0 기준). 리스트를
/// `SliverFixedExtentList`로 그리는 화면(완독 탭)의 `itemExtent`·스크롤 오프셋
/// 계산과 실제 행 위젯 높이가 항상 같은 값을 참조해야 한다 —
/// [scaledBookListRowHeight]로만 읽는다. 배율을 강제로 낮추는 대신(그러면
/// 사용자가 고른 글자 크기를 못 받는다) 배율이 커지는 만큼 행 높이도 함께
/// 늘려 제목/작가/칩 한 줄이 꽉 찬 상태에서도 오버플로우가 나지 않게 한다.
const _kBookListRowHeight = 92.0;
const _kBookListRowHeightGrowth = 54.0;

double scaledBookListRowHeight(double textScale) {
  final growth = (textScale - 1.0).clamp(0.0, double.infinity);
  return _kBookListRowHeight + growth * _kBookListRowHeightGrowth;
}

/// 리스트 행의 태그/카테고리 칩 영역 높이(시스템 글자 배율 1.0 기준). 위
/// 행 높이와 같은 이유로 고정값 대신 배율에 맞춰 늘린다.
const _kBookListChipRowHeight = 22.0;
const _kBookListChipRowHeightGrowth = 13.0;

double _scaledBookListChipRowHeight(double textScale) {
  final growth = (textScale - 1.0).clamp(0.0, double.infinity);
  return _kBookListChipRowHeight + growth * _kBookListChipRowHeightGrowth;
}

/// 리스트 행의 표지 폭.
const bookListThumbWidth = 42.0;

/// 리스트 모드의 책 사이 구분선과 카테고리/태그 알약 사이 구분선이 같은
/// 색을 쓰도록 하나로 통일한 값. `AppColors.border`(불투명)보다는 옅고,
/// 완전 무채색 흐림보다는 살짝 진해 "보일랑 말랑" 정도로 보이게 한다.
Color _bookListDividerColor(BuildContext context) =>
    AppColors.of(context).border.withValues(alpha: 0.7);

/// 책 리스트 한 줄(완독 탭 리스트 보기·통합 검색 공용): 표지는 작게(제목
/// 대체용으로만) 두고 제목·작가/출판사·카테고리/태그를 한눈에 훑어볼 수 있게
/// 구성한다. 태그가 많아도 행 높이가 흔들리지 않도록 아래 줄은 감싸지 않고
/// 가로 스크롤로 흡수한다.
///
/// 아래 줄은 [meta](통합 검색 결과의 독서 상태 이름) → 내 별점(기록했을 때)
/// → 카테고리·태그 순이다. [highlightQuery]를 주면 제목·작가·출판사에서 일치하는
/// 부분을 굵게 표시한다.
class BookListRow extends StatelessWidget {
  const BookListRow({
    super.key,
    required this.book,
    required this.onTap,
    this.categoryColor,
    this.showDivider = true,
    this.meta,
    this.highlightQuery = '',
  });

  final BookItem book;
  final VoidCallback onTap;

  /// 카테고리 이름으로 마스터 목록에서 매핑한 실제 카테고리 색(없으면 null).
  final Color? categoryColor;

  /// 무리의 마지막 행에는 구분선을 그리지 않는다 — 바로 다음이 헤더라
  /// 이중으로 선이 겹쳐 보이지 않도록.
  final bool showDivider;
  final Widget? meta;
  final String highlightQuery;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final author = book.author.displayedAuthorOrNull;
    final publisher = book.publisher != null && book.publisher!.isNotEmpty
        ? book.publisher!
        : null;
    final hasChips = book.category != null || book.tags.isNotEmpty;
    final rating = book.myRating;
    final leading = <Widget>[
      ?meta,
      if (rating != null) _RatingLabel(rating: rating),
    ];
    final hasBottomLine = leading.isNotEmpty || hasChips;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final matchStyle = TextStyle(
      fontWeight: FontWeight.w800,
      color: colors.textStrong,
    );

    final row = InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SizedBox(
              width: bookListThumbWidth,
              child: BookCover(
                imageUrl: book.coverImageUrl,
                title: book.title,
                useDiskCache: true,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      if (book.isMasterpiece) ...[
                        const Icon(
                          PhosphorIconsFill.crown,
                          size: 14,
                          color: AppColors.highlightGold,
                        ),
                        const SizedBox(width: 4),
                      ],
                      Expanded(
                        child: Text.rich(
                          TextSpan(
                            children: searchHighlightSpans(
                              book.title,
                              highlightQuery,
                              matchStyle: matchStyle,
                            ),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                            color: colors.textStrong,
                          ),
                        ),
                      ),
                      if (book.isbn13 == null) ...[
                        const SizedBox(width: 4),
                        Semantics(
                          label: 'ISBN 미연결',
                          child: Icon(
                            PhosphorIconsFill.linkBreak,
                            size: 12,
                            color: colors.error,
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (author != null || publisher != null) ...[
                    const SizedBox(height: 2),
                    Text.rich(
                      TextSpan(
                        children: [
                          // 작가/번역가는 출판사와 구분되도록 진한 색을 쓴다
                          // (글자 크기·굵기는 그대로 두고 색만 바꾼다).
                          if (author != null)
                            TextSpan(
                              children: searchHighlightSpans(
                                author,
                                highlightQuery,
                                matchStyle: matchStyle,
                              ),
                              style: TextStyle(color: colors.textStrong),
                            ),
                          if (author != null && publisher != null)
                            const TextSpan(text: ' · '),
                          if (publisher != null)
                            TextSpan(
                              children: searchHighlightSpans(
                                publisher,
                                highlightQuery,
                                matchStyle: matchStyle,
                              ),
                            ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: colors.textMuted),
                    ),
                  ],
                  if (hasBottomLine) ...[
                    const SizedBox(height: 6),
                    SizedBox(
                      height: _scaledBookListChipRowHeight(textScale),
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        physics: const ClampingScrollPhysics(),
                        children: [
                          for (var i = 0; i < leading.length; i++) ...[
                            if (i > 0) const _ChipDivider(leading: true),
                            Center(child: leading[i]),
                          ],
                          if (leading.isNotEmpty && hasChips)
                            const _ChipDivider(leading: true),
                          if (book.category != null)
                            _ListChip(
                              label: book.category!,
                              color: categoryColor,
                            ),
                          // 카테고리와 태그는 성격이 달라 구분선을
                          // 두어야(체감상) 한눈에 훑기 쉽다.
                          if (book.category != null && book.tags.isNotEmpty)
                            const _ChipDivider(),
                          for (final tag in book.tags)
                            _ListChip(label: tag.name),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );

    return SizedBox(
      height: scaledBookListRowHeight(textScale),
      child: Stack(
        children: [
          Positioned.fill(child: row),
          if (showDivider)
            Positioned(
              left: bookListThumbWidth + 12,
              right: 8,
              bottom: 0,
              child: Container(
                height: 1,
                color: _bookListDividerColor(context),
              ),
            ),
        ],
      ),
    );
  }
}

/// 아래 줄의 내 별점(별 아이콘 + 숫자). 완독 그리드 별점과 같은 "내 평점"
/// 색을 쓴다.
class _RatingLabel extends StatelessWidget {
  const _RatingLabel({required this.rating});

  final double rating;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final text = rating == rating.roundToDouble()
        ? rating.toStringAsFixed(0)
        : rating.toStringAsFixed(1);
    return Semantics(
      label: '내 별점 $text',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(PhosphorIconsFill.star, size: 12, color: colors.accentGraphic),
          const SizedBox(width: 3),
          Text(
            text,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: colors.textBody,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

/// 알약 무리 사이를 구분하는 얇은 세로선. 카테고리 알약이 이미 오른쪽에
/// 6dp 여백(`_ListChip`의 margin)을 갖고 있으므로, 여기서는 오른쪽에만 같은
/// 6dp를 둬 양옆 간격을 맞춘다. 여백이 없는 글자([BookListRow.meta]) 뒤에
/// 올 때는 [leading]으로 왼쪽에도 같은 여백을 둔다.
class _ChipDivider extends StatelessWidget {
  const _ChipDivider({this.leading = false});

  final bool leading;

  @override
  Widget build(BuildContext context) {
    // 가로 스크롤 ListView는 자식에게 세로(cross axis) 방향으로 꽉 찬 tight
    // 제약을 주므로, Container에 height를 직접 줘도 무시되고 항상 부모
    // 높이(22)만큼 늘어난다. Center로 감싸 느슨한 제약을 만들어야 실제
    // 지정한 높이만큼만 짧게 그려진다.
    return Center(
      child: Container(
        width: 1,
        height: 12,
        margin: EdgeInsets.only(left: leading ? 8 : 0, right: leading ? 8 : 6),
        color: _bookListDividerColor(context),
      ),
    );
  }
}

/// 리스트 행의 카테고리/태그 알약. 카테고리는 실제 카테고리 색(마스터 목록
/// 기준, 배경만 옅게 물들이고 글자색은 그대로 유지)으로 구분하고, 매핑되는
/// 색이 없으면 일반 태그와 같은 중립색으로 보인다.
class _ListChip extends StatelessWidget {
  const _ListChip({required this.label, this.color});

  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(right: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: color == null
            ? AppColors.of(context).surfaceSubtle
            : color!.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(999),
      ),
      alignment: Alignment.center,
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: AppColors.of(context).textBody,
        ),
      ),
    );
  }
}
