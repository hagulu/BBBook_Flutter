import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../bookshelf/models/book_item.dart';
import 'rating_sheet.dart';
import 'star_rating.dart';

/// 내 평점·표시 줄([RatingMarksRow]) + 한줄 평. 둘 다 같은 시트([showRatingSheet])로
/// 고친다. 카드 없이 평점 줄과 인용 줄로만 이뤄져 "나의 평가" 구역 안에 들어간다.
///
/// 완독 상태에서만 노출된다(호출부 `book_record_screen.dart` 참고) — 완독
/// 확인 팝업에서 입력한 값도 결국 이 필드에 반영되므로, 완독 이후에는 여기서
/// 계속 고쳐 쓸 수 있다.
class RatingReviewSection extends StatelessWidget {
  const RatingReviewSection({
    super.key,
    required this.userBookId,
    required this.book,
  });

  final int userBookId;
  final BookItem book;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final hasReview = book.shortReview != null && book.shortReview!.isNotEmpty;
    // 한줄 평을 눌러도 별점과 같은 시트가 열리고, 한줄 평 입력에 커서가 놓인다.
    void openReview() => showRatingSheet(
      context,
      userBookId: userBookId,
      book: book,
      canRate: true,
      focusReview: true,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RatingMarksRow(userBookId: userBookId, book: book, canRate: true),
        Semantics(
          button: true,
          label: hasReview ? '한줄 평, ${book.shortReview}' : '한줄 평 쓰기',
          onTap: openReview,
          excludeSemantics: true,
          child: InkWell(
            onTap: openReview,
            child: hasReview
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    // 큰 여는 따옴표를 본문 첫 줄 앞에 걸어 인용문임을 알린다.
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '한줄 평',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: colors.textMuted,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // 글자 배율을 키워도 따옴표가 잘리지 않도록 칸 폭도
                            // 배율을 따른다.
                            SizedBox(
                              width: MediaQuery.textScalerOf(context).scale(24),
                              child: Text(
                                '\u201C',
                                style: TextStyle(
                                  fontSize: 32,
                                  height: 1.0,
                                  fontWeight: FontWeight.w600,
                                  // 본문보다 앞서 보이지 않게 라이트는 85%,
                                  // 다크는 65%로 낮춘다.
                                  color: colors.accentGraphic.withValues(
                                    alpha:
                                        Theme.of(context).brightness ==
                                            Brightness.dark
                                        ? 0.65
                                        : 0.85,
                                  ),
                                ),
                              ),
                            ),
                            Expanded(
                              child: Text(
                                book.shortReview!,
                                // 전체 내용은 탭하면 열리는 편집 바텀시트에서 볼
                                // 수 있으니, 여기서는 미리보기 높이를 제한해 아래
                                // 항목을 밀어내지 않게 한다.
                                maxLines: 5,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 14,
                                  height: 1.6,
                                  color: colors.textBody,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  )
                // 비어 있을 때는 인용선 없이 다른 빈 값과 같은 한 줄 행으로
                // 둔다(라벨 왼쪽, 브랜드색 안내 오른쪽).
                : ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 44),
                    child: Row(
                      children: [
                        Text(
                          '한줄 평',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: colors.textMuted,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          '쓰기',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: colors.accentForeground,
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ),
      ],
    );
  }
}

/// 별점과 켜진 표시(명작·또 볼래)를 한 줄로 조용히 보여주고, 줄 어디를 눌러도
/// 고치는 시트([showRatingSheet])가 열린다. 별은 읽기 전용 그림이고(고치는 일은
/// 시트에서만), 표시는 켜졌을 때만 오른쪽 끝에 아이콘으로 나타나 이름 글자
/// 없이도 한눈에 "표시된 책"임을 알린다.
///
/// [canRate]가 false(완독 전)면 별이 없어, 켜진 표시 아이콘만 왼쪽에 놓인다.
/// 켜진 표시가 하나도 없으면 호출부가 이 줄 자체를 그리지 않는다.
class RatingMarksRow extends StatelessWidget {
  const RatingMarksRow({
    super.key,
    required this.userBookId,
    required this.book,
    required this.canRate,
  });

  final int userBookId;
  final BookItem book;
  final bool canRate;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final filled = (book.myRating ?? 0).round().clamp(0, 5);
    void open() => showRatingSheet(
      context,
      userBookId: userBookId,
      book: book,
      canRate: canRate,
    );

    final semantics = [
      if (canRate) filled == 0 ? '평점 없음' : '평점 5점 중 $filled점',
      if (book.isMasterpiece) '명작',
      if (book.wantToReread) '또 볼래',
    ];
    return Semantics(
      button: true,
      label: semantics.isEmpty
          ? '평가와 표시, 눌러서 수정'
          : '${semantics.join(', ')}, 눌러서 수정',
      onTap: open,
      excludeSemantics: true,
      child: InkWell(
        onTap: open,
        borderRadius: BorderRadius.circular(8),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(
            children: [
              if (canRate) ...[
                StarRatingDisplay(
                  rating: book.myRating ?? 0,
                  size: 22,
                  spacing: 4,
                  filledColor: colors.accentGraphic,
                  emptyColor: colors.controlInactive,
                ),
                const Spacer(),
              ],
              if (book.isMasterpiece)
                Icon(
                  PhosphorIconsFill.crown,
                  size: 20,
                  color: colors.memoThoughtForeground,
                ),
              if (book.isMasterpiece && book.wantToReread)
                const SizedBox(width: 12),
              if (book.wantToReread)
                Icon(PhosphorIconsFill.repeat, size: 20, color: colors.error),
            ],
          ),
        ),
      ),
    );
  }
}
