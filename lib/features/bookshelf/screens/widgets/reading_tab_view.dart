import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/author_display.dart';
import '../../../../shared/widgets/app_section.dart';
import '../../../../shared/widgets/app_skeleton.dart';
import '../../../../shared/widgets/category_pill.dart';
import '../../../book_record/models/record_labels.dart';
import '../../../book_record/screens/book_record_screen.dart';
import '../../models/book_item.dart';
import '../../models/book_status.dart';
import '../../providers/bookshelf_providers.dart';
import 'book_cover.dart';
import 'bookshelf_async_body.dart';
import 'bookshelf_refresh_indicator.dart';
import 'recommended_books_section.dart';

/// 읽는 중 탭: READING 책을 카드 없이 행으로 나열한다(표지 · 카테고리 알약 · 제목
/// 한 줄/저자 · 진행률). 행 사이는 가는 선으로만 나눈다.
///
/// PAUSED 상태 책도 함께 조회하되, READING 목록과 섞이지 않도록 구역 제목
/// 아래에 별도로 모아서 보여준다(표지와 진행 바만 낮춰 멈춘 느낌을 준다).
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

/// 표지 높이에 맞춘 오른쪽 열(위: 알약·제목·저자, 아래: 진행률)까지 실제 행과 같은
/// 모양이라 로딩이 끝나도 높이가 변하지 않는다.
class _ReadingRowSkeleton extends StatelessWidget {
  const _ReadingRowSkeleton();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: _rowPadding),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppSkeletonBox(width: _coverWidth, height: _coverHeight, radius: 6),
          SizedBox(width: _coverGap),
          Expanded(
            child: SizedBox(
              height: _coverHeight,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: AppSkeletonBox(
                          width: 64,
                          height: 20,
                          radius: 999,
                        ),
                      ),
                      SizedBox(height: 8),
                      AppSkeletonLine(widthFactor: 0.85, height: 16),
                      SizedBox(height: 4),
                      AppSkeletonLine(widthFactor: 0.4, height: 13),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AppSkeletonLine(widthFactor: 0.25, height: 13),
                      SizedBox(height: 8),
                      AppSkeletonLine(height: 6),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 목록 표지 폭. 높이는 표지 비율(2:3)을 따른다.
const double _coverWidth = 84;
const double _coverHeight = _coverWidth * 1.5;

/// 행의 위·아래 여백과 표지·글 사이 간격. 행 안 간격은 4·8·16dp 단위로 맞춘다
/// (알약↔제목 8, 제목↔저자 4, 위 묶음↔진행률 최소 16, 퍼센트↔바 8).
const double _rowPadding = 20;
const double _coverGap = 18;

/// 읽는 중 한 행: 표지 | (위) 카테고리 알약 · 제목 한 줄 · 저자 / (아래) 진행률.
/// 오른쪽 열은 표지 높이를 최소로 두고 위·아래 묶음을 양 끝에 나눠 놓아, 진행률이
/// 항상 표지 아래끝에 맞는다(정보가 적은 행도 같은 높이·같은 정렬). 글자가 커지면
/// 열과 행이 함께 늘어난다.
///
/// 잠시 멈춤 책은 별도 구역 제목 아래에 모이므로 글자 대비를 그대로 두고, 표지와 진행
/// 바만 한 단계 낮춰 멈춘 느낌을 준다(행 전체를 흐리게 하면 읽기 어렵다).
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
    final category = book.category;
    final paused = book.status == BookStatus.paused;
    void open() => Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => BookRecordScreen(userBookId: book.userBookId),
      ),
    );

    // 흰 표지가 배경에 묻히지 않도록 가는 윤곽선을 위에 덧그린다.
    final cover = Container(
      width: _coverWidth,
      // 목록에서 표지가 살짝 떠 보이도록 아주 옅은 그림자만 둔다.
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        boxShadow: [
          BoxShadow(
            color: colors.shadowSoft,
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: colors.border),
      ),
      child: BookCover(
        imageUrl: book.coverImageUrl,
        title: book.title,
        borderRadius: 6,
      ),
    );

    return Semantics(
      button: true,
      label: _semanticsLabel(book, author),
      onTap: open,
      excludeSemantics: true,
      child: InkWell(
        onTap: open,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: _rowPadding),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              paused ? Opacity(opacity: 0.6, child: cover) : cover,
              const SizedBox(width: _coverGap),
              Expanded(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: _coverHeight),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (category != null) ...[
                            // 책 기록 상세 헤더와 같은 알약.
                            CategoryPill(label: category, color: categoryColor),
                            const SizedBox(height: 8),
                          ],
                          Text(
                            book.title,
                            maxLines: 1,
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
                        ],
                      ),
                      // 위 묶음과 최소 16dp를 띄운다. 기본 글자 크기에서는 위 묶음(알약 약 20
                      // + 8 + 제목 21 + 4 + 저자 17)과 진행률(16 + 8 + 6)과 이 간격이
                      // 표지 높이(126dp) 안에 여유 있게 들어온다.
                      if (book.progressRatio != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 16),
                          child: _ProgressBlock(book: book, paused: paused),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _semanticsLabel(BookItem book, String? author) {
    final ratio = book.progressRatio;
    final parts = [
      book.title,
      ?author,
      ?book.category,
      if (book.status == BookStatus.paused) BookStatus.paused.label,
      if (ratio != null) '진행률 ${(ratio * 100).round()}퍼센트',
      if (!book.isAudioBook && book.effectiveTotalPages != null)
        '${book.effectiveTotalPages}쪽 중 ${book.currentPage}쪽',
    ];
    return parts.join(', ');
  }
}

/// 진행률: 윗줄에 퍼센트(왼쪽)와 쪽수(오른쪽), 아래에 5dp 바. 책 기록 상세의
/// 진행률 블록과 같은 모양이다(표시 전용). [paused]면 퍼센트와 바를 중립색으로 낮춘다.
class _ProgressBlock extends StatelessWidget {
  const _ProgressBlock({required this.book, required this.paused});

  final BookItem book;
  final bool paused;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final ratio = book.progressRatio!;
    final totalPages = book.effectiveTotalPages;
    // 오디오북은 쪽수 없이 퍼센트만 보여준다.
    final pages = !book.isAudioBook && totalPages != null
        ? '${book.currentPage} / $totalPages쪽'
        : null;
    final fill = paused ? colors.controlInactive : colors.progressFill;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          // 쪽수가 줄어들어도(FittedBox) 퍼센트와 어긋나지 않게 기준선 대신 가운데로 맞춘다.
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Text(
              '${(ratio * 100).round()}%',
              style: TextStyle(
                fontSize: 13,
                height: 1.2,
                fontWeight: FontWeight.w700,
                color: paused ? colors.textMuted : colors.progressFill,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            if (pages != null) ...[
              const SizedBox(width: 8),
              // 글자가 커져 퍼센트와 쪽수가 한 줄에 안 들어가면 쪽수를 줄여 맞춘다(넘치지
              // 않게).
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      pages,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.2,
                        color: colors.textMuted,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: ratio,
            minHeight: 6,
            backgroundColor: colors.border,
            valueColor: AlwaysStoppedAnimation(fill),
          ),
        ),
      ],
    );
  }
}
