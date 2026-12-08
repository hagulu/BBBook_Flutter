import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/network/api_exception.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../auth/providers/auth_access_providers.dart';
import '../../../auth/widgets/sanction_restricted_alert.dart';
import '../../../../core/utils/author_display.dart';
import '../../../../shared/ads/ad_slot_planner.dart';
import '../../../../shared/ads/ads_enabled_provider.dart';
import '../../../../shared/widgets/app_alert.dart';
import '../../../../shared/widgets/app_inline_banner_ad.dart';
import '../../../../shared/widgets/app_skeleton.dart';
import '../../../../shared/widgets/app_state_view.dart';
import '../../../../shared/widgets/app_snackbar.dart';
import '../../../../shared/widgets/record_dialog_shell.dart';
import '../../../book_note/providers/book_note_providers.dart';
import '../../../book_record/screens/book_record_screen.dart';
import '../../../book_reflection/providers/book_reflection_providers.dart';
import '../../models/book_item.dart';
import '../../models/finished_filter.dart';
import '../../providers/bookshelf_providers.dart';
import 'book_cover.dart';
import 'bookshelf_refresh_indicator.dart';
import 'bulk_isbn_link_banner.dart';
import 'finished_filter_panel.dart';
import 'finished_month_index_bar.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

/// 완독 탭 상단 아이콘 바(공개 토글/도움말/검색 아이콘) 높이.
///
/// 고정(pinned)되지 않은 일반 콘텐츠 sliver라 목록과 함께 자연스럽게
/// 스크롤되어 사라진다. `_FinishedIconBar`의 내부 Row가 항상 같은 값을
/// 참조해야 한다. 44×44 터치 영역(아래 `_FinishedIconBar`)을 여백 없이
/// 꽉 채우지 않도록 44보다 조금 여유를 둔 값이다.
const _kFinishedIconBarHeight = 48.0;

/// 완독 탭 검색/필터 바(검색창 + 필터 버튼 행) 높이.
///
/// 아이콘 바의 검색 버튼을 누르면 접혔다 펼쳐지는 방식이라(스크롤 연동 아님)
/// [_FinishedTabViewState._searchOpen]이 false면 아예 트리에서 빠진다.
/// `_FinishedSearchBar`의 내부 Column이 항상 같은 값을 참조해야 한다 —
/// 실제 콘텐츠 합계(100)보다 여유를 둬 검색창과 48dp 터치 영역을 확보한다.
const _kFinishedSearchBarHeight = 104.0;

/// 완독 탭 월 그룹 헤더 고정 높이(시스템 글자 배율 1.0 기준). `_groupedSlivers`의
/// 헤더 위젯과 `_FinishedTabViewState._offsetForGroupIndex`의 스크롤 오프셋
/// 계산이 항상 같은 값을 쓰도록 [_scaledFinishedGroupHeaderHeight]로만 참조한다
/// (값이 어긋나면 인덱스 점프가 밀림). 위 8dp + 아래 8dp 패딩을 뺀 20dp가
/// 라벨 몫인데, 배율 1.4 이상에서 라벨 줄 높이가 이를 넘어 잘리므로 배율만큼
/// 함께 키운다.
const _kFinishedGroupHeaderHeight = 36.0;
const _kFinishedGroupHeaderHeightGrowth = 20.0;

double _scaledFinishedGroupHeaderHeight(double textScale) {
  final growth = (textScale - 1.0).clamp(0.0, double.infinity);
  return _kFinishedGroupHeaderHeight +
      growth * _kFinishedGroupHeaderHeightGrowth;
}

/// 완독 탭 상단 컨트롤과 콘텐츠 사이 여백(스크롤 오프셋 계산에도 사용).
const _kFinishedContentSpacing = 4.0;

/// 그리드 셀(표지 2:3 + 제목 1줄 + 별점) 콘텐츠가 셀 높이를 넘지 않도록
/// 여유를 둔 비율. 0.56이면 좁은 화면에서 텍스트가 넘쳐 RenderFlex 오버플로우
/// (디버그 모드의 노란/검정 빗금)가 발생해 0.46으로 낮췄다.
const _kFinishedGridAspectRatio = 0.46;

/// 리스트 모드 한 행의 고정 높이(시스템 글자 배율 1.0 기준). `_offsetForGroupIndex`의
/// 스크롤 오프셋 계산과 `SliverFixedExtentList`의 `itemExtent`, 실제 행 위젯의
/// 높이가 항상 같은 값을 참조해야 한다 — [_scaledFinishedListRowHeight]로만
/// 읽는다. 배율을 강제로 낮추는 대신(그러면 이 화면만 사용자가 고른 글자
/// 크기를 못 받는다) 배율이 커지는 만큼 행 높이도 함께 늘려 제목/작가/칩
/// 한 줄이 꽉 찬 상태에서도 `Column` 오버플로우가 나지 않게 한다.
const _kFinishedListRowHeight = 92.0;
const _kFinishedListRowHeightGrowth = 54.0;

double _scaledFinishedListRowHeight(double textScale) {
  final growth = (textScale - 1.0).clamp(0.0, double.infinity);
  return _kFinishedListRowHeight + growth * _kFinishedListRowHeightGrowth;
}

/// 리스트 행의 태그/카테고리 칩 영역 높이(시스템 글자 배율 1.0 기준). 위
/// [_kFinishedListRowHeight]와 같은 이유로 고정값 대신 배율에 맞춰 늘린다.
const _kFinishedListChipRowHeight = 22.0;
const _kFinishedListChipRowHeightGrowth = 13.0;

double _scaledFinishedListChipRowHeight(double textScale) {
  final growth = (textScale - 1.0).clamp(0.0, double.infinity);
  return _kFinishedListChipRowHeight +
      growth * _kFinishedListChipRowHeightGrowth;
}

/// 완독 탭 목록 표시 방식. 그리드(썸네일 위주)와 리스트(제목/작가/출판사/
/// 카테고리·태그 위주, 표지는 작게) 중 사용자가 고를 수 있다. 마지막으로
/// 고른 값은 `SharedPreferences`([_kFinishedViewModePrefKey])에 저장해 다음에
/// 완독 탭을 열 때도 그대로 유지한다.
enum _FinishedViewMode {
  grid,
  list;

  static _FinishedViewMode fromPref(String? value) {
    return _FinishedViewMode.values.firstWhere(
      (mode) => mode.name == value,
      orElse: () => _FinishedViewMode.grid,
    );
  }
}

/// [_FinishedViewMode] 저장에 쓰는 `SharedPreferences` 키.
const _kFinishedViewModePrefKey = 'finished_view_mode';

/// 리스트 모드의 책 사이 구분선과 카테고리/태그 알약 사이 구분선이 같은
/// 색을 쓰도록 하나로 통일한 값. `AppColors.border`(불투명)보다는 옅고,
/// 완전 무채색 흐림보다는 살짝 진해 "보일랑 말랑" 정도로 보이게 한다.
Color _finishedDividerColor(BuildContext context) =>
    AppColors.of(context).border.withValues(alpha: 0.7);

/// 완독 탭: 검색/필터가 없는 기본 모드에서는 월별 그룹 그리드 + 우측 연/월
/// 인덱스(Google 포토 사진 스크러버 참고: 평소엔 얇은 트랙만 보이다 드래그 시
/// 손가락 옆에 날짜 버블이 뜬다), 검색/필터가 걸리면 일반 그리드로 전환한다
/// (`bookshelf.md`).
///
/// 상단 컨트롤은 두 부분으로 나뉜다.
/// - 아이콘 바(공개 토글/도움말/검색 아이콘): 고정되지 않은 일반 sliver라
///   목록과 함께 자연스럽게 스크롤되어 사라진다(따로 고정해 둘 이유가
///   없다). 다만 [BookshelfScreen]이 이 CustomScrollView의 세로 스크롤
///   방향을 감지해 상단 탭 바(읽는 중/완독/읽고 싶음/중단)는 같은 타이밍에
///   접었다 펼친다.
/// - 검색/필터 바(`_FinishedSearchBar`): 검색창 + 메모·독후감 포함 토글 +
///   필터 버튼. 스크롤과는 무관하게, 아이콘 바의 검색 버튼을 누를 때만
///   접혔다 펼쳐진다(토글). 펼칠 때는 목록을 맨 위로 스크롤해 바로 보이게
///   하고 검색창에 포커스를 준다. 닫으면(X) 검색을 "종료"하는 것으로 보고
///   검색어/검색 범위/필터도 함께 초기화한다.
///   검색은 입력할 때마다 짧은 디바운스 후 로컬 DB를 바로 재조회한다(버튼 없음).
class FinishedTabView extends ConsumerStatefulWidget {
  const FinishedTabView({super.key});

  @override
  ConsumerState<FinishedTabView> createState() => _FinishedTabViewState();
}

class _FinishedTabViewState extends ConsumerState<FinishedTabView>
    with AutomaticKeepAliveClientMixin<FinishedTabView> {
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();
  final _scrollController = ScrollController();
  final _scrubNotifier = ValueNotifier<({String label, double dy})?>(null);
  final _unlinkedBannerKey = GlobalKey();
  Timer? _searchDebounce;
  bool _searchOpen = false;
  _FinishedViewMode _viewMode = _FinishedViewMode.grid;
  // 저장된 보기 방식 로딩이 끝나기 전에 사용자가 직접 토글했는지 추적한다
  // ([_loadViewMode] 참고) — true가 되면 이후 늦게 도착하는 저장값 복원은
  // 무시한다.
  bool _viewModeUserSet = false;
  Map<String, Color> _categoryColors = const {};

  // 월별 그룹 결과 캐시. `_groupByMonth`는 완독 전체 목록을 순회하는데,
  // 검색/필터 패널 토글처럼 books와 무관한 setState에도 build()가 다시
  // 실행되므로 캐시 없이는 매번 재계산된다. `books` 리스트가 실제로 바뀐
  // 경우(Riverpod가 새 List 인스턴스를 내려줄 때)만 다시 계산한다.
  List<BookItem>? _lastGroupedItems;
  List<_MonthGroup> _lastGroups = const [];

  // 마지막으로 "확정"(AsyncData)된 결과와, 그 결과를 만든 필터. 책 기록
  // 상세 등에서의 수정이 `bookshelfSyncVersionProvider`를 올려
  // [finishedBooksProvider]가 백그라운드에서 다시 조회되는 동안에도 화면이
  // 계속 이전 목록을 보여주게 하기 위한 캐시다(그러지 않으면 목록이
  // 통째로 사라졌다 다시 채워지면서 스크롤 위치가 맨 위로 리셋된 것처럼
  // 보인다). 단, 필터가 바뀐 뒤의 로딩 중에는 재사용하면 안 된다 — 필터가
  // 같을 때만([_lastSettledFilter] == 현재 필터) 재사용한다.
  FinishedFilter? _lastSettledFilter;
  List<BookItem>? _lastSettledItems;

  // 그리드에 끼워 넣은 광고 슬롯의 실제 로드 결과 높이(키: "그룹키:슬롯인덱스",
  // 로드 전/실패면 0). `_groupContentHeight`가 이 값을 함께 더해야 월 인덱스
  // 스크러버의 오프셋 계산이 실제 렌더링과 어긋나지 않는다.
  final Map<String, double> _adSlotHeights = {};

  void _setAdSlotHeight(String slotKey, double height) {
    if (_adSlotHeights[slotKey] == height) return;
    setState(() => _adSlotHeights[slotKey] = height);
  }

  // PageView(TabBarView 내부)는 기본적으로 화면 밖으로 벗어난 탭의 State를
  // 그대로 폐기한다. 이 탭은 검색어/필터/스크롤 위치 등 내부 상태가 많고
  // 월별 그룹핑 비용도 있어, 다른 탭으로 갔다 돌아올 때마다 이를 처음부터
  // 다시 만들지 않도록 유지한다.
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _loadViewMode();
  }

  /// 마지막으로 본 보기 방식을 불러온다. 기본값(그리드)으로 이미 그려진
  /// 뒤 도착하므로, 저장된 값이 그리드와 다를 때만 다시 그린다.
  ///
  /// 이 조회가 끝나기 전에 사용자가 [_toggleViewMode]로 직접 보기를 바꾸면
  /// 그 선택이 우선이다 — 늦게 도착한 저장값으로 되돌리면 방금 고른 화면이
  /// 다시 뒤집히고, 그 뒤에도 이 값으로 저장을 덮어써 다음 진입 때도
  /// 사용자가 고르지 않은 모드가 남는다.
  Future<void> _loadViewMode() async {
    final prefs = await SharedPreferences.getInstance();
    if (_viewModeUserSet) return;
    final mode = _FinishedViewMode.fromPref(
      prefs.getString(_kFinishedViewModePrefKey),
    );
    if (mounted && !_viewModeUserSet && mode != _viewMode) {
      setState(() => _viewMode = mode);
      _resetScroll();
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    _searchFocusNode.dispose();
    _scrollController.dispose();
    _scrubNotifier.dispose();
    super.dispose();
  }

  /// 아이콘 바의 검색 버튼: 검색/필터 바를 접었다 펼친다(스크롤과 무관한
  /// 단순 토글).
  void _toggleSearch() {
    if (_searchOpen) {
      _closeSearch();
    } else {
      _openSearch();
    }
  }

  /// 맨 위로 스크롤해 검색/필터 바를 바로 보이게 한다. 필터만 쓰려는
  /// 경우도 있어 키보드가 바로 뜨지 않도록 포커스는 주지 않는다(검색창을
  /// 직접 탭해야 포커스가 잡힌다).
  void _openSearch() {
    setState(() => _searchOpen = true);
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
  }

  /// 검색 바를 닫는 것은 검색을 "종료"하는 의미이므로 검색어/필터도 함께
  /// 초기화한다(닫아도 검색어만 남아 있으면 그리드가 계속 필터된 상태로
  /// 남아 사용자가 혼란스러울 수 있다). 필터 패널을 여는 버튼도 검색 바
  /// 안에 있어 검색 바가 사라지면 접근할 수 없으므로 함께 닫는다.
  void _closeSearch() {
    _resetFilter();
    setState(() => _searchOpen = false);
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 300), () {
      ref.read(finishedFilterProvider.notifier).setKeyword(value.trim());
      _resetScroll();
    });
  }

  void _clearSearch() {
    _searchDebounce?.cancel();
    _searchController.clear();
    ref.read(finishedFilterProvider.notifier).setKeyword('');
    _resetScroll();
  }

  /// 검색 범위에 메모·독후감 본문을 넣었다 뺀다. 검색어가 있으면 결과
  /// 집합이 달라지므로 검색어 변경과 같이 맨 위로 되돌린다.
  void _toggleIncludeRecords() {
    final includeRecords = ref.read(finishedFilterProvider).includeRecords;
    ref
        .read(finishedFilterProvider.notifier)
        .setIncludeRecords(!includeRecords);
    _resetScroll();
  }

  /// 메모·독후감까지 찾는 검색 중일 때만 결과를 다시 조회한다. 필터는 그대로라
  /// build()가 재조회 동안 이전 목록을 유지하다 바뀐 결과로 교체한다.
  void _refreshRecordSearch() {
    if (ref.read(finishedFilterProvider).searchesRecords) {
      ref.invalidate(finishedBooksProvider);
    }
  }

  /// 메모 로컬 편집은 동기화 버전을 올리지 않고 노트 상세 상태만 바꾸므로,
  /// 책 기록 화면에서 돌아온 시점에 메모·독후감 검색 결과를 직접 다시
  /// 조회한다(`openBookNote`가 노트 상세에서 돌아올 때 목록을 무효화하는 것과
  /// 같은 방식).
  Future<void> _openBookRecord(BookItem book) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => BookRecordScreen(userBookId: book.userBookId),
      ),
    );
    if (!mounted) return;
    _refreshRecordSearch();
  }

  /// 그리드/리스트 행 높이 계산 방식이 서로 달라 인덱스 스크러버의 오프셋이
  /// 어긋날 수 있으므로, 보기 방식을 바꿀 때는 맨 위로 되돌린다.
  void _toggleViewMode() {
    final next = _viewMode == _FinishedViewMode.grid
        ? _FinishedViewMode.list
        : _FinishedViewMode.grid;
    _viewModeUserSet = true;
    setState(() => _viewMode = next);
    _resetScroll();
    SharedPreferences.getInstance().then(
      (prefs) => prefs.setString(_kFinishedViewModePrefKey, next.name),
    );
  }

  void _resetFilter() {
    _searchDebounce?.cancel();
    _searchController.clear();
    ref.read(finishedFilterProvider.notifier).reset();
    _resetScroll();
  }

  /// 필터 버튼을 누르면 접혔다 펼쳐지는 인라인 패널 대신 바텀시트로
  /// 띄운다(칩 토글은 즉시 반영되므로 별도 확인 버튼은 없다). "초기화"는
  /// 제목줄 오른쪽에 둔다(검색어는 필터 기준이 아니므로 건드리지 않는다).
  Future<void> _openFilterSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => RecordDialogShell(
        title: '필터',
        titleTrailing: _FilterSheetResetButton(onReset: _resetScroll),
        content: const FinishedFilterPanel(),
      ),
    );
  }

  /// 검색어/필터가 바뀌면 결과 집합과 그룹/그리드 구조 자체가 달라지므로,
  /// 스크롤 위치가 새 목록 범위를 벗어난 채(빈 화면) 남지 않도록 맨 위로 되돌린다.
  void _resetScroll() {
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
  }

  /// 월 인덱스 탭/드래그 시 해당 월로 이동한다.
  ///
  /// 그리드 delegate 상수가 고정돼 있으므로 각 그룹의 높이를 직접 계산해
  /// 오프셋으로 바로 점프한다(상단 컨트롤·필터 패널 높이를 더한 절대 위치).
  void _scrollToGroup(
    List<_MonthGroup> groups,
    double contentWidth,
    String groupKey,
  ) {
    if (!_scrollController.hasClients) return;
    final index = groups.indexWhere((g) => g.key == groupKey);
    if (index < 0) return;
    final offset =
        _contentStartOffset() +
        _offsetForGroupIndex(groups, index, contentWidth);
    final maxScroll = _scrollController.position.maxScrollExtent;
    _scrollController.jumpTo(offset.clamp(0.0, maxScroll));
  }

  double _contentStartOffset() {
    var offset = _kFinishedIconBarHeight;
    // ISBN 미연결 배너는 있을 때만(그리고 권수에 따라 줄바꿈 여부도 달라질
    // 수 있어) 높이가 고정돼 있지 않다 — 필터 패널과 같은 방식으로 실제
    // 렌더링된 높이를 측정해 더한다(없으면 0).
    offset += _unlinkedBannerKey.currentContext?.size?.height ?? 0;
    if (_searchOpen) {
      offset += _kFinishedSearchBarHeight;
    }
    offset += _kFinishedContentSpacing;
    return offset;
  }

  double _offsetForGroupIndex(
    List<_MonthGroup> groups,
    int index,
    double contentWidth,
  ) {
    final headerHeight = _scaledFinishedGroupHeaderHeight(_textScale);
    final plans = _adPlansForLengths([for (final g in groups) g.items.length]);
    double offset = 0;
    for (var i = 0; i < index; i++) {
      offset +=
          headerHeight + _groupContentHeight(groups[i], plans[i], contentWidth);
    }
    return offset;
  }

  /// 현재 화면의 시스템 글자 배율. 리스트 행/헤더 고정 높이 계산이 실제
  /// 렌더링과 어긋나지 않도록 이 값 하나로 통일해서 쓴다.
  double get _textScale => MediaQuery.textScalerOf(context).scale(1.0);

  /// 완독 목록 전체(월 그룹 경계와 무관하게)를 기준으로 그리드는 8행, 리스트는
  /// 10행마다 배너 광고 하나를 이어서 센다 — 첫 화면에 바로 광고가 보이지
  /// 않고 콘텐츠를 충분히 본 뒤에야 만나도록 하기 위한 간격이다. 한 달에
  /// 그만큼을 못 채워도 광고가 아예 노출되지 않는 일이 없도록
  /// [_adPlansForLengths]가 그룹 경계에서도 사이클을 끊지 않는다.
  ///
  /// [adsEnabledProvider]가 꺼져 있으면(추후 광고 제거 구매 등) 광고 슬롯
  /// 자체를 만들지 않는다 — 위젯만 숨기면(`AppInlineBannerAd`가 스스로
  /// 빈 크기를 반환) 슬롯 사이에 넣어 둔 기본 행 간격만 빈 공간으로 남기
  /// 때문에, 슬롯을 만드는 단계에서부터 광고 없는 원래 레이아웃과 동일하게
  /// 계산한다.
  List<GridAdPlan> _adPlansForLengths(List<int> segmentLengths) {
    if (!ref.read(adsEnabledProvider)) {
      return [
        for (final length in segmentLengths)
          GridAdPlan(
            length > 0 ? [length] : const [],
            length > 0 ? [false] : const [],
          ),
      ];
    }
    final isList = _viewMode == _FinishedViewMode.list;
    return planRowBasedAdSlots(
      segmentLengths: segmentLengths,
      crossAxisCount: isList ? 1 : 3,
      rowsPerAd: isList ? 10 : 8,
    );
  }

  /// 그리드는 열 수·비율에 따라, 리스트는 고정 행 높이(`_scaledFinishedListRowHeight`)에
  /// 따라 그룹 한 덩어리의 높이를 계산한다. `SliverGrid`/`SliverFixedExtentList`가
  /// 실제로 그리는 방식과 이 계산이 어긋나면 인덱스 점프 위치가 밀린다.
  double _groupContentHeight(
    _MonthGroup group,
    GridAdPlan plan,
    double contentWidth,
  ) {
    if (_viewMode == _FinishedViewMode.list) {
      final rowHeight = _scaledFinishedListRowHeight(_textScale);
      var height = 0.0;
      for (var i = 0; i < plan.chunks.length; i++) {
        height += plan.chunks[i] * rowHeight;
        if (plan.adAfterChunk[i]) {
          height += _adSlotHeights['list:${group.key}:$i'] ?? 0.0;
        }
      }
      return height;
    }
    const crossAxisCount = 3;
    const crossAxisSpacing = 12.0;
    const mainAxisSpacing = 16.0;
    const horizontalPadding = 32.0; // SliverPadding 좌우 16 + 16

    final gridWidth = contentWidth - horizontalPadding;
    final tileWidth =
        (gridWidth - crossAxisSpacing * (crossAxisCount - 1)) / crossAxisCount;
    final tileHeight = tileWidth / _kFinishedGridAspectRatio;

    var height = 0.0;
    for (var i = 0; i < plan.chunks.length; i++) {
      final rows = (plan.chunks[i] / crossAxisCount).ceil();
      if (rows > 0) {
        height += rows * tileHeight + (rows - 1) * mainAxisSpacing;
      }
      if (plan.adAfterChunk[i]) {
        // `_gridSliverWithAds`가 광고 로드 여부와 무관하게 항상 먼저 넣는
        // 기본 행 간격(원래 하나의 그리드였을 때의 mainAxisSpacing)과, 그
        // 위에 광고가 로드됐을 때만 추가되는 실측 높이를 더한다.
        height += mainAxisSpacing;
        height += _adSlotHeights['grid:${group.key}:$i'] ?? 0.0;
      }
    }
    return height;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context); // AutomaticKeepAliveClientMixin 요구사항
    // 값 자체는 _adPlansForLengths가 ref.read로 다시 읽지만, 여기서
    // watch해 둬야 이 값이 바뀔 때(예: 광고 제거 구매) 화면이 다시
    // 그려져 광고 슬롯이 즉시 사라지거나 나타난다.
    ref.watch(adsEnabledProvider);
    // 메모·독후감은 책장 동기화 버전과 별개로 바뀐다(기록 동기화, 다른
    // 화면에서의 독후감 저장·삭제 등). 메모·독후감까지 찾는 검색 중이면
    // 이 신호에도 결과를 다시 조회한다.
    ref.listen(bookNoteSyncVersionProvider, (_, _) => _refreshRecordSearch());
    ref.listen(
      bookReflectionSyncVersionProvider,
      (_, _) => _refreshRecordSearch(),
    );
    final filter = ref.watch(finishedFilterProvider);
    final books = ref.watch(finishedBooksProvider);
    final isDefaultMode = filter.isDefaultMode;
    // BookItem.category는 이름 문자열이라(id 아님) 색은 마스터 목록에서
    // 이름으로 매핑한다 — finished_filter_panel.dart와 같은 방식.
    _categoryColors = {
      for (final category
          in ref.watch(bookCategoriesProvider).valueOrNull ?? const [])
        category.name: category.color,
    };

    // 실제로 그릴 목록을 여기서 한 번만 정한다.
    // - AsyncData(확정된 성공 응답)면 그 값을 쓰고, 이 필터의 결과로 캐시해 둔다.
    // - AsyncLoading이고 캐시된 필터가 지금 필터와 같으면(=검색/필터가 아니라
    //   `bookshelfSyncVersionProvider` 변화로 인한 백그라운드 재조회) 캐시를
    //   그대로 재사용한다 — 그러지 않으면 목록이 통째로 사라졌다 다시
    //   채워지면서 스크롤 위치가 맨 위로 리셋된 것처럼 보인다.
    // - 그 외(필터가 바뀐 직후의 로딩, 또는 오류)는 재사용하지 않는다 —
    //   그러지 않으면 새 필터의 로딩/오류 중에 이전 필터의 결과가 그대로
    //   남아 사용자가 고른 조건과 다른 목록이 보일 수 있다.
    final List<BookItem>? items;
    if (books case AsyncData(:final value)) {
      items = value;
      _lastSettledFilter = filter;
      _lastSettledItems = value;
    } else if (books.isLoading && identical(_lastSettledFilter, filter)) {
      items = _lastSettledItems;
    } else {
      items = null;
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        // 썸/버블은 반투명 오버레이라 책 표지 위에 겹쳐도 되므로, 목록은
        // 항상 가로 전체 폭을 그대로 사용한다(오른쪽에 별도 여백을 두지 않음).
        final contentWidth = constraints.maxWidth;
        final groups = isDefaultMode && items != null
            ? _groupedFor(items)
            : const <_MonthGroup>[];

        return Stack(
          children: [
            BookshelfRefreshIndicator(
              child: CustomScrollView(
                controller: _scrollController,
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverToBoxAdapter(
                    child: _FinishedIconBar(
                      searchOpen: _searchOpen,
                      onSearchTap: _toggleSearch,
                      viewMode: _viewMode,
                      onViewModeTap: _toggleViewMode,
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: KeyedSubtree(
                      key: _unlinkedBannerKey,
                      child: const UnlinkedFinishedBanner(),
                    ),
                  ),
                  if (_searchOpen)
                    SliverToBoxAdapter(
                      child: _FinishedSearchBar(
                        searchController: _searchController,
                        searchFocusNode: _searchFocusNode,
                        onSearchChanged: _onSearchChanged,
                        onClearSearch: _clearSearch,
                        includeRecords: filter.includeRecords,
                        onToggleIncludeRecords: _toggleIncludeRecords,
                        filterActiveCount: filter.activeCount,
                        onToggleFilterPanel: _openFilterSheet,
                      ),
                    ),
                  const SliverToBoxAdapter(
                    child: SizedBox(height: _kFinishedContentSpacing),
                  ),
                  ..._contentSlivers(filter, items, books.hasError, groups),
                ],
              ),
            ),
            if (isDefaultMode)
              Positioned(
                top: 8,
                bottom: 8,
                right: 0,
                width: FinishedMonthIndexBar.width,
                child: FinishedMonthIndexBar(
                  groups: [
                    for (final g in groups)
                      if (g.isDated)
                        (year: g.year, month: g.month, groupKey: g.key),
                  ],
                  scrollController: _scrollController,
                  onSelect: (groupKey) =>
                      _scrollToGroup(groups, contentWidth, groupKey),
                  onScrubChanged: (value) => _scrubNotifier.value = value,
                ),
              ),
            if (isDefaultMode)
              Positioned.fill(
                top: 8,
                bottom: 8,
                child: ValueListenableBuilder<({String label, double dy})?>(
                  valueListenable: _scrubNotifier,
                  builder: (context, scrub, _) {
                    if (scrub == null) return const SizedBox.shrink();
                    final bubbleTop = (scrub.dy - 18).clamp(
                      0.0,
                      constraints.maxHeight - 16 - 36,
                    );
                    return Stack(
                      children: [
                        Positioned(
                          // 손가락이 오른쪽 가장자리의 썸을 잡고 있는 동안에도 버블이
                          // 가려지지 않도록 썸 폭보다 한참 더 왼쪽에 띄운다.
                          right: FinishedMonthIndexBar.width + 40,
                          top: bubbleTop,
                          child: IgnorePointer(
                            child: _ScrubBubble(label: scrub.label),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
          ],
        );
      },
    );
  }

  /// [items]는 build()에서 이미 "지금 필터에 안전하게 보여줘도 되는
  /// 데이터인지"까지 판단해 넘겨준 값이다(캐시 재사용 조건은 build() 문서
  /// 참고) — 여기서는 그 결과를 그대로 렌더링하기만 한다.
  List<Widget> _contentSlivers(
    FinishedFilter filter,
    List<BookItem>? items,
    bool hasError,
    List<_MonthGroup> groups,
  ) {
    if (items == null) {
      if (hasError) {
        return [
          SliverFillRemaining(
            hasScrollBody: false,
            child: AppStateView.error(
              title: '목록을 불러오지 못했습니다.',
              onRetry: () => ref.invalidate(finishedBooksProvider),
            ),
          ),
        ];
      }
      return [
        SliverFillRemaining(
          // 보기 방식(그리드/리스트)에 맞춰 Skeleton 모양을 고른다.
          child: AppSkeletonBody(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
            child: _viewMode == _FinishedViewMode.list
                ? const AppSkeletonBookRows(
                    coverWidth: _kFinishedListThumbWidth,
                  )
                : const AppSkeletonGrid(
                    childAspectRatio: _kFinishedGridAspectRatio,
                    coverWidthFactor: bookshelfGridCoverWidthFactor,
                  ),
          ),
        ),
      ];
    }
    if (items.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: filter.isEmpty
              ? const AppStateView.empty(
                  title: '완독한 책이 없어요',
                  description: '책의 읽기 상태를 완독으로 바꾸면 여기에 모여요.',
                )
              : AppStateView.empty(
                  title: '조건에 맞는 책이 없어요',
                  description: '검색어나 필터를 바꾸면 다른 책이 보일 수 있어요.',
                  actionLabel: '조건 초기화',
                  onAction: _resetFilter,
                ),
        ),
      ];
    }
    if (!filter.isDefaultMode) {
      final plan = _adPlansForLengths([items.length]).first;
      return [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            16,
            0,
            16,
            bookshelfBottomContentPadding(context),
          ),
          sliver: _bookSliver(items, groupKey: 'flat', plan: plan),
        ),
      ];
    }
    return _groupedSlivers(
      groups,
      _adPlansForLengths([for (final g in groups) g.items.length]),
    );
  }

  /// [groupKey]는 광고 슬롯 높이를 [_adSlotHeights]에서 구분해 저장하는
  /// 키다(월별 그룹 모드에서는 `group.key`, 검색/필터로 그룹이 없는
  /// 평면 모드에서는 고정값 `'flat'`). [plan]은 이 구간을 어떻게 나눠
  /// 그릴지와 그 사이 어디에 광고를 넣을지를 담고 있다(전체 목록을
  /// 이어서 계산한 결과라 월 경계에서 사이클이 끊기지 않는다).
  Widget _bookSliver(
    List<BookItem> items, {
    required String groupKey,
    required GridAdPlan plan,
  }) {
    if (_viewMode == _FinishedViewMode.list) {
      return _listSliverWithAds(items, groupKey: groupKey, plan: plan);
    }
    return _gridSliverWithAds(items, groupKey: groupKey, plan: plan);
  }

  /// 책 개수가 아니라 그리드 열 개수(3열) 기준 8행마다 배너 광고를 한 행
  /// 전체 너비로 끼워 넣는다.
  ///
  /// 묶음 경계에는 원래 하나의 `SliverGrid`였을 때와 똑같은 `mainAxisSpacing`
  /// 간격을 광고 로드 여부와 무관하게 항상 먼저 넣는다 — 광고가 아직
  /// 로드되지 않았거나 실패했을 때도 앞뒤 행 사이 간격이 그대로 유지되도록
  /// (광고 위젯 자체는 그 위에 얹히는 추가 여백/콘텐츠만 담당한다).
  Widget _gridSliverWithAds(
    List<BookItem> items, {
    required String groupKey,
    required GridAdPlan plan,
  }) {
    const crossAxisCount = 3;
    const mainAxisSpacing = 16.0;
    var start = 0;
    final slivers = <Widget>[];
    for (var i = 0; i < plan.chunks.length; i++) {
      final take = plan.chunks[i];
      final chunkItems = items.sublist(start, start + take);
      start += take;
      slivers.add(
        SliverGrid(
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossAxisCount,
            crossAxisSpacing: 12,
            mainAxisSpacing: mainAxisSpacing,
            childAspectRatio: _kFinishedGridAspectRatio,
          ),
          delegate: SliverChildBuilderDelegate(
            (context, index) => _FinishedBookCard(
              book: chunkItems[index],
              onTap: () => _openBookRecord(chunkItems[index]),
            ),
            childCount: chunkItems.length,
          ),
        ),
      );
      if (plan.adAfterChunk[i]) {
        final slotKey = 'grid:$groupKey:$i';
        slivers.add(
          const SliverToBoxAdapter(child: SizedBox(height: mainAxisSpacing)),
        );
        slivers.add(
          SliverToBoxAdapter(
            child: AppInlineBannerAd(
              key: ValueKey('finished-ad-$slotKey'),
              bottomSpacing: mainAxisSpacing,
              onResolvedHeight: (height) => _setAdSlotHeight(slotKey, height),
            ),
          ),
        );
      }
    }
    return SliverMainAxisGroup(slivers: slivers);
  }

  /// 리스트 보기는 열이 없으니(1열) 책 개수 10행마다 배너 광고를 끼워 넣는다.
  ///
  /// 구분선은 묶음(청크) 경계가 아니라 이 [items](그룹 전체 목록) 안에서의
  /// 진짜 마지막 행에서만 생략한다 — 광고가 로드되지 않았을 때도 청크
  /// 경계에서 구분선이 사라지지 않게 하기 위함이다(원래 하나의 리스트였을
  /// 때와 같은 모습).
  Widget _listSliverWithAds(
    List<BookItem> items, {
    required String groupKey,
    required GridAdPlan plan,
  }) {
    final rowHeight = _scaledFinishedListRowHeight(_textScale);
    var start = 0;
    final slivers = <Widget>[];
    for (var i = 0; i < plan.chunks.length; i++) {
      final take = plan.chunks[i];
      final chunkItems = items.sublist(start, start + take);
      final chunkStart = start;
      start += take;
      slivers.add(
        SliverFixedExtentList(
          itemExtent: rowHeight,
          delegate: SliverChildBuilderDelegate(
            (context, index) => _FinishedBookListRow(
              book: chunkItems[index],
              onTap: () => _openBookRecord(chunkItems[index]),
              categoryColor: _categoryColors[chunkItems[index].category],
              showDivider: chunkStart + index != items.length - 1,
            ),
            childCount: chunkItems.length,
          ),
        ),
      );
      if (plan.adAfterChunk[i]) {
        final slotKey = 'list:$groupKey:$i';
        slivers.add(
          SliverToBoxAdapter(
            child: AppInlineBannerAd(
              key: ValueKey('finished-ad-$slotKey'),
              topSpacing: 12,
              bottomSpacing: 12,
              onResolvedHeight: (height) => _setAdSlotHeight(slotKey, height),
            ),
          ),
        );
      }
    }
    return SliverMainAxisGroup(slivers: slivers);
  }

  List<Widget> _groupedSlivers(
    List<_MonthGroup> groups,
    List<GridAdPlan> plans,
  ) {
    return [
      // 헤더+콘텐츠를 SliverMainAxisGroup으로 묶어야 pinned 헤더가 "이
      // 그룹 범위 안에서만" 고정된다 — 묶지 않으면 이전 달 헤더들이 화면에
      // 계속 쌓여 남는다(각자 독립적으로 고정되어 버리기 때문).
      for (var g = 0; g < groups.length; g++)
        SliverMainAxisGroup(
          slivers: [
            SliverPersistentHeader(
              pinned: true,
              delegate: _MonthHeaderDelegate(
                groups[g].label,
                height: _scaledFinishedGroupHeaderHeight(_textScale),
                backgroundColor: AppColors.of(context).pageBackground,
                textColor: AppColors.of(context).textStrong,
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: _bookSliver(
                groups[g].items,
                groupKey: groups[g].key,
                plan: plans[g],
              ),
            ),
          ],
        ),
      SliverToBoxAdapter(
        child: SizedBox(height: bookshelfBottomContentPadding(context)),
      ),
    ];
  }

  /// [_lastGroupedItems]과 동일한 리스트 인스턴스면(=데이터가 실제로는
  /// 바뀌지 않았으면) 재계산하지 않고 캐시를 그대로 반환한다.
  List<_MonthGroup> _groupedFor(List<BookItem> items) {
    if (identical(_lastGroupedItems, items)) return _lastGroups;
    _lastGroupedItems = items;
    return _lastGroups = _groupByMonth(items);
  }

  /// `finishedAt`이 없는(예: CSV 가져오기 등으로 날짜 없이 완독 처리된) 책은
  /// 월별 그룹에서 누락시키지 않고 맨 끝에 "날짜 미지정" 그룹으로 모은다
  /// (우측 연/월 인덱스에는 노출하지 않되, 그리드에는 표시).
  List<_MonthGroup> _groupByMonth(List<BookItem> items) {
    final groups = <_MonthGroup>[];
    final undated = <BookItem>[];
    for (final item in items) {
      final finishedAt = item.finishedAt;
      if (finishedAt == null) {
        undated.add(item);
        continue;
      }
      if (groups.isNotEmpty &&
          groups.last.isDated &&
          groups.last.year == finishedAt.year &&
          groups.last.month == finishedAt.month) {
        groups.last.items.add(item);
      } else {
        groups.add(
          _MonthGroup(
            year: finishedAt.year,
            month: finishedAt.month,
            items: [item],
          ),
        );
      }
    }
    if (undated.isNotEmpty) {
      groups.add(_MonthGroup.undated(undated));
    }
    return groups;
  }
}

class _MonthGroup {
  _MonthGroup({required this.year, required this.month, required this.items})
    : isDated = true;

  _MonthGroup.undated(this.items) : year = 0, month = 0, isDated = false;

  final int year;
  final int month;
  final bool isDated;
  final List<BookItem> items;

  String get key => isDated ? '$year-$month' : 'no-date';
  String get label => isDated ? '$year년 $month월' : '날짜 미지정';
}

/// 월 그룹 헤더를 스크롤 시 상단에 고정(sticky)한다. 그리드/리스트 모드
/// 공통이며, 배경을 불투명하게 칠해 뒤로 스크롤되는 카드/행이 비쳐 보이지
/// 않게 한다. `pinned: true`인 `SliverPersistentHeader`를 여러 개 이어
/// 붙이면 다음 헤더가 상단에 닿는 순간 이전 헤더를 자연스럽게 밀어낸다.
class _MonthHeaderDelegate extends SliverPersistentHeaderDelegate {
  _MonthHeaderDelegate(
    this.label, {
    required this.height,
    required this.backgroundColor,
    required this.textColor,
  });

  final String label;

  /// 호출부(`_groupedSlivers`)가 현재 시스템 글자 배율로 계산해 넘긴 헤더
  /// 높이. `_offsetForGroupIndex`의 스크롤 오프셋 계산과 항상 같은 값이어야
  /// 한다.
  final double height;

  // 색은 호출부에서 미리 읽어 전달받아 build()의 context가 아닌 값 비교로
  // 변경을 감지한다 — pinned SliverPersistentHeader는 shouldRebuild가
  // false면 이미 화면에 그려진 헤더를 다시 build()하지 않으므로, 테마가
  // 바뀌어도(label/height는 그대로라) 스크롤로 새로 나타나기 전까지 이전
  // 색이 그대로 남는 문제가 있었다.
  final Color backgroundColor;
  final Color textColor;

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      alignment: Alignment.centerLeft,
      color: backgroundColor,
      child: Text(
        label,
        style: TextStyle(
          fontWeight: FontWeight.bold,
          fontSize: 14,
          color: textColor,
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _MonthHeaderDelegate oldDelegate) =>
      label != oldDelegate.label ||
      height != oldDelegate.height ||
      backgroundColor != oldDelegate.backgroundColor ||
      textColor != oldDelegate.textColor;
}

/// 완독 탭 상단 아이콘 바(검색 / 공개 토글 / 도움말). 고정되지 않은 일반
/// sliver 콘텐츠라 목록과 함께 스크롤되어 사라진다. 높이는 항상
/// [_kFinishedIconBarHeight]에 맞춰 `_contentStartOffset`의 계산과
/// 어긋나지 않게 한다.
class _FinishedIconBar extends ConsumerWidget {
  const _FinishedIconBar({
    required this.searchOpen,
    required this.onSearchTap,
    required this.viewMode,
    required this.onViewModeTap,
  });

  final bool searchOpen;
  final VoidCallback onSearchTap;
  final _FinishedViewMode viewMode;
  final VoidCallback onViewModeTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 완독 책장 공개는 서버 계정 설정(`/api/me/privacy-setting`)이다 —
    // 계정이 없으면 공개할 책장 자체가 없어 토글과 안내를 함께 숨긴다.
    final canPublishShelf = ref.watch(canUseAccountFeaturesProvider);
    final canPublish = ref.watch(canPublishCommunityContentProvider);
    final privacyState = canPublishShelf
        ? ref.watch(privacySettingControllerProvider)
        : const AsyncValue<bool>.data(false);
    final isPublic = privacyState.valueOrNull ?? false;
    final isListMode = viewMode == _FinishedViewMode.list;

    return SizedBox(
      height: _kFinishedIconBarHeight,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            IconButton(
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              padding: EdgeInsets.zero,
              tooltip: searchOpen ? '검색 닫기' : '완독한 책 검색',
              icon: Icon(
                searchOpen
                    ? PhosphorIconsRegular.x
                    : PhosphorIconsRegular.magnifyingGlass,
                color: AppColors.of(context).accentForeground,
                size: 20,
              ),
              onPressed: onSearchTap,
            ),
            Row(
              children: [
                IconButton(
                  constraints: const BoxConstraints(
                    minWidth: 44,
                    minHeight: 44,
                  ),
                  padding: EdgeInsets.zero,
                  tooltip: isListMode ? '그리드로 보기' : '리스트로 보기',
                  icon: Icon(
                    isListMode
                        ? PhosphorIconsRegular.squaresFour
                        : PhosphorIconsRegular.listBullets,
                    color: AppColors.of(context).accentForeground,
                    size: 20,
                  ),
                  onPressed: onViewModeTap,
                ),
                if (canPublishShelf) ...[
                  IconButton(
                    constraints: const BoxConstraints(
                      minWidth: 44,
                      minHeight: 44,
                    ),
                    padding: EdgeInsets.zero,
                    tooltip: isPublic
                        ? '완독 책장 공개 중 (탭하면 비공개로 전환)'
                        : '완독 책장 비공개 중 (탭하면 공개로 전환)',
                    icon: Icon(
                      isPublic
                          ? PhosphorIconsRegular.globe
                          : PhosphorIconsRegular.lock,
                      color: AppColors.of(context).accentForeground,
                      size: 20,
                    ),
                    onPressed: privacyState.isLoading
                        ? null
                        : () async {
                            if (!isPublic && !canPublish) {
                              await showSanctionRestrictedAlert(context);
                              return;
                            }
                            try {
                              await ref
                                  .read(
                                    privacySettingControllerProvider.notifier,
                                  )
                                  .toggle(!isPublic);
                            } catch (error) {
                              if (context.mounted) {
                                AppSnackBar.error(
                                  context,
                                  error is ApiException
                                      ? error.message
                                      : '공개 설정 변경에 실패했습니다.',
                                );
                              }
                            }
                          },
                  ),
                  IconButton(
                    constraints: const BoxConstraints(
                      minWidth: 40,
                      minHeight: 40,
                    ),
                    padding: EdgeInsets.zero,
                    tooltip: '완독 책장 공개 안내',
                    icon: Icon(
                      PhosphorIconsRegular.question,
                      color: AppColors.of(context).controlInactive,
                      size: 18,
                    ),
                    onPressed: () => AppAlert.show(
                      context,
                      title: '완독 책장 공개',
                      message: '공개로 설정하면 다른 사용자가 내 완독 책장을 볼 수 있습니다.',
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 필터 바텀시트 제목줄 오른쪽의 "초기화" 버튼. 검색어는 필터 기준이
/// 아니므로 건드리지 않고 카테고리·태그·명작·난이도만 지운다. 지울 기준이
/// 없으면(활성 필터 0개) 아예 표시하지 않는다.
class _FilterSheetResetButton extends ConsumerWidget {
  const _FilterSheetResetButton({required this.onReset});

  /// 필터 기준 초기화 직후 호출된다. 검색/필터가 바뀌면 결과 구조 자체가
  /// 달라지므로, 이전 스크롤 위치에 남지 않도록 그리드를 맨 위로 되돌린다.
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeCount = ref.watch(
      finishedFilterProvider.select((f) => f.activeCount),
    );
    if (activeCount == 0) return const SizedBox.shrink();
    return TextButton.icon(
      style: TextButton.styleFrom(
        minimumSize: const Size(0, 32),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        foregroundColor: AppColors.of(context).accentForeground,
        backgroundColor: AppColors.of(
          context,
        ).accentSurface.withValues(alpha: 0.4),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      ),
      onPressed: () {
        ref.read(finishedFilterProvider.notifier).resetCriteria();
        onReset();
      },
      icon: const Icon(PhosphorIconsRegular.arrowsClockwise, size: 14),
      label: const Text(
        '초기화',
        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// 완독 탭 검색창 + (기록 포함 토글 / 필터 버튼) 행. 높이는 항상
/// [_kFinishedSearchBarHeight]에 맞춰야 한다. 아이콘 바의 검색 버튼을 누를
/// 때만 트리에 들어왔다 빠지는 방식(스크롤과 무관한 단순 토글)이라
/// `SliverToBoxAdapter`로 감싸 쓴다.
class _FinishedSearchBar extends StatelessWidget {
  const _FinishedSearchBar({
    required this.searchController,
    required this.searchFocusNode,
    required this.onSearchChanged,
    required this.onClearSearch,
    required this.includeRecords,
    required this.onToggleIncludeRecords,
    required this.filterActiveCount,
    required this.onToggleFilterPanel,
  });

  final TextEditingController searchController;
  final FocusNode searchFocusNode;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onClearSearch;
  final bool includeRecords;
  final VoidCallback onToggleIncludeRecords;
  final int filterActiveCount;
  final VoidCallback onToggleFilterPanel;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final recordsToggleColor = includeRecords
        ? colors.textStrong
        : colors.textMuted.withValues(alpha: 0.65);
    return SizedBox(
      height: _kFinishedSearchBarHeight,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 44,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              // 지우기 버튼은 입력이 있을 때만 suffixIcon으로 둔다 — 빈
              // 상태에서도 자리를 잡아 두면 힌트가 그만큼 좁아져 메모·독후감까지
              // 들어간 힌트가 좁은 화면에서 잘린다(입력이 있으면 힌트는
              // 보이지 않으므로 그때만 자리를 내줘도 된다).
              child: ValueListenableBuilder<TextEditingValue>(
                valueListenable: searchController,
                builder: (context, value, _) => TextField(
                  controller: searchController,
                  focusNode: searchFocusNode,
                  onChanged: onSearchChanged,
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: includeRecords
                        ? '제목, 작가, 출판사, 메모, 독후감'
                        : '책 이름, 작가, 출판사 검색',
                    filled: true,
                    fillColor: AppColors.of(context).surfaceSubtle,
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
                      color: AppColors.of(context).textMuted,
                    ),
                    suffixIcon: value.text.isEmpty
                        ? null
                        : IconButton(
                            icon: Icon(
                              PhosphorIconsRegular.x,
                              size: 18,
                              color: AppColors.of(context).textMuted,
                            ),
                            onPressed: onClearSearch,
                          ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 48,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  FilterChip(
                    selected: includeRecords,
                    onSelected: (_) => onToggleIncludeRecords(),
                    showCheckmark: false,
                    label: const Text('기록 포함'),
                    labelStyle: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: recordsToggleColor,
                    ),
                    backgroundColor: colors.surfaceSubtle.withValues(
                      alpha: 0.4,
                    ),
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
                      foregroundColor: AppColors.of(context).textStrong,
                    ),
                    onPressed: onToggleFilterPanel,
                    icon: Icon(
                      filterActiveCount > 0
                          ? PhosphorIconsFill.funnel
                          : PhosphorIconsRegular.funnel,
                      size: 16,
                      color: AppColors.of(context).textStrong,
                    ),
                    label: Text(
                      filterActiveCount > 0 ? '필터 $filterActiveCount' : '필터',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.of(context).textStrong,
                      ),
                    ),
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

class _ScrubBubble extends StatelessWidget {
  const _ScrubBubble({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.of(context).accentFill,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: AppColors.of(context).shadowStrong,
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Text(
        label,
        style: TextStyle(
          color: AppColors.of(context).textStrong,
          fontWeight: FontWeight.bold,
          fontSize: 13,
        ),
      ),
    );
  }
}

class _FinishedBookCard extends StatelessWidget {
  const _FinishedBookCard({required this.book, required this.onTap});

  final BookItem book;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FractionallySizedBox(
            widthFactor: bookshelfGridCoverWidthFactor,
            alignment: AlignmentDirectional.centerStart,
            child: Stack(
              children: [
                BookCover(
                  imageUrl: book.coverImageUrl,
                  title: book.title,
                  useDiskCache: true,
                ),
                if (book.isMasterpiece)
                  Positioned(
                    top: 4,
                    left: 4,
                    child: Container(
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: AppColors.mediaBackdrop.withValues(alpha: 0.35),
                      ),
                      child: const Icon(
                        PhosphorIconsFill.crown,
                        size: 20,
                        color: AppColors.highlightGold,
                      ),
                    ),
                  ),
                // ISBN(공용 book 연결)이 없는 책 표시. 완독 목록 상단
                // "ISBN 미연결 N권" 배너(bulk_isbn_link_banner.dart)로 일괄
                // 연결할 수 있는 대상이라, 표지에서도 바로 눈에 띄게 한다.
                if (book.isbn13 == null)
                  Positioned(
                    top: 4,
                    right: 4,
                    child: Semantics(
                      label: 'ISBN 미연결',
                      child: Icon(
                        PhosphorIconsFill.linkBreak,
                        size: 14,
                        color: AppColors.of(context).error,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(
            book.title,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 12,
              color: AppColors.of(context).textStrong,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          if (book.myRating != null) _StarRow(rating: book.myRating!),
        ],
      ),
    );
  }
}

/// 리스트 모드 한 줄: 표지는 작게(제목 대체용으로만) 두고 제목·작가/출판사·
/// 카테고리/태그를 한눈에 훑어볼 수 있게 구성한다. 태그가 많아도 행 높이가
/// 흔들리지 않도록 태그 줄은 감싸지 않고 가로 스크롤로 흡수한다.
/// 표지 폭(리스트 모드).
const _kFinishedListThumbWidth = 42.0;

class _FinishedBookListRow extends StatelessWidget {
  const _FinishedBookListRow({
    required this.book,
    required this.onTap,
    this.categoryColor,
    this.showDivider = true,
  });

  final BookItem book;
  final VoidCallback onTap;

  /// 카테고리 이름으로 마스터 목록에서 매핑한 실제 카테고리 색(없으면 null).
  final Color? categoryColor;

  /// 그룹(월)의 마지막 행에는 구분선을 그리지 않는다 — 바로 다음이 헤더라
  /// 이중으로 선이 겹쳐 보이지 않도록.
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final author = book.author.displayedAuthorOrNull;
    final publisher = book.publisher != null && book.publisher!.isNotEmpty
        ? book.publisher!
        : null;
    final hasChips = book.category != null || book.tags.isNotEmpty;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);

    final row = InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SizedBox(
              width: _kFinishedListThumbWidth,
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
                        child: Text(
                          book.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                            color: AppColors.of(context).textStrong,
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
                            color: AppColors.of(context).error,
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
                              text: author,
                              style: TextStyle(
                                color: AppColors.of(context).textStrong,
                              ),
                            ),
                          if (author != null && publisher != null)
                            const TextSpan(text: ' · '),
                          if (publisher != null) TextSpan(text: publisher),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.of(context).textMuted,
                      ),
                    ),
                  ],
                  if (hasChips) ...[
                    const SizedBox(height: 6),
                    SizedBox(
                      height: _scaledFinishedListChipRowHeight(textScale),
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        physics: const ClampingScrollPhysics(),
                        children: [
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
      height: _scaledFinishedListRowHeight(textScale),
      child: Stack(
        children: [
          Positioned.fill(child: row),
          if (showDivider)
            Positioned(
              left: _kFinishedListThumbWidth + 12,
              right: 8,
              bottom: 0,
              child: Container(
                height: 1,
                color: _finishedDividerColor(context),
              ),
            ),
        ],
      ),
    );
  }
}

/// 카테고리 알약과 태그 알약 무리 사이를 구분하는 얇은 세로선. 카테고리
/// 알약이 이미 오른쪽에 6dp 여백(`_ListChip`의 margin)을 갖고 있으므로,
/// 여기서는 왼쪽 여백을 더하지 않고 오른쪽에만 같은 6dp를 둬 양옆 간격을
/// 맞춘다.
class _ChipDivider extends StatelessWidget {
  const _ChipDivider();

  @override
  Widget build(BuildContext context) {
    // 가로 스크롤 ListView는 자식에게 세로(cross axis) 방향으로 꽉 찬 tight
    // 제약을 주므로, Container에 height를 직접 줘도 무시되고 항상 부모
    // 높이(22)만큼 늘어난다. Center로 감싸 느슨한 제약을 만들어야 실제
    // 지정한 높이(4)만큼만 짧게 그려진다.
    return Center(
      child: Container(
        width: 1,
        height: 12,
        margin: const EdgeInsets.only(right: 6),
        color: _finishedDividerColor(context),
      ),
    );
  }
}

/// 리스트 행의 카테고리/태그 알약. 카테고리는 실제 카테고리 색(마스터 목록
/// 기준, `reading_tab_view.dart`의 `_CategoryBadge`와 같은 방식 — 배경만
/// 옅게 물들이고 글자색은 그대로 유지)으로 구분하고, 매핑되는 색이 없으면
/// 일반 태그와 같은 중립색으로 보인다.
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

class _StarRow extends StatelessWidget {
  const _StarRow({required this.rating});

  final double rating;

  @override
  Widget build(BuildContext context) {
    final filled = rating.round().clamp(0, 5);
    return Row(
      children: List.generate(
        5,
        (i) => Icon(
          i < filled ? PhosphorIconsFill.star : PhosphorIconsRegular.star,
          size: 12,
          // 완독 목록에 표시되는 별점은 YES24 회원 평점이 아니라 서비스 안에서
          // 직접 기록한 "내 평점"이라 아이덴티티 컬러로 구분한다.
          color: i < filled
              ? AppColors.of(context).accentGraphic
              : AppColors.of(context).border,
        ),
      ),
    );
  }
}
