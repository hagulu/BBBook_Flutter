import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../book_record/models/record_labels.dart';
import '../../../bookshelf/models/book_item.dart';
import '../../../bookshelf/models/book_status.dart';

/// 통합 검색 책 행의 아래 줄 맨 앞에 붙는 상태별 정보(`BookListRow.meta`).
///
/// - 읽는 중·잠시 멈춤·읽기 중단: 진행률(쪽수를 알면 `120 / 320쪽`도)
/// - 완독: 내 별점과 완독일
/// - 읽을 책: 따로 없음
///
/// [showStatus]면 맨 앞에 독서 상태 이름을 브랜드색으로 붙인다(여러 상태가
/// 섞이는 검색 결과용, 상태 구역 아래에서는 끈다). 보여줄 내용이 없으면 null.
Widget? buildBookStatusMeta(
  BuildContext context,
  BookItem book, {
  required bool showStatus,
}) {
  final colors = AppColors.of(context);
  final parts = <InlineSpan>[
    if (showStatus)
      TextSpan(
        text: book.status.label,
        style: TextStyle(
          fontWeight: FontWeight.w700,
          color: colors.accentForeground,
        ),
      ),
    ..._detailSpans(context, book),
  ];
  if (parts.isEmpty) return null;
  return Text.rich(
    TextSpan(
      children: [
        for (var i = 0; i < parts.length; i++) ...[
          if (i > 0) const TextSpan(text: ' · '),
          parts[i],
        ],
      ],
    ),
    maxLines: 1,
    style: TextStyle(
      fontSize: 12,
      color: colors.textMuted,
      fontFeatures: const [FontFeature.tabularFigures()],
    ),
  );
}

List<InlineSpan> _detailSpans(BuildContext context, BookItem book) {
  switch (book.status) {
    case BookStatus.wantToRead:
      return const [];
    case BookStatus.reading:
    case BookStatus.paused:
    case BookStatus.stopped:
      final ratio = book.progressRatio;
      if (ratio == null) return const [];
      final totalPages = book.effectiveTotalPages;
      return [
        TextSpan(
          text:
              '${(ratio * 100).round()}%'
              '${!book.isAudioBook && totalPages != null ? ' (${book.currentPage} / $totalPages쪽)' : ''}',
        ),
      ];
    case BookStatus.finished:
      final rating = book.myRating;
      final finishedAt = book.finishedAt?.toLocal();
      return [
        if (rating != null)
          TextSpan(
            children: [
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Icon(
                  PhosphorIconsFill.star,
                  size: 12,
                  // 완독 목록 별점과 같은 "내 평점" 색.
                  color: AppColors.of(context).accentGraphic,
                ),
              ),
              TextSpan(text: ' ${_formatRating(rating)}'),
            ],
          ),
        if (finishedAt != null)
          TextSpan(
            text:
                '${finishedAt.year}.${_twoDigits(finishedAt.month)}.'
                '${_twoDigits(finishedAt.day)} 완독',
          ),
      ];
  }
}

String _formatRating(double rating) => rating == rating.roundToDouble()
    ? rating.toStringAsFixed(0)
    : rating.toStringAsFixed(1);

String _twoDigits(int value) => value.toString().padLeft(2, '0');
