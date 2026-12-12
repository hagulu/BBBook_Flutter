import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/app_bar_title.dart';
import '../../../shared/widgets/app_section.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../../shared/widgets/app_state_view.dart';
import '../../../shared/widgets/community_content.dart';
import '../../../shared/widgets/record_dialog_shell.dart';
import '../../auth/providers/auth_access_providers.dart';
import '../../book_note/screens/widgets/book_note_list_sheet.dart';
import '../../book_record/models/record_labels.dart';
import '../../book_record/screens/book_record_screen.dart';
import '../../book_reflection/screens/book_reflection_detail_screen.dart';
import '../../bookshelf/models/book_item.dart';
import '../../bookshelf/providers/bookshelf_providers.dart';
import '../../bookshelf/screens/widgets/book_list_row.dart';
import '../models/unified_search.dart';
import '../providers/unified_search_providers.dart';
import '../services/unified_search_service.dart';
import 'widgets/record_search_result_card.dart';
import 'widgets/search_filter_panel.dart';

/// 통합 검색: 책장 상단 검색 버튼으로 들어와, 내 책장의 모든 책과 내가 쓴
/// 노트 메모·독후감을 한곳에서 찾는다(이 기기 로컬 데이터만, 외부 도서 검색
/// 없음). 완독 탭에 있던 검색·필터·"기록 포함" 토글을 옮겨 왔다.
///
/// - 검색어가 없으면 필터에 맞는 전체 책을 독서 상태 구역으로 나눠 보여준다.
/// - 검색어가 있으면 제목·작가·출판사로 책을 찾고, "노트·독후감 포함"을 켜면
///   메모·독후감도 찾는다. 결과는 책/노트/독후감 유형을 골라 하나씩 본다
///   (서로 섞지 않는다).
/// - 검색은 입력할 때마다 짧은 디바운스 후 로컬 DB를 바로 재조회한다(버튼 없음).
class UnifiedSearchScreen extends ConsumerStatefulWidget {
  const UnifiedSearchScreen({super.key});

  @override
  ConsumerState<UnifiedSearchScreen> createState() =>
      _UnifiedSearchScreenState();
}

class _UnifiedSearchScreenState extends ConsumerState<UnifiedSearchScreen> {
  final _searchController = TextEditingController();
  final _scrollController = ScrollController();
  Timer? _searchDebounce;
  UnifiedSearchResultType _resultType = UnifiedSearchResultType.book;

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  UnifiedSearchQueryNotifier get _queryNotifier =>
      ref.read(unifiedSearchQueryProvider.notifier);

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 300), () {
      _queryNotifier.setKeyword(value.trim());
      _resetScroll();
    });
  }

  void _clearSearch() {
    _searchDebounce?.cancel();
    _searchController.clear();
    _queryNotifier.setKeyword('');
    _resetScroll();
  }

  void _toggleIncludeRecords() {
    final includeRecords = ref.read(unifiedSearchQueryProvider).includeRecords;
    _queryNotifier.setIncludeRecords(!includeRecords);
    _resetScroll();
  }

  void _selectResultType(UnifiedSearchResultType type) {
    if (type == _resultType) return;
    setState(() => _resultType = type);
    _resetScroll();
  }

  /// 칩 토글은 즉시 반영되므로 별도 확인 버튼은 없다. "초기화"는 제목줄
  /// 오른쪽에 둔다(검색어는 필터 기준이 아니므로 건드리지 않는다).
  Future<void> _openFilterSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => RecordDialogShell(
        title: '필터',
        titleTrailing: SearchFilterResetButton(onReset: _resetScroll),
        content: const SearchFilterPanel(),
      ),
    );
    _resetScroll();
  }

  /// 결과 집합이 바뀌면 스크롤 위치가 새 목록 범위를 벗어난 채 남지 않도록
  /// 맨 위로 되돌린다.
  void _resetScroll() {
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
  }

  /// 메모 로컬 편집은 동기화 버전을 올리지 않으므로, 상세에서 돌아온
  /// 시점에 메모·독후감까지 찾는 검색 결과를 직접 다시 조회한다.
  void _refreshRecordSearch() {
    if (!mounted) return;
    if (ref.read(unifiedSearchQueryProvider).searchesRecords) {
      ref.invalidate(unifiedSearchResultProvider);
    }
  }

  Future<void> _openBook(BookItem book) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => BookRecordScreen(userBookId: book.userBookId),
      ),
    );
    _refreshRecordSearch();
  }

  Future<void> _openMemo(MemoSearchHit hit) async {
    final ownerUserId = ref.read(recordOwnerIdProvider);
    if (ownerUserId == null) return;
    await openBookNote(
      context,
      ref,
      ownerUserId: ownerUserId,
      userBookId: hit.book.userBookId,
      bookTitle: hit.book.title,
      noteId: hit.note.id,
      focusMemoId: hit.memo.id,
    );
    _refreshRecordSearch();
  }

  Future<void> _openReflection(ReflectionSearchHit hit) async {
    final ownerUserId = ref.read(recordOwnerIdProvider);
    if (ownerUserId == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => BookReflectionDetailScreen(
          ownerUserId: ownerUserId,
          userBookId: hit.book.userBookId,
          bookTitle: hit.book.title,
          reflectionId: hit.reflection.id,
        ),
      ),
    );
    _refreshRecordSearch();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final query = ref.watch(unifiedSearchQueryProvider);
    final asyncResult = ref.watch(unifiedSearchResultProvider);
    // 새 조건으로 다시 찾는 동안에는 이전 결과를 잠깐 그대로 두지만(입력마다
    // 목록이 깜빡이지 않게), 다시 찾기가 실패하면 이전 결과를 지금 조건의
    // 결과처럼 보여주지 않고 오류를 보여준다.
    final result = asyncResult.hasError && !asyncResult.isLoading
        ? null
        : asyncResult.valueOrNull;
    // 노트·독후감까지 찾지 않으면 결과 유형은 책뿐이다. 고른 유형의 결과가
    // 0개라 선택지에서 사라졌으면 결과가 있는 첫 유형을 보여준다(고른 값은
    // 그대로 둬, 다음 검색에서 결과가 생기면 다시 그 유형으로 돌아간다).
    final resultType = !query.searchesRecords
        ? UnifiedSearchResultType.book
        : result == null || result.countOf(_resultType) > 0
        ? _resultType
        : UnifiedSearchResultType.values.firstWhere(
            (type) => result.countOf(type) > 0,
            orElse: () => _resultType,
          );

    return Scaffold(
      appBar: AppBar(
        title: const AppBarTitle('검색'),
        backgroundColor: colors.pageBackground,
        foregroundColor: colors.textStrong,
        elevation: 0,
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _SearchField(
              controller: _searchController,
              includeRecords: query.includeRecords,
              onChanged: _onSearchChanged,
              onClear: _clearSearch,
            ),
            const SizedBox(height: 8),
            _SearchControls(
              includeRecords: query.includeRecords,
              onToggleIncludeRecords: _toggleIncludeRecords,
              filterActiveCount: query.filter.activeCount,
              onOpenFilter: _openFilterSheet,
            ),
            if (query.searchesRecords && result != null)
              _ResultTypeSelector(
                selected: resultType,
                result: result,
                onSelected: _selectResultType,
              ),
            Expanded(child: _buildBody(query, asyncResult, result, resultType)),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(
    UnifiedSearchQuery query,
    AsyncValue<UnifiedSearchResult> asyncResult,
    UnifiedSearchResult? result,
    UnifiedSearchResultType resultType,
  ) {
    if (result == null) {
      if (asyncResult.hasError) {
        return AppStateScroll(
          child: AppStateView.error(
            error: asyncResult.error,
            title: '검색하지 못했습니다.',
            onRetry: () => ref.invalidate(unifiedSearchResultProvider),
          ),
        );
      }
      return const AppSkeletonBody(
        padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: AppSkeletonBookRows(count: 6, coverWidth: bookListThumbWidth),
      );
    }

    final bottomPadding = MediaQuery.paddingOf(context).bottom + 24;
    if (!query.hasKeyword) {
      if (result.books.isEmpty) return _emptyBooks(query);
      return _StatusSectionList(
        controller: _scrollController,
        sections: UnifiedSearchService.groupByStatus(result.books),
        bottomPadding: bottomPadding,
        onOpen: _openBook,
      );
    }

    switch (resultType) {
      case UnifiedSearchResultType.book:
        if (result.books.isEmpty) return _emptyResults(query, resultType);
        return ListView.builder(
          controller: _scrollController,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.fromLTRB(16, 4, 16, bottomPadding),
          itemCount: result.books.length,
          itemBuilder: (context, index) {
            final book = result.books[index];
            return _SearchBookRow(
              book: book,
              query: query.keyword,
              showStatus: true,
              showDivider: index != result.books.length - 1,
              onTap: () => _openBook(book),
            );
          },
        );
      case UnifiedSearchResultType.note:
        if (result.memos.isEmpty) return _emptyResults(query, resultType);
        return ListView.separated(
          controller: _scrollController,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.fromLTRB(24, 0, 24, bottomPadding),
          itemCount: result.memos.length,
          separatorBuilder: (_, _) => const CommunityContentDivider(),
          itemBuilder: (context, index) {
            final hit = result.memos[index];
            return MemoSearchResultCard(
              key: ValueKey(hit.memo.id),
              hit: hit,
              query: query.keyword,
              onTap: () => _openMemo(hit),
            );
          },
        );
      case UnifiedSearchResultType.reflection:
        if (result.reflections.isEmpty) return _emptyResults(query, resultType);
        return ListView.separated(
          controller: _scrollController,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.fromLTRB(24, 0, 24, bottomPadding),
          itemCount: result.reflections.length,
          separatorBuilder: (_, _) => const CommunityContentDivider(),
          itemBuilder: (context, index) {
            final hit = result.reflections[index];
            return ReflectionSearchResultCard(
              key: ValueKey(hit.reflection.id),
              hit: hit,
              query: query.keyword,
              onTap: () => _openReflection(hit),
            );
          },
        );
    }
  }

  Widget _emptyBooks(UnifiedSearchQuery query) {
    return AppStateScroll(
      controller: _scrollController,
      child: query.filter.isEmpty
          ? const AppStateView.empty(
              title: '책장에 담은 책이 없어요',
              description: '책장에 책을 담으면 여기에서 찾을 수 있어요.',
            )
          : AppStateView.empty(
              title: '조건에 맞는 책이 없어요',
              description: '필터를 바꾸면 다른 책이 보일 수 있어요.',
              actionLabel: '필터 초기화',
              onAction: _queryNotifier.resetFilter,
            ),
    );
  }

  Widget _emptyResults(UnifiedSearchQuery query, UnifiedSearchResultType type) {
    return AppStateScroll(
      controller: _scrollController,
      child: AppStateView.empty(
        title: '${type.label} 검색 결과가 없어요',
        description: query.filter.isEmpty
            ? '다른 검색어로 찾아보세요.'
            : '검색어나 필터를 바꾸면 다른 결과가 보일 수 있어요.',
        actionLabel: query.filter.isEmpty ? null : '필터 초기화',
        onAction: query.filter.isEmpty ? null : _queryNotifier.resetFilter,
      ),
    );
  }
}

/// 검색창(완독 탭에 있던 검색창과 같은 모양). 처음 들어왔을 때 전체 목록을
/// 둘러볼 수 있도록 키보드는 바로 띄우지 않는다.
class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.includeRecords,
    required this.onChanged,
    required this.onClear,
  });

  final TextEditingController controller;
  final bool includeRecords;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      // 지우기 버튼은 입력이 있을 때만 suffixIcon으로 둔다 — 빈 상태에서도
      // 자리를 잡아 두면 힌트가 그만큼 좁아져 좁은 화면에서 잘린다.
      child: ValueListenableBuilder<TextEditingValue>(
        valueListenable: controller,
        builder: (context, value, _) => TextField(
          controller: controller,
          onChanged: onChanged,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            isDense: true,
            hintText: includeRecords
                ? '제목, 작가, 출판사, 메모, 독후감'
                : '책 제목, 작가, 출판사 검색',
            filled: true,
            fillColor: colors.surfaceSubtle,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 12,
            ),
            prefixIcon: Icon(
              PhosphorIconsRegular.magnifyingGlass,
              size: 20,
              color: colors.textMuted,
            ),
            suffixIcon: value.text.isEmpty
                ? null
                : IconButton(
                    tooltip: '검색어 지우기',
                    icon: Icon(
                      PhosphorIconsRegular.x,
                      size: 18,
                      color: colors.textMuted,
                    ),
                    onPressed: onClear,
                  ),
          ),
        ),
      ),
    );
  }
}

/// 검색 범위 토글("노트·독후감 포함")과 필터 버튼 줄. 완독 탭에 있던
/// "기록 포함" 토글·필터 버튼과 같은 모양·동작이다.
class _SearchControls extends StatelessWidget {
  const _SearchControls({
    required this.includeRecords,
    required this.onToggleIncludeRecords,
    required this.filterActiveCount,
    required this.onOpenFilter,
  });

  final bool includeRecords;
  final VoidCallback onToggleIncludeRecords;
  final int filterActiveCount;
  final VoidCallback onOpenFilter;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final recordsToggleColor = includeRecords
        ? colors.textStrong
        : colors.textMuted.withValues(alpha: 0.65);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          FilterChip(
            selected: includeRecords,
            onSelected: (_) => onToggleIncludeRecords(),
            showCheckmark: false,
            tooltip: '검색어를 노트 메모와 독후감에서도 찾아요',
            label: const Text('노트·독후감 포함'),
            labelStyle: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: recordsToggleColor,
            ),
            backgroundColor: colors.surfaceSubtle.withValues(alpha: 0.4),
            selectedColor: colors.accentFill,
            shape: const StadiumBorder(),
            side: BorderSide(
              color: includeRecords
                  ? colors.accentForeground.withValues(alpha: 0.4)
                  : colors.border.withValues(alpha: 0.45),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 6),
            visualDensity: VisualDensity.standard,
            materialTapTargetSize: MaterialTapTargetSize.padded,
          ),
          TextButton.icon(
            style: TextButton.styleFrom(
              minimumSize: const Size(0, 32),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              foregroundColor: colors.textStrong,
            ),
            onPressed: onOpenFilter,
            icon: Icon(
              filterActiveCount > 0
                  ? PhosphorIconsFill.funnel
                  : PhosphorIconsRegular.funnel,
              size: 16,
              color: colors.textStrong,
            ),
            label: Text(
              filterActiveCount > 0 ? '필터 $filterActiveCount' : '필터',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: colors.textStrong,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 검색 결과 유형 선택(책 · 노트 · 독후감, 유형별 개수). 노트·독후감까지
/// 찾을 때만 보인다. 필터 시트의 선택 알약과 같은 모양이다. 결과가 0개인
/// 유형은 알약을 숨기고, 모든 유형이 0개면 줄 자체를 그리지 않는다.
class _ResultTypeSelector extends StatelessWidget {
  const _ResultTypeSelector({
    required this.selected,
    required this.result,
    required this.onSelected,
  });

  final UnifiedSearchResultType selected;
  final UnifiedSearchResult result;
  final ValueChanged<UnifiedSearchResultType> onSelected;

  @override
  Widget build(BuildContext context) {
    final types = [
      for (final type in UnifiedSearchResultType.values)
        if (result.countOf(type) > 0) type,
    ];
    if (types.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final type in types)
            SearchFilterChip(
              label: '${type.label} ${result.countOf(type)}',
              selected: type == selected,
              onTap: () => onSelected(type),
            ),
        ],
      ),
    );
  }
}

/// 최초 진입(검색어 없음): 독서 상태 구역마다 제목 줄 + 책 목록.
class _StatusSectionList extends StatelessWidget {
  const _StatusSectionList({
    required this.controller,
    required this.sections,
    required this.bottomPadding,
    required this.onOpen,
  });

  final ScrollController controller;
  final List<BookStatusSection> sections;
  final double bottomPadding;
  final ValueChanged<BookItem> onOpen;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return CustomScrollView(
      controller: controller,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        for (final section in sections)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            sliver: SliverMainAxisGroup(
              slivers: [
                SliverToBoxAdapter(
                  child: AppSectionHeading(
                    title: section.status.label,
                    trailing: Text(
                      '${section.books.length}권',
                      style: TextStyle(fontSize: 12, color: colors.textMuted),
                    ),
                  ),
                ),
                SliverList.builder(
                  itemCount: section.books.length,
                  itemBuilder: (context, index) {
                    final book = section.books[index];
                    return _SearchBookRow(
                      book: book,
                      query: '',
                      showStatus: false,
                      showDivider: index != section.books.length - 1,
                      onTap: () => onOpen(book),
                    );
                  },
                ),
              ],
            ),
          ),
        SliverToBoxAdapter(child: SizedBox(height: bottomPadding)),
      ],
    );
  }
}

/// 통합 검색의 책 한 줄: 완독 리스트 행과 같은 모양(내 별점·카테고리·태그)에,
/// 여러 상태가 섞이는 검색어 결과에서만 독서 상태 이름을 앞에 붙인다.
class _SearchBookRow extends ConsumerWidget {
  const _SearchBookRow({
    required this.book,
    required this.query,
    required this.showStatus,
    required this.showDivider,
    required this.onTap,
  });

  final BookItem book;
  final String query;
  final bool showStatus;
  final bool showDivider;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // BookItem.category는 이름 문자열이라(id 아님) 색은 마스터 목록에서
    // 이름으로 매핑한다(완독 탭과 같은 방식).
    Color? categoryColor;
    final category = book.category;
    if (category != null) {
      for (final item
          in ref.watch(bookCategoriesProvider).valueOrNull ?? const []) {
        if (item.name == category) {
          categoryColor = item.color;
          break;
        }
      }
    }
    return BookListRow(
      book: book,
      onTap: onTap,
      categoryColor: categoryColor,
      showDivider: showDivider,
      highlightQuery: query,
      meta: showStatus
          ? Text(
              book.status.label,
              maxLines: 1,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppColors.of(context).accentForeground,
              ),
            )
          : null,
    );
  }
}
