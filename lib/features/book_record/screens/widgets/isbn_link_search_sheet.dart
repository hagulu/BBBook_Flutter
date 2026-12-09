import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../../core/network/api_exception.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../shared/widgets/app_loading.dart';
import '../../../../shared/widgets/app_section.dart';
import '../../../../shared/widgets/app_skeleton.dart';
import '../../../../shared/widgets/app_snackbar.dart';
import '../../../../shared/widgets/record_dialog_shell.dart';
import '../../../book_search/models/book_search_item.dart';
import '../../../book_search/providers/book_search_providers.dart';
import '../../../book_search/screens/widgets/search_result_row.dart';
import '../../../bookshelf/providers/bookshelf_providers.dart';
import '../../providers/book_record_providers.dart';
import 'bulk_link_progress_bar.dart';
import 'pill_option.dart';

/// [showIsbnLinkSearchSheet] 결과 종류. [picked]만 [isbn]이 채워진다.
/// [savedDirectly]는 "즉시 저장"이 켜진 상태에서 고른 뒤 이 시트가 연결
/// PATCH 응답까지 기다려 스스로 반영을 끝냈다는 뜻이다 — 호출부는 책 정보
/// 수정 시트를 열 필요 없이 그냥 다음으로 넘어가면 된다.
enum IsbnSearchAction { picked, skip, stop, savedDirectly }

/// [showIsbnLinkSearchSheet]의 결과. 바텀시트를 바깥 탭/뒤로가기로 그냥
/// 닫으면(취소) 이 타입 자체가 아니라 `null`이 반환된다 — [skip]/[stop]은
/// 일괄 연결 흐름에서 진행/중단 버튼을 명시적으로 눌렀을 때만 나온다.
class IsbnSearchResult {
  const IsbnSearchResult.picked(this.isbn) : action = IsbnSearchAction.picked;
  const IsbnSearchResult.skip() : isbn = null, action = IsbnSearchAction.skip;
  const IsbnSearchResult.stop() : isbn = null, action = IsbnSearchAction.stop;
  const IsbnSearchResult.savedDirectly()
    : isbn = null,
      action = IsbnSearchAction.savedDirectly;

  final String? isbn;
  final IsbnSearchAction action;
}

/// "책 정보 수정 > ISBN > 변경"(및 미연결 책의 최초 연결) 전용 검색·선택
/// 바텀시트. `BookSearchScreen`은 결과를 탭하면 책 상세로 이동하지만, 이
/// 시트는 탭한 책의 ISBN을 바로 `Navigator.pop`으로 돌려주고 닫힌다.
///
/// [bulkProgress]가 non-null이면(완독 목록의 ISBN 일괄 연결 흐름 —
/// `bulk_isbn_link_banner.dart`) 진행 상황과 "건너뛰기"/"중단" 버튼, "즉시
/// 저장"·"목록에서 제외" 토글을 함께 보여준다. [immediateSave]가 켜져
/// 있으면 [userBookId]로 연결 PATCH 응답까지 기다린 뒤에만(로딩 표시)
/// 닫힌다 — 다음 책으로 넘어가기 전에 이 책이 실제로 저장됐다는 걸
/// 보장한다. [excludeFromList]가 켜진 채로 "건너뛰기"를 누르면 이 책을
/// 로컬에 기록해 다음부터 완독 목록의 "ISBN 미연결" 배너/일괄 연결 흐름에
/// 아예 나오지 않게 한다.
///
/// `bookSearchControllerProvider`(패밀리가 아닌 단일 autoDispose provider)를
/// 그대로 재사용하면, 검색 화면이 이미 열려 있는 상태에서 이 시트를 겹쳐
/// 열었을 때 두 화면이 같은 인스턴스를 공유해 서로의 검색 상태를 덮어쓸 수
/// 있다 — 그래서 `BookSearchApi`만 직접 불러 시트 자체 상태로 검색을 관리한다.
Future<IsbnSearchResult?> showIsbnLinkSearchSheet(
  BuildContext context, {
  required String initialQuery,
  ({int index, int total})? bulkProgress,
  int? userBookId,
  ValueNotifier<bool>? immediateSave,
  ValueNotifier<bool>? excludeFromList,
}) {
  return showModalBottomSheet<IsbnSearchResult>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (context) => _IsbnLinkSearchSheet(
      initialQuery: initialQuery,
      bulkProgress: bulkProgress,
      userBookId: userBookId,
      immediateSave: immediateSave,
      excludeFromList: excludeFromList,
    ),
  );
}

class _IsbnLinkSearchSheet extends ConsumerStatefulWidget {
  const _IsbnLinkSearchSheet({
    required this.initialQuery,
    this.bulkProgress,
    this.userBookId,
    this.immediateSave,
    this.excludeFromList,
  });

  final String initialQuery;
  final ({int index, int total})? bulkProgress;
  final int? userBookId;
  final ValueNotifier<bool>? immediateSave;
  final ValueNotifier<bool>? excludeFromList;

  @override
  ConsumerState<_IsbnLinkSearchSheet> createState() =>
      _IsbnLinkSearchSheetState();
}

enum _LoadState { idle, loading, loaded, error }

class _IsbnLinkSearchSheetState extends ConsumerState<_IsbnLinkSearchSheet> {
  late final _queryController = TextEditingController(
    text: widget.initialQuery,
  );

  int _requestId = 0;
  _LoadState _loadState = _LoadState.idle;
  List<BookSearchItem> _items = const [];
  int _page = 1;
  int _size = 30;
  int _totalResults = 0;
  bool _isSkipping = false;

  int get _totalPages =>
      _totalResults <= 0 ? 1 : (_totalResults / _size).ceil();

  @override
  void initState() {
    super.initState();
    if (widget.initialQuery.trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _search());
    }
  }

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  void _search() {
    FocusManager.instance.primaryFocus?.unfocus();
    _fetch(page: 1);
  }

  Future<void> _fetch({required int page}) async {
    final query = _queryController.text.trim();
    if (query.isEmpty) return;
    final requestId = ++_requestId;
    setState(() => _loadState = _LoadState.loading);
    try {
      final result = await ref
          .read(bookSearchApiProvider)
          .searchBooks(query: query, page: page);
      if (requestId != _requestId || !mounted) return;
      setState(() {
        _items = result.items;
        _page = result.page;
        _size = result.size;
        _totalResults = result.totalResults;
        _loadState = _LoadState.loaded;
      });
    } on ApiException {
      if (requestId != _requestId || !mounted) return;
      setState(() => _loadState = _LoadState.error);
    }
  }

  /// 결과 카드를 골랐을 때. "즉시 저장"이 켜져 있으면 이 시트가 직접
  /// 연결 PATCH 응답까지 기다린 뒤 닫는다 — 그러지 않으면 평소처럼 고른
  /// isbn만 바로 돌려주고, 책 정보 수정 시트가 필드를 채워 사용자가
  /// 검토·저장하게 한다.
  Future<void> _handlePick(BookSearchItem item) async {
    if (widget.userBookId != null && (widget.immediateSave?.value ?? false)) {
      await _saveDirectly(item);
      return;
    }
    Navigator.of(context).pop(IsbnSearchResult.picked(item.isbn));
  }

  Future<void> _saveDirectly(BookSearchItem item) async {
    AppLoading.show(context);
    try {
      await ref
          .read(bookRecordControllerProvider(widget.userBookId!).notifier)
          // 로컬 저장 모드에서는 연결 응답이 없으므로 고른 책의 표시 정보를
          // 함께 넘겨야 제목·표지가 갱신된다.
          .linkBook(isbn13: item.isbn, linkedBook: item);
      if (mounted) {
        Navigator.of(context).pop(const IsbnSearchResult.savedDirectly());
      }
    } on ApiException catch (e) {
      if (mounted) {
        AppSnackBar.error(context, e.message);
        Navigator.of(context).pop(const IsbnSearchResult.skip());
      }
    } finally {
      AppLoading.hide();
    }
  }

  /// "건너뛰기" — "목록에서 제외"가 켜져 있으면 이 책을 로컬에 기록해
  /// 완독 목록의 "ISBN 미연결" 배너/개수에서 다음부터 빠지게 한다. 로컬
  /// 쓰기라도 실패할 수 있으니(디스크 오류 등) 응답을 기다린 뒤에만
  /// 시트를 닫는다 — 실패하면 사용자가 "건너뛰기를 안 눌린 셈"이 되는 걸
  /// 모른 채 다음 책으로 넘어가지 않도록 스낵바로 알리고 시트를 그대로
  /// 둬서 다시 시도할 수 있게 한다. [_isSkipping]으로 처리 중 중복 탭도 막는다.
  Future<void> _handleSkip() async {
    if (_isSkipping) return;
    if (!(widget.userBookId != null &&
        (widget.excludeFromList?.value ?? false))) {
      Navigator.of(context).pop(const IsbnSearchResult.skip());
      return;
    }
    setState(() => _isSkipping = true);
    // 저장 중 시트가 닫혀도(중단) 저장과 목록 갱신은 끝까지 하도록, 화면 수명과
    // 무관하게 먼저 잡아 둔다.
    final repository = ref.read(bookshelfRepositoryProvider);
    final syncVersion = ref.read(bookshelfSyncVersionProvider.notifier);
    try {
      await repository.markIsbnLinkDismissed(widget.userBookId!);
      syncVersion.state++;
      // 닫히는 중(중단)이면 이미 결과가 정해졌으니 뒤 화면을 대신 닫지 않는다.
      if (mounted && ModalRoute.isCurrentOf(context) == true) {
        Navigator.of(context).pop(const IsbnSearchResult.skip());
      }
    } catch (_) {
      if (mounted && ModalRoute.isCurrentOf(context) == true) {
        setState(() => _isSkipping = false);
        AppSnackBar.error(context, '건너뛰기 처리에 실패했습니다. 다시 시도해 주세요.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // 검색 결과는 길이가 가변적이므로 화면의 85% 높이 안에서 목록만
    // 스크롤한다. 높이 차이는 유지하고 표면·핸들·헤더는 다른 시트와 같은
    // 공통 규격을 사용한다.
    return RecordDialogSurface(
      height: MediaQuery.sizeOf(context).height * 0.85,
      horizontalPadding: 0,
      bottomPadding: 0,
      child: Column(
        children: [
          const RecordDialogHandle(),
          const SizedBox(height: RecordDialogMetrics.handleToHeader),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: RecordDialogMetrics.horizontalPadding,
            ),
            child: RecordDialogHeader(
              title: '책 연결',
              trailing: widget.bulkProgress == null
                  ? null
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${widget.bulkProgress!.index} / ${widget.bulkProgress!.total}',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppColors.of(context).textMuted,
                          ),
                        ),
                        const SizedBox(width: 10),
                        SkipStopButtons(
                          onSkip: _handleSkip,
                          onStop: () => Navigator.of(
                            context,
                          ).pop(const IsbnSearchResult.stop()),
                        ),
                      ],
                    ),
            ),
          ),
          if (widget.bulkProgress != null &&
              widget.userBookId != null &&
              (widget.immediateSave != null ||
                  widget.excludeFromList != null)) ...[
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: RecordDialogMetrics.horizontalPadding,
              ),
              child: SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ?widget.immediateSave != null
                        ? ValueListenableBuilder<bool>(
                            valueListenable: widget.immediateSave!,
                            builder: (context, checked, _) => PillOption(
                              label: '즉시 저장',
                              icon: PhosphorIconsRegular.lightning,
                              selected: checked,
                              onTap: () =>
                                  widget.immediateSave!.value = !checked,
                            ),
                          )
                        : null,
                    ?widget.excludeFromList != null
                        ? ValueListenableBuilder<bool>(
                            valueListenable: widget.excludeFromList!,
                            builder: (context, checked, _) => PillOption(
                              label: '연결 대상 목록에서 제외',
                              icon: PhosphorIconsRegular.eyeSlash,
                              selected: checked,
                              onTap: () =>
                                  widget.excludeFromList!.value = !checked,
                            ),
                          )
                        : null,
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: RecordDialogMetrics.horizontalPadding,
            ),
            child: TextField(
              controller: _queryController,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _search(),
              decoration: const InputDecoration(
                isDense: true,
                hintText: '책, 저자, ISBN으로 검색',
                prefixIcon: Icon(
                  PhosphorIconsRegular.magnifyingGlass,
                  size: 18,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Expanded(child: _body()),
        ],
      ),
    );
  }

  Widget _body() {
    switch (_loadState) {
      case _LoadState.idle:
        return Center(
          child: Text(
            '검색어를 입력해주세요',
            style: TextStyle(color: AppColors.of(context).textMuted),
          ),
        );
      case _LoadState.loading:
        return const AppSkeletonBody(
          padding: EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: AppSkeletonBookRows.flat(),
        );
      case _LoadState.error:
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '검색 중 문제가 발생했습니다.',
                style: TextStyle(color: AppColors.of(context).textMuted),
              ),
              const SizedBox(height: 8),
              TextButton(onPressed: _search, child: const Text('다시 시도')),
            ],
          ),
        );
      case _LoadState.loaded:
        if (_items.isEmpty) {
          return Center(
            child: Text(
              '검색 결과가 없습니다',
              style: TextStyle(color: AppColors.of(context).textMuted),
            ),
          );
        }
        return ListView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
          children: [
            for (var i = 0; i < _items.length; i++) ...[
              if (i > 0) const AppRowDivider(),
              SearchResultRow(
                item: _items[i],
                onTap: () => _handlePick(_items[i]),
              ),
            ],
            if (_totalPages > 1) ...[
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    onPressed: _page > 1 ? () => _fetch(page: _page - 1) : null,
                    icon: const Icon(PhosphorIconsRegular.caretLeft, size: 18),
                  ),
                  Text(
                    '$_page / $_totalPages',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.of(context).textMuted,
                    ),
                  ),
                  IconButton(
                    onPressed: _page < _totalPages
                        ? () => _fetch(page: _page + 1)
                        : null,
                    icon: const Icon(PhosphorIconsRegular.caretRight, size: 18),
                  ),
                ],
              ),
            ],
          ],
        );
    }
  }
}
