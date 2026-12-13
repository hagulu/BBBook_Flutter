import 'dart:async';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/policy/attachment_limit_policy.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/image/widgets/shared_image_viewer.dart';
import '../../../shared/widgets/app_bar_title.dart';
import '../../../shared/widgets/ai_generating_view.dart';
import '../../../shared/widgets/app_confirm.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../../shared/widgets/app_state_view.dart';
import '../../../shared/widgets/community_content.dart';
import '../../../shared/widgets/record_dialog_shell.dart';
import '../../../shared/widgets/app_snackbar.dart';
import '../../auth/providers/auth_access_providers.dart';
import '../../book_reflection/models/book_reflection.dart';
import '../../book_reflection/providers/book_reflection_providers.dart';
import '../../book_reflection/screens/book_reflection_detail_screen.dart';
import '../../book_reflection/screens/book_reflection_editor_screen.dart';
import '../../discussion/utils/discussion_date.dart';
import '../../storage_mode/data/storage_mode_store.dart';
import '../../storage_mode/providers/storage_mode_providers.dart';
import '../models/book_note.dart';
import '../providers/book_note_providers.dart';
import '../services/note_memo_image_store.dart';
import '../utils/memo_highlight.dart';
import 'widgets/book_note_memo_sheet.dart';
import 'widgets/book_note_refresh_indicator.dart';
import 'widgets/note_memos_skeleton.dart';

class BookNoteDetailScreen extends ConsumerStatefulWidget {
  const BookNoteDetailScreen({
    super.key,
    required this.ownerUserId,
    required this.userBookId,
    required this.bookTitle,
    this.noteId,
    this.openMemoComposerOnStart = false,
    this.instant = false,
    this.focusMemoId,
  });

  final int ownerUserId;
  final int userBookId;
  final String bookTitle;
  final int? noteId;

  /// 기존 노트가 준비되면 메모 작성 시트를 한 번 곧바로 띄운다("메모 작성" 바로
  /// 가기용). 시트를 닫으면 노트 상세에 머문다.
  final bool openMemoComposerOnStart;

  /// 홈 화면 위젯 바로 가기로 열렸으면 시작 메모 시트도 애니메이션 없이 띄운다.
  final bool instant;

  /// 지정하면 처음 열 때 맨 아래(최신 메모) 대신 이 메모가 화면 가운데
  /// 부근에 오도록 이동한다(통합 검색의 노트 결과에서 진입).
  final int? focusMemoId;

  @override
  ConsumerState<BookNoteDetailScreen> createState() =>
      _BookNoteDetailScreenState();
}

class _BookNoteDetailScreenState extends ConsumerState<BookNoteDetailScreen> {
  late final TextEditingController _titleController;
  late final FocusNode _titleFocusNode;
  late final ScrollController _scrollController;
  late final BookNoteDetailArgs _args;
  bool _titleInitialized = false;
  bool _importantOnly = false;
  bool _isSavingMemo = false;
  bool _isGeneratingAiReflection = false;
  bool _allowPop = false;

  /// 진행 중인 제목 저장 수. 0이고 제목을 편집 중이 아니면 저장할 것이 없어 바로
  /// 닫아도 된다.
  int _titleSavesInFlight = 0;

  /// 저장할 제목이 없고 저장·생성 중도 아니면 확인 절차(제목 저장) 없이 바로 닫힌다 —
  /// 뒤로 가기뿐 아니라 위젯 진입처럼 위 화면을 정리할 때도 이 화면을 닫을 수 있다.
  bool get _canPopImmediately =>
      !_titleFocusNode.hasFocus &&
      _titleSavesInFlight == 0 &&
      !_isSavingMemo &&
      !_isGeneratingAiReflection &&
      !_isClosing;
  bool _isClosing = false;
  bool _scrolledToInitialPosition = false;
  bool _composerLaunchedOnStart = false;
  final _lastMemoKey = GlobalKey();
  // 특정 메모로 이동할 때만([BookNoteDetailScreen.focusMemoId]) 메모마다 키를
  // 달아, 지금 만들어진 메모들의 순번 범위로 대상이 위/아래 어느 쪽인지 안다.
  final _memoKeys = <int, GlobalKey>{};

  /// 지금 목록에 그려진 메모들과, 꾹 눌러 끌고 있는 메모의 ID. 드래그
  /// 프록시는 이 값으로 키 없는 새 항목을 만들고(스크롤용 GlobalKey가 목록과
  /// 겹치지 않게), 놓을 때는 끄는 사이 목록이 바뀌었는지 확인한다.
  List<BookNoteMemo> _shownMemos = const [];
  int? _draggingMemoId;

  /// 검색에서 고른 메모 강조를 아직 보여주지 않았는지. 한 번 재생되면(또는
  /// 재생 중 화면 밖으로 밀려나면) 꺼서, 다시 스크롤해 와도 또 뜨지 않는다.
  late bool _focusFlashPending = widget.focusMemoId != null;
  int _autoScrollGeneration = 0;
  Future<void> _titleSaveChain = Future.value();

  @override
  void initState() {
    super.initState();
    _args = BookNoteDetailArgs(
      ownerUserId: widget.ownerUserId,
      userBookId: widget.userBookId,
      noteId: widget.noteId,
    );
    _titleController = TextEditingController();
    _titleFocusNode = FocusNode()..addListener(_onTitleFocusChanged);
    _scrollController = ScrollController();
    if (widget.noteId == null) _titleInitialized = true;
    ref.listenManual(bookNoteDetailProvider(_args), (_, next) {
      if (next case AsyncData(:final value)) {
        if (widget.noteId == null || value.note != null) {
          _scheduleInitialScrollToBottom();
        }
      }
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    _autoScrollGeneration++;
    _titleFocusNode.removeListener(_onTitleFocusChanged);
    _titleFocusNode.dispose();
    _titleController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final asyncDetail = ref.watch(bookNoteDetailProvider(_args));
    final detail = asyncDetail.valueOrNull;
    // 동기화로 provider가 다시 읽히는 동안(이전 값을 가진 AsyncLoading)에도
    // 기존 내용을 유지한다 — 로딩 표시로 바꾸면 스크롤 뷰가 새로 만들어져
    // 목록이 맨 위로 돌아간다.
    final shownDetail = asyncDetail.when(
      skipLoadingOnReload: true,
      data: (value) => value,
      error: (_, _) => null,
      loading: () => null,
    );
    final hasNote = shownDetail?.note != null;
    final canEditNote =
        shownDetail != null && (widget.noteId == null || hasNote);
    final aiFeaturesEnabled =
        ref.watch(canUseAccountFeaturesProvider) &&
        ref.watch(storageModeProvider).valueOrNull == StorageMode.server;
    if (detail?.note != null) {
      final syncedTitle = detail!.note!.title ?? '';
      if (!_titleInitialized ||
          (!_titleFocusNode.hasFocus &&
              _titleSavesInFlight == 0 &&
              _titleController.text != syncedTitle)) {
        _titleController.text = syncedTitle;
        _titleInitialized = true;
      }
    }

    return PopScope<void>(
      canPop: _allowPop || _canPopImmediately,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) unawaited(_closeScreen());
      },
      child: Scaffold(
        appBar: AppBar(
          title: AppBarTitle(widget.bookTitle),
          backgroundColor: AppColors.of(context).pageBackground,
          foregroundColor: AppColors.of(context).textStrong,
          elevation: 0,
          actions: [
            if (aiFeaturesEnabled && hasNote && shownDetail!.memos.isNotEmpty)
              IconButton(
                onPressed: _isSavingMemo ? null : _createAiReflection,
                tooltip: 'AI로 독후감 만들기',
                icon: Icon(
                  PhosphorIconsFill.sparkle,
                  color: AppColors.of(context).accentForeground,
                ),
              ),
            if (hasNote)
              IconButton(
                onPressed: _isSavingMemo ? null : _deleteNote,
                tooltip: '노트 삭제',
                icon: const Icon(PhosphorIconsRegular.trash),
              ),
          ],
        ),
        body: Stack(
          children: [
            if (shownDetail != null)
              canEditNote ? _buildContent(shownDetail) : const _NoteNotFound()
            else if (asyncDetail.hasError)
              CommunityContentErrorState(
                error: asyncDetail.error,
                message: '노트를 불러오지 못했습니다.',
                onRetry: () => ref.invalidate(bookNoteDetailProvider(_args)),
              )
            else
              const Positioned.fill(
                child: AppSkeletonBody(
                  padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: EdgeInsets.symmetric(vertical: 10),
                        child: AppSkeletonLine(widthFactor: 0.5, height: 18),
                      ),
                      SizedBox(height: 4),
                      NoteMemosSkeleton(),
                    ],
                  ),
                ),
              ),
            if (canEditNote)
              Positioned(
                left: 16,
                bottom: 16 + MediaQuery.paddingOf(context).bottom,
                child: FilterChip(
                  selected: _importantOnly,
                  showCheckmark: false,
                  onSelected: (selected) {
                    _autoScrollGeneration++;
                    setState(() => _importantOnly = selected);
                  },
                  avatar: Icon(
                    PhosphorIconsRegular.highlighter,
                    size: 16,
                    color: _importantOnly
                        ? AppColors.of(context).textStrong
                        : AppColors.of(context).textMuted,
                  ),
                  label: const Text('강조 메모만'),
                  selectedColor: AppColors.of(context).highlightGoldSurface,
                  backgroundColor: AppColors.of(context).surface,
                  side: BorderSide(color: AppColors.of(context).border),
                  elevation: 3,
                  labelStyle: TextStyle(
                    color: AppColors.of(context).textBody,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
          ],
        ),
        floatingActionButton: canEditNote
            ? FloatingActionButton(
                onPressed: _isSavingMemo ? null : _addMemo,
                tooltip: '메모 빠르게 추가',
                shape: const CircleBorder(),
                backgroundColor: _isSavingMemo
                    ? AppColors.of(context).surfaceSubtle
                    : AppColors.of(context).accentFill,
                foregroundColor: AppColors.of(context).textStrong,
                child: _isSavingMemo
                    ? SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.of(context).textStrong,
                        ),
                      )
                    : const Icon(PhosphorIconsRegular.plus),
              )
            : null,
      ),
    );
  }

  Widget _buildContent(BookNoteDetail detail) {
    final visibleMemos = _importantOnly
        ? detail.memos.where((memo) => memo.isImportant).toList(growable: false)
        : detail.memos;
    _shownMemos = visibleMemos;
    return BookNoteRefreshIndicator(
      child: NotificationListener<ScrollStartNotification>(
        onNotification: (notification) {
          if (notification.dragDetails != null) _autoScrollGeneration++;
          return false;
        },
        child: CustomScrollView(
          controller: _scrollController,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
              sliver: SliverList.list(
                children: [
                  TextField(
                    controller: _titleController,
                    focusNode: _titleFocusNode,
                    maxLength: 255,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => unawaited(_saveTitle()),
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: AppColors.of(context).textStrong,
                    ),
                    decoration: const InputDecoration(
                      hintText: '제목을 입력하세요 (선택)',
                      fillColor: Colors.transparent,
                      contentPadding: EdgeInsets.symmetric(vertical: 10),
                      counterText: '',
                    ),
                  ),
                ],
              ),
            ),
            if (visibleMemos.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: AppStateView.empty(
                  title: _importantOnly ? '강조한 메모가 없어요' : '아직 메모가 없어요',
                  description: _importantOnly
                      ? '강조 표시를 한 메모가 여기에 모여요.'
                      : '요약, 발췌, 생각, 사진을 차곡차곡 남겨 보세요.',
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                // 메모를 꾹 누르면 집어 들어 위아래로 옮길 수 있다. 강조 메모만
                // 보는 중에는 일부 메모만 보여 옮길 자리가 모호하므로 막는다.
                sliver: SliverReorderableList(
                  itemCount: visibleMemos.length,
                  onReorderStart: (index) {
                    _draggingMemoId = visibleMemos[index].id;
                    unawaited(HapticFeedback.mediumImpact());
                  },
                  onReorderItem: (oldIndex, newIndex) =>
                      unawaited(_reorderMemo(oldIndex, newIndex)),
                  proxyDecorator: _memoDragProxy,
                  itemBuilder: (context, index) {
                    final memo = visibleMemos[index];
                    final item = KeyedSubtree(
                      key: widget.focusMemoId == null
                          ? null
                          : _memoKeys.putIfAbsent(memo.id, GlobalKey.new),
                      child: BookNoteMemoTimelineItem(
                        memo: memo,
                        flash:
                            _focusFlashPending && memo.id == widget.focusMemoId,
                        onFlashDone: _onFocusFlashDone,
                        showDivider: index < visibleMemos.length - 1,
                        dragIndex: index,
                        dragEnabled: !_importantOnly && !_isSavingMemo,
                        onTap:
                            memo.type == BookNoteMemoType.photo && memo.hasImage
                            ? () => _showPhotoMemo(
                                memo,
                                totalMemoCount: detail.memos.length,
                              )
                            : () => _showMemoActions(
                                memo,
                                totalMemoCount: detail.memos.length,
                              ),
                      ),
                    );
                    return KeyedSubtree(
                      key: ValueKey(memo.id),
                      child: KeyedSubtree(
                        key: index == visibleMemos.length - 1
                            ? _lastMemoKey
                            : null,
                        child: item,
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// 집어 든 메모는 본문만 배경을 깔고 살짝 띄워, 목록 위에 떠서 움직이는
  /// 것으로 보이게 한다([BookNoteMemoTimelineItem]이 [_MemoDragProxyScope]를
  /// 보고 아래 구분선 영역을 비운다). 목록 항목([child])을 그대로 쓰지 않고
  /// 키 없는 항목을 새로 만든다 — 항목 안의 스크롤용 GlobalKey가 프록시로
  /// 복제되면, 끄는 중에 목록이 갱신될 때 같은 키를 두 곳이 쓰게 된다.
  Widget _memoDragProxy(Widget child, int index, Animation<double> animation) {
    final memos = _shownMemos;
    final memo =
        memos.where((memo) => memo.id == _draggingMemoId).firstOrNull ??
        (index < memos.length ? memos[index] : null);
    if (memo == null) return const SizedBox.shrink();
    return Material(
      type: MaterialType.transparency,
      child: _MemoDragProxyScope(
        animation: animation,
        child: BookNoteMemoTimelineItem(
          memo: memo,
          showDivider: index < memos.length - 1,
          onTap: null,
        ),
      ),
    );
  }

  /// [newIndex]는 옮긴 뒤 목록 기준이다(`onReorderItem`이 이미 보정해 준다).
  /// 끄는 사이 동기화 등으로 목록이 바뀌어 [oldIndex] 자리에 다른 메모가
  /// 있으면 엉뚱한 메모를 옮기지 않도록 취소한다.
  Future<void> _reorderMemo(int oldIndex, int newIndex) async {
    final memoId = _draggingMemoId;
    _draggingMemoId = null;
    if (memoId == null ||
        _importantOnly ||
        _isSavingMemo ||
        newIndex == oldIndex) {
      return;
    }
    final shown = _shownMemos;
    if (oldIndex >= shown.length || shown[oldIndex].id != memoId) return;
    try {
      await ref
          .read(bookNoteDetailProvider(_args).notifier)
          .moveNoteMemo(memoId, newIndex);
    } catch (error) {
      developer.log(
        '[메모 순서 변경] noteId=${widget.noteId} result=FAIL '
        'reason=${error.runtimeType}',
      );
      if (mounted) AppSnackBar.error(context, '메모 순서를 바꾸지 못했습니다.');
    }
  }

  /// 강조가 끝나거나 도중에 목록에서 빠질 때 불린다(위젯 정리 중일 수 있어
  /// 다음 프레임에 반영한다).
  void _onFocusFlashDone() {
    if (!_focusFlashPending) return;
    _focusFlashPending = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  }

  void _scheduleInitialScrollToBottom() {
    if (_scrolledToInitialPosition) return;
    _scrolledToInitialPosition = true;
    final focusMemoId = widget.focusMemoId;
    if (focusMemoId != null) {
      unawaited(_scrollToMemo(focusMemoId));
      return;
    }
    unawaited(_scrollToBottom().then((_) => _launchComposerOnStartOnce()));
  }

  /// [memoId] 메모가 화면 가운데 부근에 오도록 이동한다. 목록은 화면 근처
  /// 항목만 만들기 때문에(SliverList) 대상이 아직 만들어지지 않았으면, 먼저
  /// 메모 순번 비율로 가늠한 위치로 한 번 옮기고, 그 뒤로는 지금 만들어진
  /// 메모들의 순번 범위로 대상 방향을 정해 한 화면보다 조금 짧게씩 그 방향으로만
  /// 옮긴다(만들어지는 범위가 이어지므로 대상을 건너뛰거나 되돌아가지 않는다).
  /// 대상이 만들어지면 [Scrollable.ensureVisible]로 가운데에 맞춘다. 그사이
  /// 사용자가 직접 스크롤하면 멈춘다. 메모가 사라졌으면 맨 아래로 간다.
  Future<void> _scrollToMemo(int memoId) async {
    final generation = ++_autoScrollGeneration;
    var estimated = false;
    // 프레임마다 한 번 옮기므로 상한은 넉넉히 두되 무한 예약은 하지 않는다.
    for (var attempt = 0; attempt < 240; attempt++) {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted ||
          generation != _autoScrollGeneration ||
          ModalRoute.of(context)?.isCurrent != true ||
          !_scrollController.hasClients) {
        return;
      }
      final position = _scrollController.position;
      if (!position.hasContentDimensions) continue;
      final memos = ref.read(bookNoteDetailProvider(_args)).valueOrNull?.memos;
      final targetIndex = memos?.indexWhere((memo) => memo.id == memoId) ?? -1;
      if (memos == null || targetIndex < 0) {
        unawaited(_scrollToBottom());
        return;
      }
      final targetContext = _memoKeys[memoId]?.currentContext;
      if (targetContext != null && targetContext.mounted) {
        await Scrollable.ensureVisible(
          targetContext,
          alignment: 0.5,
          duration: Duration.zero,
        );
        return;
      }
      if (!estimated) {
        estimated = true;
        final ratio = memos.length <= 1
            ? 0.0
            : targetIndex / (memos.length - 1);
        _scrollController.jumpTo(position.maxScrollExtent * ratio);
        continue;
      }
      int? firstBuilt;
      int? lastBuilt;
      for (var i = 0; i < memos.length; i++) {
        if (_memoKeys[memos[i].id]?.currentContext == null) continue;
        firstBuilt ??= i;
        lastBuilt = i;
      }
      // 만들어진 메모가 없으면(레이아웃 전) 다음 프레임에 다시 본다.
      if (firstBuilt == null || lastBuilt == null) continue;
      final step = position.viewportDimension * 0.9;
      final next = (position.pixels + (targetIndex < firstBuilt ? -step : step))
          .clamp(position.minScrollExtent, position.maxScrollExtent);
      // 끝에 닿아 더 옮길 수 없으면 멈춘다.
      if ((next - position.pixels).abs() < 0.5) return;
      _scrollController.jumpTo(next);
    }
  }

  /// "최신 노트에 메모 쓰기" 바로 가기로 들어왔을 때 최신 메모로 이동한 뒤 작성 시트를 한 번만
  /// 연다. 시트를 먼저 띄우면 초기 이동이 현재 화면이 아니라는 이유로 중단되므로
  /// 이동이 끝난 뒤에 연다. 그사이 화면을 떠났거나 노트가 사라졌으면 열지 않는다.
  Future<void> _launchComposerOnStartOnce() async {
    if (!widget.openMemoComposerOnStart || _composerLaunchedOnStart) return;
    // 이동으로 바뀐 레이아웃이 한 프레임 그려진 뒤에 연다.
    await WidgetsBinding.instance.endOfFrame;
    // 그사이 화면을 떠났거나(뒤로가기로 제목을 저장하는 중 포함) 저장 중이면 열지
    // 않는다.
    if (!mounted || _isClosing || _isSavingMemo) return;
    if (ModalRoute.of(context)?.isCurrent != true) return;
    // 기존 노트는 노트가 확인될 때만 연다(사라졌으면 열지 않는다). 새 노트는 첫 메모를
    // 저장할 때 만들어지므로 상세 상태만 준비되면 열고, 시트를 취소해도 빈 노트가
    // 남지 않는다.
    final detail = ref.read(bookNoteDetailProvider(_args)).valueOrNull;
    if (detail == null || (widget.noteId != null && detail.note == null)) {
      return;
    }
    _composerLaunchedOnStart = true;
    await _addMemo(animate: !widget.instant);
  }

  /// 새 메모는 목록 맨 아래(최신)에 추가되므로, 추가 직후 애니메이션 없이
  /// 바로 아래로 이동해 방금 추가한 메모가 보이게 한다.
  void _scrollToNewestMemo() {
    unawaited(_scrollToBottom());
  }

  Future<void> _scrollToBottom() async {
    final generation = ++_autoScrollGeneration;
    // 화면 비노출·레이아웃 정체 등의 경우에도 프레임을 무한 예약하지 않는다.
    for (var attempt = 0; attempt < 32; attempt++) {
      // 새 메모 반영과 직전 이동으로 새로 보이는 항목의 레이아웃을 기다린다.
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted ||
          generation != _autoScrollGeneration ||
          ModalRoute.of(context)?.isCurrent != true ||
          !_scrollController.hasClients) {
        return;
      }
      final position = _scrollController.position;
      if (!position.hasContentDimensions) continue;
      // SliverList의 maxScrollExtent는 마지막 항목이 배치되기 전까지
      // 추정값이다. 그 값에 도착한 것만으로 이동을 끝내지 않는다.
      final memos = ref.read(bookNoteDetailProvider(_args)).valueOrNull?.memos;
      final hasVisibleMemos =
          memos?.any((memo) => !_importantOnly || memo.isImportant) ?? false;
      final lastMemoIsBuilt =
          !hasVisibleMemos || _lastMemoKey.currentContext != null;
      if (lastMemoIsBuilt && position.extentAfter <= 0.5) return;
      _scrollController.jumpTo(position.maxScrollExtent);
    }
  }

  void _onTitleFocusChanged() {
    if (!_titleFocusNode.hasFocus) unawaited(_saveTitle());
    // 편집 여부가 바뀌면 바로 닫아도 되는지([_canPopImmediately])도 바뀐다.
    if (mounted) setState(() {});
  }

  Future<void> _closeScreen() async {
    // 생성·저장 중에는 전체 로딩 오버레이/버튼 스피너가 이미 진행 상태를
    // 보여주므로, 안내 없이 닫기만 막는다.
    if (_isClosing || _isGeneratingAiReflection || _isSavingMemo) return;
    _isClosing = true;
    await _saveTitle();
    if (!mounted) return;
    setState(() => _allowPop = true);
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) Navigator.of(context).pop();
  }

  Future<bool> _saveTitle({bool createWhenEmpty = false}) async {
    final title = _titleController.text.trim();
    if (mounted) setState(() => _titleSavesInFlight++);
    final save = _titleSaveChain
        .then((_) => _performTitleSave(title, createWhenEmpty: createWhenEmpty))
        .whenComplete(() {
          if (mounted) setState(() => _titleSavesInFlight--);
        });
    _titleSaveChain = save.then<void>((_) {}, onError: (_) {});
    return save;
  }

  Future<bool> _performTitleSave(
    String title, {
    required bool createWhenEmpty,
  }) async {
    if (!mounted) return false;
    final currentNote = ref
        .read(bookNoteDetailProvider(_args))
        .valueOrNull
        ?.note;
    if (title.isEmpty && currentNote == null && !createWhenEmpty) {
      return false;
    }
    try {
      await ref
          .read(bookNoteDetailProvider(_args).notifier)
          .saveTitle(title.isEmpty ? null : title);
      return true;
    } catch (_) {
      return false;
    }
  }

  int get _currentImageMemoCount {
    final memos = ref.read(bookNoteDetailProvider(_args)).valueOrNull?.memos;
    return memos?.where((memo) => memo.countsTowardNoteImageLimit).length ?? 0;
  }

  Future<void> _addMemo({bool animate = true}) async {
    var generatedAiMemos = false;
    final aiFeaturesEnabled =
        ref.read(canUseAccountFeaturesProvider) &&
        ref.read(storageModeProvider).valueOrNull == StorageMode.server;
    final draft = await showBookNoteMemoQuickComposer(
      context,
      attachmentLimitPolicy: ref.read(attachmentLimitPolicyProvider),
      currentImageMemoCount: _currentImageMemoCount,
      animate: animate,
      aiMemoEnabled: aiFeaturesEnabled,
      onGenerateAiMemos: aiFeaturesEnabled
          ? (text) async {
              await _generateAiMemos(text);
              generatedAiMemos = true;
            }
          : null,
    );
    // AI 콜백은 작성 화면이 떠 있는 동안 실행된다. 목록이 다시 보이는
    // 빠른 작성 시트 종료 후에 이동해야 최신 항목을 레이아웃할 수 있다.
    if (mounted && generatedAiMemos) _scrollToNewestMemo();
    if (draft == null || !mounted) return;
    if (!await _saveTitle(createWhenEmpty: true)) {
      if (mounted) AppSnackBar.error(context, '노트를 준비하지 못했습니다.');
      return;
    }
    if (!mounted) return;
    await _saveMemo(() {
      return ref
          .read(bookNoteDetailProvider(_args).notifier)
          .createNoteMemo(draft);
    });
    _scrollToNewestMemo();
  }

  /// [BookNoteAiMemoComposerScreen]이 그대로 호출하는 콜백이다 — 그 화면은
  /// 입력/로딩 표시만 책임지고, 실제 API 호출과 노트 준비(신규 노트 작성
  /// 흐름 재사용)는 여기서 처리한다. 실패하면 그대로 예외를 던져 그 화면이
  /// 입력 내용을 지우지 않고 오류만 보여주게 한다.
  Future<void> _generateAiMemos(String text) async {
    await ref.read(bookNoteDetailProvider(_args).notifier).createAiMemos(text);
  }

  Future<void> _createAiReflection() async {
    if (_isSavingMemo || _isGeneratingAiReflection) return;
    final confirmed = await AppConfirm.show(
      context,
      title: 'AI로 독후감 만들기',
      message: '이 노트의 메모를 바탕으로 AI가 독후감을 생성합니다. 계속할까요?',
      confirmText: '생성',
    );
    if (!confirmed || !mounted) return;

    // 별도 생성 상태로 작업이 끝날 때까지 이 화면을 닫지 못하게 막는다 —
    // 그러지 않으면 대기 중 시스템 뒤로 가기로 화면이 사라진 뒤 응답이
    // 도착했을 때 `AppAiLoading.hide()`를 부를 대상이 없어 전역 로딩
    // 차단막이 다음 화면까지 계속 남는다. try/finally로 성공·실패·중간
    // dispose 어느 경로든 hide()가 정확히 한 번만 실행되게 한다.
    setState(() => _isGeneratingAiReflection = true);
    AppAiLoading.show(context, message: 'AI 독후감 생성 중');
    BookReflectionAiDraft? draft;
    try {
      final bookNoteRepository = ref.read(bookNoteRepositoryProvider);
      final serverUserBookId = await bookNoteRepository.resolveServerUserBookId(
        widget.userBookId,
      );
      final noteId = ref
          .read(bookNoteDetailProvider(_args))
          .valueOrNull
          ?.note
          ?.id;
      final serverNoteId = noteId == null
          ? null
          : await bookNoteRepository.ensureNoteSyncedServerId(noteId);
      if (serverUserBookId == null || serverNoteId == null) {
        throw const ApiException('노트를 서버와 동기화하지 못했습니다. 네트워크 연결을 확인해 주세요.');
      }
      draft = await ref
          .read(bookReflectionRepositoryProvider)
          .generateAiDraft(
            serverUserBookId: serverUserBookId,
            serverNoteId: serverNoteId,
          );
    } on ApiException catch (error) {
      if (mounted) AppSnackBar.error(context, error.message);
    } catch (_) {
      if (mounted) AppSnackBar.error(context, '독후감을 생성하지 못했습니다.');
    } finally {
      AppAiLoading.hide();
      if (mounted) setState(() => _isGeneratingAiReflection = false);
    }
    if (draft == null || !mounted) return;

    // 이 API는 초안만 반환하고 아무 것도 저장하지 않는다(api-doc) — 아직
    // 저장되지 않은 "신규 작성" 상태로 에디터를 열어, 사용자가 저장을
    // 눌러야만 일반 생성 흐름(reflectionId: null)으로 실제 독후감이
    // 만들어진다. 저장 없이 닫으면(팝값 null) 그대로 이 노트 화면으로
    // 돌아온다.
    final savedReflectionId = await Navigator.of(context).push<int>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => BookReflectionEditorScreen(
          ownerUserId: widget.ownerUserId,
          userBookId: widget.userBookId,
          bookTitle: widget.bookTitle,
          initialDraftTitle: draft!.title,
          initialDraftContentJson: draft.contentJson,
        ),
      ),
    );
    if (savedReflectionId == null || !mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => BookReflectionDetailScreen(
          ownerUserId: widget.ownerUserId,
          userBookId: widget.userBookId,
          bookTitle: widget.bookTitle,
          reflectionId: savedReflectionId,
        ),
      ),
    );
  }

  Future<void> _editMemo(BookNoteMemo memo) async {
    final draft = await showBookNoteMemoEditor(
      context,
      initialMemo: memo,
      attachmentLimitPolicy: ref.read(attachmentLimitPolicyProvider),
      currentImageMemoCount: _currentImageMemoCount,
    );
    if (draft == null || !mounted) return;
    await _saveMemo(() {
      return ref
          .read(bookNoteDetailProvider(_args).notifier)
          .updateNoteMemo(memo.id, draft);
    });
  }

  Future<void> _showMemoActions(
    BookNoteMemo memo, {
    required int totalMemoCount,
  }) async {
    if (_isSavingMemo) return;
    final action = await showModalBottomSheet<_NoteMemoAction>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      // 복사할 내용이 없는 메모(이미지가 아직 연결되지 않은 사진 메모 등)는
      // 눌러도 아무 일도 일어나지 않으므로 복사 항목 자체를 숨긴다.
      builder: (context) => _NoteMemoActionSheet(
        canCopy: _copyableMemoText(memo).trim().isNotEmpty,
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case _NoteMemoAction.edit:
        await _editMemo(memo);
      case _NoteMemoAction.copy:
        await _copyMemo(memo);
      case _NoteMemoAction.insertAbove:
        await _insertMemo(memo, MemoInsertDirection.above);
      case _NoteMemoAction.insertBelow:
        await _insertMemo(memo, MemoInsertDirection.below);
      case _NoteMemoAction.delete:
        await _deleteMemo(memo, totalMemoCount: totalMemoCount);
    }
  }

  /// [anchor] 메모의 바로 위/아래에 새 메모를 작성해 끼워 넣는다. 기존 메모가
  /// 있는 노트라 제목 저장(노트 준비)은 필요 없고, AI 메모 생성은 여러 건을
  /// 한꺼번에 끝에 붙이는 기능이라 이 흐름에서는 띄우지 않는다.
  Future<void> _insertMemo(
    BookNoteMemo anchor,
    MemoInsertDirection direction,
  ) async {
    final draft = await showBookNoteMemoQuickComposer(
      context,
      attachmentLimitPolicy: ref.read(attachmentLimitPolicyProvider),
      currentImageMemoCount: _currentImageMemoCount,
    );
    if (draft == null || !mounted) return;
    BookNoteMemo? created;
    await _saveMemo(() async {
      created = await ref
          .read(bookNoteDetailProvider(_args).notifier)
          .createNoteMemo(
            draft,
            insertAt: MemoInsertPosition(
              anchorMemoId: anchor.id,
              direction: direction,
            ),
          );
    });
    final createdId = created?.id;
    if (createdId != null && mounted) unawaited(_scrollToMemo(createdId));
  }

  Future<void> _showPhotoMemo(
    BookNoteMemo memo, {
    required int totalMemoCount,
  }) async {
    if (_isSavingMemo) return;
    final action = await showSharedImageViewer(
      context,
      image: _MemoPhotoImage(memo: memo, fit: BoxFit.contain),
      showActions: true,
    );
    if (!mounted || action == null) return;
    switch (action) {
      case SharedImageViewerAction.edit:
        await _editMemo(memo);
      case SharedImageViewerAction.delete:
        await _deleteMemo(memo, totalMemoCount: totalMemoCount);
    }
  }

  Future<void> _copyMemo(BookNoteMemo memo) async {
    // 화면(_MemoRichText)은 앞뒤 공백·줄바꿈을 그대로 표시하므로, 복사
    // 가능 여부 판단에만 trim()을 쓰고 실제로 복사하는 값은 마크업만
    // 제거한 원문을 그대로 둔다.
    final content = _copyableMemoText(memo);
    if (content.trim().isEmpty) return;
    try {
      await Clipboard.setData(ClipboardData(text: content));
      developer.log(
        '[메모 복사] noteMemoId=${memo.id} target=clipboard result=SUCCESS',
      );
      if (mounted) AppSnackBar.success(context, '메모를 복사했습니다.');
    } catch (error, stackTrace) {
      developer.log(
        '[메모 복사] noteMemoId=${memo.id} target=clipboard '
        'result=FAIL reason=clipboard_write_error',
        error: error,
        stackTrace: stackTrace,
      );
      if (mounted) AppSnackBar.error(context, '메모를 복사하지 못했습니다.');
    }
  }

  Future<void> _saveMemo(Future<void> Function() save) async {
    setState(() => _isSavingMemo = true);
    try {
      await save();
    } catch (error) {
      // 사진 형식/용량 거절(FileSystemException.message)처럼 원인이 분명한
      // 경우는 그대로 보여준다 — "저장하지 못했습니다"만으로는 사용자가
      // 사진을 바꿔야 하는지조차 알 수 없다.
      //
      // 노트 이미지 한도 초과는 편집 화면을 여는 시점의 스냅샷 개수로 먼저
      // 막지만, 그 사이 동기화가 다른 기기의 사진 메모를 반영했다면
      // 실제 로컬 쓰기 트랜잭션에서 뒤늦게 걸릴 수 있다([BookNoteDao]).
      final reason = switch (error) {
        FileSystemException(:final message) when message.isNotEmpty => message,
        NoteImageLimitExceededException() =>
          ref.read(attachmentLimitPolicyProvider).noteImageLimitMessage,
        _ => null,
      };
      if (mounted) {
        AppSnackBar.error(context, reason ?? '메모를 저장하지 못했습니다.');
      }
    } finally {
      if (mounted) setState(() => _isSavingMemo = false);
    }
  }

  Future<void> _deleteMemo(
    BookNoteMemo memo, {
    required int totalMemoCount,
  }) async {
    final isLast = totalMemoCount == 1;
    final confirmed = await AppConfirm.show(
      context,
      title: '메모 삭제',
      message: isLast ? '마지막 메모를 삭제하면 이 노트도 함께 사라집니다. 삭제할까요?' : '이 메모를 삭제할까요?',
      confirmText: '삭제',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    try {
      final noteWasDeleted = await ref
          .read(bookNoteDetailProvider(_args).notifier)
          .deleteNoteMemo(memo.id);
      if (!mounted) return;
      if (noteWasDeleted) {
        _isClosing = true;
        setState(() => _allowPop = true);
        await WidgetsBinding.instance.endOfFrame;
        if (mounted) Navigator.of(context).pop();
      }
    } catch (_) {
      if (mounted) AppSnackBar.error(context, '메모를 삭제하지 못했습니다.');
    }
  }

  Future<void> _deleteNote() async {
    if (_isSavingMemo) return;
    final confirmed = await AppConfirm.show(
      context,
      title: '노트 삭제',
      message: '이 노트와 모든 메모를 삭제할까요?',
      confirmText: '삭제',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    setState(() => _isSavingMemo = true);
    try {
      await ref.read(bookNoteDetailProvider(_args).notifier).deleteNote();
      if (!mounted) return;
      _isClosing = true;
      setState(() => _allowPop = true);
      await WidgetsBinding.instance.endOfFrame;
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) AppSnackBar.error(context, '노트를 삭제하지 못했습니다.');
    } finally {
      if (mounted) setState(() => _isSavingMemo = false);
    }
  }
}

enum _NoteMemoAction { copy, insertAbove, insertBelow, edit, delete }

/// 클립보드에 복사할 메모 본문(강조 마크업 제거). 복사 항목 표시 여부와 실제
/// 복사 가능 여부가 같은 기준을 쓰도록 한 곳에서 만든다.
String _copyableMemoText(BookNoteMemo memo) =>
    stripMemoHighlightMarkup(memo.content);

class _NoteMemoActionSheet extends StatelessWidget {
  const _NoteMemoActionSheet({required this.canCopy});

  final bool canCopy;

  @override
  Widget build(BuildContext context) {
    return RecordDialogShell(
      title: '메모',
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (canCopy) ...[
            RecordDialogActionTile(
              icon: PhosphorIconsRegular.copy,
              label: '복사',
              onTap: () => Navigator.of(context).pop(_NoteMemoAction.copy),
            ),
            const SizedBox(height: 8),
          ],
          RecordDialogActionTile(
            icon: PhosphorIconsRegular.rowsPlusTop,
            label: '위에 메모 추가',
            onTap: () => Navigator.of(context).pop(_NoteMemoAction.insertAbove),
          ),
          const SizedBox(height: 8),
          RecordDialogActionTile(
            icon: PhosphorIconsRegular.rowsPlusBottom,
            label: '아래에 메모 추가',
            onTap: () => Navigator.of(context).pop(_NoteMemoAction.insertBelow),
          ),
          const SizedBox(height: 8),
          RecordDialogActionTile(
            icon: PhosphorIconsRegular.pencil,
            label: '수정',
            onTap: () => Navigator.of(context).pop(_NoteMemoAction.edit),
          ),
          const SizedBox(height: 8),
          RecordDialogActionTile(
            icon: PhosphorIconsRegular.trash,
            label: '삭제',
            destructive: true,
            onTap: () => Navigator.of(context).pop(_NoteMemoAction.delete),
          ),
        ],
      ),
    );
  }
}

/// 끌고 있는 메모(드래그 프록시) 안인지와 집어 드는 애니메이션을 알린다.
/// 프록시에서는 메모 본문만 카드로 띄우고, 목록에 속한 아래 구분선 영역은
/// 비워 둔다(자리는 그대로 둬 원래 항목과 크기가 같다).
class _MemoDragProxyScope extends InheritedWidget {
  const _MemoDragProxyScope({required this.animation, required super.child});

  final Animation<double> animation;

  static Animation<double>? of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<_MemoDragProxyScope>()
      ?.animation;

  @override
  bool updateShouldNotify(_MemoDragProxyScope oldWidget) =>
      animation != oldWidget.animation;
}

class BookNoteMemoTimelineItem extends StatelessWidget {
  const BookNoteMemoTimelineItem({
    super.key,
    required this.memo,
    required this.showDivider,
    required this.onTap,
    this.flash = false,
    this.onFlashDone,
    this.dragIndex,
    this.dragEnabled = true,
  });

  final BookNoteMemo memo;
  final bool showDivider;
  final VoidCallback? onTap;

  /// 지정하면 메모 본문을 꾹 눌러 [SliverReorderableList]에서 옮길 수 있다.
  /// 아래 구분선 영역은 누르거나 끌 수 없다.
  final int? dragIndex;
  final bool dragEnabled;

  /// 통합 검색에서 고른 메모([BookNoteDetailScreen.focusMemoId])라 처음
  /// 보일 때 옅은 배경을 잠깐 띄웠다 지울지. 아래 구분선은 덮지 않는다.
  final bool flash;

  /// [flash] 강조가 끝났거나 도중에 사라졌을 때.
  final VoidCallback? onFlashDone;

  @override
  Widget build(BuildContext context) {
    final dragAnimation = _MemoDragProxyScope.of(context);
    Widget body = _buildBody(context);
    if (dragAnimation != null) {
      // 집어 든 메모는 본문만 카드로 띄운다(아래 구분선 영역은 비워 둔다).
      final content = body;
      body = AnimatedBuilder(
        animation: dragAnimation,
        builder: (context, child) => Material(
          color: AppColors.of(context).surface,
          elevation: 6 * Curves.easeOut.transform(dragAnimation.value),
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: child,
        ),
        child: content,
      );
    } else if (dragIndex != null) {
      body = ReorderableDelayedDragStartListener(
        index: dragIndex!,
        enabled: dragEnabled,
        child: body,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        body,
        // 본문 아래 여백(12)과 합쳐 예전 묶음(26 + 1 + 8 / 24)과 같은 간격.
        if (showDivider) ...[
          const SizedBox(height: 14),
          if (dragAnimation == null)
            // 본문과 같은 왼쪽 여백(14) 안에서 가운데 정렬한다.
            Padding(
              padding: const EdgeInsets.only(left: 14),
              child: Align(
                alignment: Alignment.center,
                child: SizedBox(
                  width: 312,
                  child: Divider(
                    height: 1,
                    thickness: 1,
                    color: AppColors.of(context).border,
                  ),
                ),
              ),
            )
          else
            const SizedBox(height: 1),
          const SizedBox(height: 8),
        ] else
          const SizedBox(height: 12),
      ],
    );
  }

  /// 누르고 끌 수 있는 메모 본문. 아래 구분선 영역은 포함하지 않는다.
  Widget _buildBody(BuildContext context) {
    final typeStyle = NoteMemoTypeStyle.of(context, memo.type);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Ink(
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              if (flash)
                // 내용 위아래로 약 18씩 여유를 둔다(위는 앞 메모 구분선 아래
                // 8 안쪽까지, 아래는 이 메모 구분선 위 8까지 — 본문 아래
                // 여백 12보다 6 더 내려간다). 왼쪽 유형 막대도 함께 감싸도록
                // 살짝 바깥으로 둔다.
                Positioned(
                  left: -8,
                  right: 0,
                  top: -4,
                  bottom: -6,
                  child: _MemoFocusFlash(onDone: onFlashDone),
                ),
              if (memo.type != BookNoteMemoType.quote)
                Positioned(
                  left: 0,
                  top: 4,
                  bottom: 0,
                  child: Container(
                    width: 3,
                    decoration: BoxDecoration(
                      color: typeStyle.sidebar,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 14, 0, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      // 왼쪽 묶음(아이콘·라벨·강조·쪽수)과 시간, 딱 두
                      // 덩어리만 flex 경쟁 없이 양 끝에 배치한다. 예전처럼
                      // 라벨/쪽수/시간을 각각 Flexible로 두고 그 사이에
                      // Spacer를 넣으면, 남는 공간이 이 flex 형제들
                      // 전부에게 균등하게(1/N씩) 나눠져 Spacer가 실제
                      // 남는 공간을 다 못 가져가고, 그 결과 시간이 오른쪽
                      // 끝이 아니라 중간쯤에서 멈춘다.
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                typeStyle.icon,
                                color: typeStyle.foreground,
                                size: 14,
                              ),
                              const SizedBox(width: 5),
                              Flexible(
                                child: Text(
                                  memo.type.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: typeStyle.foreground,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              if (memo.isImportant) ...[
                                const SizedBox(width: 7),
                                const Icon(
                                  PhosphorIconsRegular.highlighter,
                                  size: 14,
                                  color: AppColors.highlightGold,
                                ),
                              ],
                              if (memo.pageLabel != null) ...[
                                const SizedBox(width: 16),
                                Flexible(
                                  child: Text(
                                    memo.pageLabel!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: AppColors.of(context).textMuted,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.only(left: 8, right: 12),
                          child: Text(
                            formatRelativeDiscussionDateTime(memo.createdAt),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppColors.of(context).textMuted,
                              fontSize: 10,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Padding(
                      padding: const EdgeInsets.only(right: 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (memo.type == BookNoteMemoType.photo &&
                              memo.hasImage)
                            _PhotoContent(memo: memo),
                          if (memo.content != null &&
                              memo.content!.isNotEmpty) ...[
                            if (memo.type == BookNoteMemoType.photo &&
                                memo.hasImage)
                              const SizedBox(height: 10),
                            if (memo.type == BookNoteMemoType.quote)
                              _QuoteContent(memo.content!)
                            else
                              _MemoRichText(memo.content!, italic: false),
                          ],
                        ],
                      ),
                    ),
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

/// 검색에서 고른 메모에 옅은 배경과 테두리(토론 댓글 강조와 같은 색)를
/// 잠깐 띄웠다가 지운다. 화면 가운데로 이동하는 시간을 조금 기다린 뒤
/// 나타나고, 잠시 머문 다음 천천히 사라진다.
class _MemoFocusFlash extends StatefulWidget {
  const _MemoFocusFlash({this.onDone});

  /// 재생을 시작한 뒤 다 사라졌거나 도중에 위젯이 정리될 때 한 번 불린다.
  /// 시작하기 전에(화면에 들어오기 전에) 정리되면 부르지 않아, 다음에 그
  /// 메모가 다시 만들어질 때 재생할 기회가 남는다.
  final VoidCallback? onDone;

  @override
  State<_MemoFocusFlash> createState() => _MemoFocusFlashState();
}

class _MemoFocusFlashState extends State<_MemoFocusFlash>
    with SingleTickerProviderStateMixin {
  static final _opacity = TweenSequence<double>([
    TweenSequenceItem(tween: ConstantTween(0), weight: 250),
    TweenSequenceItem(
      tween: Tween<double>(
        begin: 0,
        end: 1,
      ).chain(CurveTween(curve: Curves.easeOut)),
      weight: 250,
    ),
    TweenSequenceItem(tween: ConstantTween(1), weight: 1000),
    TweenSequenceItem(
      tween: Tween<double>(
        begin: 1,
        end: 0,
      ).chain(CurveTween(curve: Curves.easeIn)),
      weight: 700,
    ),
  ]);

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  );
  bool _started = false;
  bool _notified = false;
  ScrollPosition? _position;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    // 목록은 화면 밖 캐시 영역의 항목도 미리 만들기 때문에, 실제로 보이는
    // 영역에 들어온 뒤에 재생을 시작한다.
    final position = Scrollable.maybeOf(context)?.position;
    if (position != _position) {
      _position?.removeListener(_startIfVisible);
      _position = position?..addListener(_startIfVisible);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _startIfVisible());
  }

  @override
  void dispose() {
    _position?.removeListener(_startIfVisible);
    if (_started) _notifyDone();
    _controller.dispose();
    super.dispose();
  }

  void _startIfVisible() {
    if (_started || !mounted) return;
    final box = context.findRenderObject();
    final viewportBox = Scrollable.maybeOf(context)?.context.findRenderObject();
    if (box is! RenderBox ||
        !box.attached ||
        !box.hasSize ||
        viewportBox is! RenderBox ||
        !viewportBox.hasSize) {
      return;
    }
    final rect = box.localToGlobal(Offset.zero) & box.size;
    final viewport = viewportBox.localToGlobal(Offset.zero) & viewportBox.size;
    final visible = rect.intersect(viewport);
    // 메모 높이의 절반(화면보다 긴 메모는 화면의 절반) 이상 보이면 시작한다.
    final needed = math.min(rect.height, viewport.height) * .5;
    if (visible.width <= 0 || visible.height < needed) return;

    _started = true;
    _position?.removeListener(_startIfVisible);
    _position = null;
    _controller.forward().whenComplete(_notifyDone);
  }

  void _notifyDone() {
    if (_notified) return;
    _notified = true;
    widget.onDone?.call();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return IgnorePointer(
      child: FadeTransition(
        opacity: _opacity.animate(_controller),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.accentSurface.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: colors.accentForeground.withValues(alpha: 0.3),
            ),
          ),
        ),
      ),
    );
  }
}

/// 메모 유형별 아이콘·색. 노트 상세 타임라인과 통합 검색의 노트 결과가 공유한다.
class NoteMemoTypeStyle {
  const NoteMemoTypeStyle({
    required this.icon,
    required this.foreground,
    required this.background,
  });

  final IconData icon;
  final Color foreground;
  final Color background;

  Color get sidebar => Color.lerp(background, foreground, 0.32)!;

  static NoteMemoTypeStyle of(BuildContext context, BookNoteMemoType type) =>
      switch (type) {
        BookNoteMemoType.summary => NoteMemoTypeStyle(
          icon: PhosphorIconsRegular.notePencil,
          foreground: AppColors.of(context).memoSummaryForeground,
          background: AppColors.of(context).memoSummarySurface,
        ),
        BookNoteMemoType.quote => NoteMemoTypeStyle(
          icon: PhosphorIconsRegular.quotes,
          foreground: AppColors.of(context).memoQuoteForeground,
          background: AppColors.of(context).memoQuoteSurface,
        ),
        BookNoteMemoType.thought => NoteMemoTypeStyle(
          icon: PhosphorIconsRegular.lightbulb,
          foreground: AppColors.of(context).memoThoughtForeground,
          background: AppColors.of(context).memoThoughtSurface,
        ),
        BookNoteMemoType.photo => NoteMemoTypeStyle(
          icon: PhosphorIconsRegular.imageSquare,
          foreground: AppColors.of(context).memoPhotoForeground,
          background: AppColors.of(context).memoPhotoSurface,
        ),
      };
}

class _QuoteContent extends StatelessWidget {
  const _QuoteContent(this.content);

  final String content;

  @override
  Widget build(BuildContext context) {
    return Transform.translate(
      offset: const Offset(-16, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '“',
            style: TextStyle(
              color: AppColors.of(context).memoQuoteForeground,
              fontSize: 46,
              height: 0.85,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(child: _MemoRichText(content, italic: true)),
        ],
      ),
    );
  }
}

class _MemoRichText extends StatelessWidget {
  const _MemoRichText(this.content, {required this.italic});

  final String content;
  final bool italic;

  @override
  Widget build(BuildContext context) {
    final baseStyle = TextStyle(
      color: AppColors.of(context).textBody,
      height: 1.55,
      fontSize: 14,
      fontStyle: italic ? FontStyle.italic : FontStyle.normal,
    );
    final spans = <TextSpan>[];
    final expression = RegExp(r'::hl\[\[(.*?)\]\]', dotAll: true);
    var offset = 0;
    for (final match in expression.allMatches(content)) {
      if (match.start > offset) {
        spans.add(TextSpan(text: content.substring(offset, match.start)));
      }
      spans.add(
        TextSpan(
          text: match.group(1),
          style: TextStyle(
            backgroundColor: AppColors.of(context).highlightGoldSurface,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
      offset = match.end;
    }
    if (offset < content.length) {
      spans.add(TextSpan(text: content.substring(offset)));
    }
    return Text.rich(TextSpan(style: baseStyle, children: spans));
  }
}

class _PhotoContent extends StatelessWidget {
  const _PhotoContent({required this.memo});

  final BookNoteMemo memo;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: _MemoPhotoImage(memo: memo, fit: BoxFit.cover),
      ),
    );
  }
}

/// 사진은 로컬 사본을 먼저 쓴다(오프라인에서도 보이고 네트워크도 아낀다).
/// 아직 내려받지 못했거나 파일이 없으면 서버 URL로 대체한다.
class _MemoPhotoImage extends StatelessWidget {
  const _MemoPhotoImage({required this.memo, required this.fit});

  final BookNoteMemo memo;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final localFile = noteMemoImageStore.resolveSync(memo.localImagePath);
    if (localFile == null) return _remote();
    return Image.file(
      localFile,
      fit: fit,
      errorBuilder: (_, _, _) => _remote(),
    );
  }

  Widget _remote() {
    final imageUrl = memo.imageUrl;
    if (imageUrl == null ||
        !(imageUrl.startsWith('http://') || imageUrl.startsWith('https://'))) {
      return const _BrokenImage();
    }
    return Image.network(
      imageUrl,
      fit: fit,
      errorBuilder: (_, _, _) => const _BrokenImage(),
    );
  }
}

class _BrokenImage extends StatelessWidget {
  const _BrokenImage();

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: AppColors.of(context).surfaceSubtle,
      child: Center(
        child: Icon(
          PhosphorIconsRegular.imageSquare,
          color: AppColors.of(context).textMuted,
          size: 30,
        ),
      ),
    );
  }
}

class _NoteNotFound extends StatelessWidget {
  const _NoteNotFound();

  @override
  Widget build(BuildContext context) {
    return const AppStateView(
      title: '노트를 찾을 수 없어요',
      description: '삭제되었거나 더 이상 볼 수 없는 노트예요.',
    );
  }
}
