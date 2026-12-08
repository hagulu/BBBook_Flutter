import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../bookshelf/models/book_item.dart';
import 'rating_sheet.dart';
import 'star_rating.dart';

/// 내 별점과 켜진 표시(명작·또 볼래)를 한 줄로 조용히 보여주는 요약. 책 기록
/// 상세의 "평가" 구역 안에서 왼쪽부터 놓인다. 누르면 고치는 시트
/// ([showRatingSheet])가 열린다 — 별은 읽기 전용 그림이고 고치는 일은 시트에서만
/// 한다.
///
/// [canRate]가 true(완독 이후)면 별을 보여주되, 아직 별점이 없으면 빈 별 다섯 개
/// 대신 "별점·한줄 평 남기기"라는 안내 글을 둔다(시트에서 함께 쓴다). false(완독 전)면 별 없이 켜진 표시
/// 아이콘만 보인다. 별도 안내 없이 아이콘만으로 "표시된 책"임을 알린다.
class RatingSummary extends StatelessWidget {
  const RatingSummary({
    super.key,
    required this.userBookId,
    required this.book,
    required this.canRate,
    this.showPrompt = true,
  });

  final int userBookId;
  final BookItem book;
  final bool canRate;

  /// 아직 별점이 없을 때 빈 별 대신 "남기기" 안내 글을 둘지. 이미 있는 평가를
  /// 보여주는 자리(읽는 중·읽을 책의 평가 구역)에서는 끈다.
  final bool showPrompt;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    // 원점수가 0보다 크면 평가가 있는 것이다. 서버가 허용하는 0.1~0.4점처럼 0으로
    // 반올림되는 양수도 한 칸으로 보여 "빈 평가"가 되지 않게 한다.
    final raw = book.myRating ?? 0;
    final filled = raw <= 0 ? 0 : raw.round().clamp(1, 5);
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
    // 별점뿐 아니라 한줄 평도 이 시트에서 쓰므로 이름에 함께 담는다.
    final action = canRate ? '눌러서 별점과 한줄 평 편집' : '눌러서 수정';
    final hasMarks = book.isMasterpiece || book.wantToReread;

    return Semantics(
      button: true,
      label: semantics.isEmpty
          ? '평가와 표시, $action'
          : '${semantics.join(', ')}, $action',
      onTap: open,
      excludeSemantics: true,
      child: InkWell(
        onTap: open,
        borderRadius: BorderRadius.circular(8),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (canRate && (filled > 0 || showPrompt))
                filled == 0
                    ? Text(
                        '별점·한줄 평 남기기',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: colors.accentForeground,
                        ),
                      )
                    : StarRatingDisplay(
                        rating: filled.toDouble(),
                        size: 18,
                        spacing: 2,
                        filledColor: colors.accentGraphic,
                        emptyColor: colors.controlInactive,
                      ),
              if (canRate && (filled > 0 || showPrompt) && hasMarks)
                const SizedBox(width: 10),
              if (book.isMasterpiece)
                Icon(
                  PhosphorIconsFill.crown,
                  size: 18,
                  color: AppColors.highlightGold,
                ),
              if (book.isMasterpiece && book.wantToReread)
                const SizedBox(width: 8),
              if (book.wantToReread)
                Icon(PhosphorIconsFill.repeat, size: 18, color: colors.error),
            ],
          ),
        ),
      ),
    );
  }
}

/// 한줄 평 인용. 있을 때만 그린다(없으면 별점 요약을 눌러 여는 시트에서 쓴다).
/// 큰 여는 따옴표를 본문 첫 줄 앞에 걸어 인용문임을 알리고, 전체 내용은 눌러서
/// 여는 시트에서 본다. 누르면 한줄 평 입력에 커서가 놓인 같은 시트가 열린다.
class ReviewQuote extends StatelessWidget {
  const ReviewQuote({super.key, required this.userBookId, required this.book});

  final int userBookId;
  final BookItem book;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final review = book.shortReview;
    if (review == null || review.isEmpty) return const SizedBox.shrink();

    void open() => showRatingSheet(
      context,
      userBookId: userBookId,
      book: book,
      canRate: true,
      focusReview: true,
    );

    return Semantics(
      button: true,
      label: '한줄 평, $review',
      onTap: open,
      excludeSemantics: true,
      child: InkWell(
        onTap: open,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 글자 배율을 키워도 따옴표가 잘리지 않도록 칸 폭도 배율을 따른다.
              SizedBox(
                width: MediaQuery.textScalerOf(context).scale(24),
                child: Text(
                  '“',
                  style: TextStyle(
                    fontSize: 32,
                    height: 1.0,
                    fontWeight: FontWeight.w600,
                    // 본문보다 앞서 보이지 않게 라이트는 85%, 다크는 65%로 낮춘다.
                    color: colors.accentGraphic.withValues(
                      alpha: Theme.of(context).brightness == Brightness.dark
                          ? 0.65
                          : 0.85,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  review,
                  // 미리보기 높이를 제한해 아래 항목을 밀어내지 않는다.
                  maxLines: 3,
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
        ),
      ),
    );
  }
}
