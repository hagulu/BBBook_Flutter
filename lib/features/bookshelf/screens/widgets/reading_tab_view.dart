import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/author_display.dart';
import '../../../../shared/widgets/app_section.dart';
import '../../../../shared/widgets/app_skeleton.dart';
import '../../../book_record/models/record_labels.dart';
import '../../../book_record/screens/book_record_screen.dart';
import '../../models/book_item.dart';
import '../../models/book_status.dart';
import '../../providers/bookshelf_providers.dart';
import 'book_cover.dart';
import 'bookshelf_async_body.dart';
import 'bookshelf_refresh_indicator.dart';
import 'recommended_books_section.dart';

/// 읽는 중 탭: READING 책을 카드 없이 행으로 나열한다(표지 · 제목/저자 ·
/// 진행률). 행 사이는 가는 선으로만 나눈다.
///
/// PAUSED 상태 책도 함께 조회하되, READING 목록과 섞이지 않도록 구역 제목
/// 아래에 별도로 모아서 보여준다(흐리게(dimmed) 표시는 유지).
class ReadingTabView extends ConsumerWidget {
  const ReadingTabView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final books = ref.watch(readingTabProvider);
    return BookshelfRefreshIndicator(
      recommendationStatus: BookStatus.reading,
      child: BookshelfAsyncBody<BookItem>(
        value: books,
        emptyText: '읽는 중인 책이 없습니다.',
        onRetry: () => ref.invalidate(readingTabProvider),
        loadingBuilder: (context) => const _ReadingTabSkeleton(),
        emptyBuilder: (context) => const RecommendedBooksSection(
          status: BookStatus.reading,
          emptyText: '읽는 중인 책이 없습니다.',
        ),
        builder: (context, items) {
          final readingItems = [
            for (final item in items)
              if (item.status != BookStatus.paused) item,
          ];
          final pausedItems = [
            for (final item in items)
              if (item.status == BookStatus.paused) item,
          ];
          // 읽는 중 목록 + (있으면) 구역 제목 1개 + 잠시 멈춤 목록.
          final entries = <_ListEntry>[
            for (final item in readingItems) _BookEntry(item),
            if (pausedItems.isNotEmpty) _PausedHeadingEntry(pausedItems.length),
            for (final item in pausedItems) _BookEntry(item),
          ];

          return ListView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              20,
              4,
              20,
              bookshelfBottomContentPadding(context),
            ),
            itemCount: entries.length,
            itemBuilder: (context, index) {
              switch (entries[index]) {
                case _PausedHeadingEntry(:final count):
                  return Padding(
                    padding: EdgeInsets.only(top: index == 0 ? 0 : 28),
                    child: AppSectionHeading(
                      title: '${BookStatus.paused.label} $count',
                    ),
                  );
                case _BookEntry(:final book):
                  // 구역 제목 바로 아래 첫 행에는 선을 두지 않는다(제목의 선이
                  // 이미 구역을 나눈다).
                  final showDivider =
                      index > 0 && entries[index - 1] is _BookEntry;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (showDivider) const AppRowDivider(),
                      _ReadingBookRow(book: book),
                    ],
                  );
              }
            },
          );
        },
      ),
    );
  }
}

sealed class _ListEntry {
  const _ListEntry();
}

class _BookEntry extends _ListEntry {
  const _BookEntry(this.book);

  final BookItem book;
}

class _PausedHeadingEntry extends _ListEntry {
  const _PausedHeadingEntry(this.count);

  final int count;
}

/// 읽는 중 행 목록([_ReadingBookRow])과 같은 모양의 Skeleton.
class _ReadingTabSkeleton extends StatelessWidget {
  const _ReadingTabSkeleton();

  @override
  Widget build(BuildContext context) {
    return const AppSkeletonBody(
      refreshable: true,
      padding: EdgeInsets.fromLTRB(20, 4, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ReadingRowSkeleton(),
          AppRowDivider(),
          _ReadingRowSkeleton(),
        ],
      ),
    );
  }
}

class _ReadingRowSkeleton extends StatelessWidget {
  const _ReadingRowSkeleton();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppSkeletonBox(
            width: _coverWidth,
            height: _coverWidth * 1.5,
            radius: 5,
          ),
          SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppSkeletonLine(widthFactor: 0.3, height: 11),
                SizedBox(height: 10),
                AppSkeletonLine(height: 16),
                SizedBox(height: 6),
                AppSkeletonLine(widthFactor: 0.5, height: 16),
                SizedBox(height: 8),
                AppSkeletonLine(widthFactor: 0.35, height: 12),
                SizedBox(height: 18),
                AppSkeletonLine(widthFactor: 0.25, height: 12),
                SizedBox(height: 8),
                AppSkeletonLine(height: 4),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 목록 표지 폭. 높이는 표지 비율(2:3)을 따른다.
const double _coverWidth = 72;

class _ReadingBookRow extends ConsumerWidget {
  const _ReadingBookRow({required this.book});

  final BookItem book;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = AppColors.of(context);
    // 색을 맞출 카테고리가 애초에 없는 책이면 카테고리 목록 provider를
    // 구독하지 않는다(불필요한 리빌드/조회 방지).
    Color? categoryColor;
    if (book.displayCategoryId != null) {
      final categories = ref.watch(bookCategoriesProvider).valueOrNull;
      if (categories != null) {
        for (final category in categories) {
          if (category.id == book.displayCategoryId) {
            categoryColor = category.color;
            break;
          }
        }
      }
    }

    final author = book.author.displayedAuthorOrNull;
    final elapsedDays = _elapsedDays(book.startedAt);
    void open() => Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => BookRecordScreen(userBookId: book.userBookId),
      ),
    );

    final row = Semantics(
      button: true,
      label: _semanticsLabel(book, author, elapsedDays),
      onTap: open,
      excludeSemantics: true,
      child: InkWell(
        onTap: open,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 흰 표지가 배경에 묻히지 않도록 가는 윤곽선을 위에 덧그린다.
              Container(
                width: _coverWidth,
                foregroundDecoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(color: colors.border),
                ),
                child: BookCover(
                  imageUrl: book.coverImageUrl,
                  title: book.title,
                  borderRadius: 5,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (book.category != null || elapsedDays != null) ...[
                      _MetaLine(
                        category: book.category,
                        categoryColor: categoryColor,
                        elapsedDays: elapsedDays,
                      ),
                      const SizedBox(height: 6),
                    ],
                    Text(
                      book.title,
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
                      const SizedBox(height: 3),
                      Text(
                        author,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: colors.textMuted,
                        ),
                      ),
                    ],
                    if (book.progressRatio != null) ...[
                      const SizedBox(height: 14),
                      _ProgressBlock(book: book),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (book.status == BookStatus.paused) {
      return Opacity(opacity: 0.5, child: row);
    }
    return row;
  }

  static String _semanticsLabel(BookItem book, String? author, int? days) {
    final ratio = book.progressRatio;
    final parts = [
      book.title,
      ?author,
      ?book.category,
      if (book.status == BookStatus.paused) BookStatus.paused.label,
      if (ratio != null) '진행률 ${(ratio * 100).round()}퍼센트',
      if (!book.isAudioBook && book.effectiveTotalPages != null)
        '${book.effectiveTotalPages}쪽 중 ${book.currentPage}쪽',
      if (days != null) '독서 $days일째',
    ];
    return parts.join(', ');
  }
}

/// 제목 위의 작은 한 줄: 카테고리색 점 + 카테고리 이름 · 독서 일수.
/// 알약 대신 글자로만 말해 행이 가볍게 읽히게 한다.
class _MetaLine extends StatelessWidget {
  const _MetaLine({
    required this.category,
    required this.categoryColor,
    required this.elapsedDays,
  });

  final String? category;
  final Color? categoryColor;
  final int? elapsedDays;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final style = TextStyle(
      fontSize: 11.5,
      fontWeight: FontWeight.w600,
      color: colors.textMuted,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final categoryName = category;
    return Row(
      children: [
        if (categoryName != null) ...[
          DecoratedBox(
            decoration: BoxDecoration(
              color: categoryColor ?? colors.controlInactive,
              shape: BoxShape.circle,
            ),
            child: const SizedBox.square(dimension: 7),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              categoryName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
          ),
        ],
        if (categoryName != null && elapsedDays != null)
          Text('  ·  ', style: style),
        if (elapsedDays != null) Text('$elapsedDays일째', style: style),
      ],
    );
  }
}

/// 진행률: 윗줄에 퍼센트(왼쪽)와 쪽수(오른쪽), 아래에 가는 바. 책 기록 상세의
/// 진행률 블록과 같은 모양이다(표시 전용).
class _ProgressBlock extends StatelessWidget {
  const _ProgressBlock({required this.book});

  final BookItem book;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final ratio = book.progressRatio!;
    final totalPages = book.effectiveTotalPages;
    // 오디오북은 쪽수 없이 퍼센트만 보여준다.
    final pages = !book.isAudioBook && totalPages != null
        ? '${book.currentPage} / $totalPages쪽'
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              '${(ratio * 100).round()}%',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: colors.progressFill,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            if (pages != null) ...[
              const Spacer(),
              Text(
                pages,
                style: TextStyle(
                  fontSize: 12,
                  color: colors.textMuted,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: ratio,
            minHeight: 4,
            backgroundColor: colors.border,
            valueColor: AlwaysStoppedAnimation(colors.progressFill),
          ),
        ),
      ],
    );
  }
}

int? _elapsedDays(DateTime? startedAt) {
  if (startedAt == null) return null;
  final today = DateTime.now();
  final start = DateTime(startedAt.year, startedAt.month, startedAt.day);
  final now = DateTime(today.year, today.month, today.day);
  return now.difference(start).inDays + 1;
}
