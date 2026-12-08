import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/network/patch_field.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/author_display.dart';
import '../../../shared/widgets/app_confirm.dart';
import '../../../shared/widgets/app_loading.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../../shared/widgets/app_snackbar.dart';
import '../../../shared/widgets/app_state_view.dart';
import '../../../shared/widgets/category_pill.dart';
import '../../../shared/widgets/community_content.dart';
import '../../../shared/widgets/keyboard_done_bar.dart';
import '../../../shared/widgets/record_dialog_shell.dart';
import '../../bookshelf/models/book_item.dart';
import '../../bookshelf/models/book_status.dart';
import '../../bookshelf/models/record_patch.dart';
import '../../bookshelf/providers/bookshelf_providers.dart';
import '../../bookshelf/screens/widgets/book_cover.dart';
import '../models/record_labels.dart';
import '../providers/book_record_providers.dart';
import 'widgets/book_info_edit_dialog.dart';
import 'widgets/book_record_refresh_indicator.dart';
import 'widgets/finish_confirm_dialog.dart';
import 'widgets/meta_dialogs.dart';
import 'widgets/rating_summary.dart';
import 'widgets/reading_period.dart';
import 'widgets/reading_progress.dart';
import 'widgets/reading_status_tile.dart';
import 'widgets/record_entry_area.dart';
import 'widgets/record_ledger.dart';
import 'widgets/reread_dialog.dart';
import 'widgets/tag_section.dart';

/// 책 기록 상세 화면(`/records/[userBookId]` 대응). 자체 AppBar만 갖고
/// 공통 하단 탭은 쓰지 않는다(book-record.md — 별도 `Navigator.push`로 진입).
/// 조회는 로컬 DB(bookRecordControllerProvider)만 사용한다. 기본 기록 필드
/// 수정(updateRecord)은 로컬 우선이라 로딩·에러 UI 없이 즉시 반영된 결과를
/// 보여주고, 서재 삭제는 서버 응답을 기다려 로딩·에러를 그대로 노출한다.
class BookRecordScreen extends ConsumerWidget {
  const BookRecordScreen({super.key, required this.userBookId});

  final int userBookId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(bookRecordControllerProvider(userBookId));
    final book = state.valueOrNull;

    // 앱바는 뒤로가기만 남긴 투명한 막이고(책 제목은 아래 헤더에 이미 있어
    // 중복이라 뺀다), 본문이 그 뒤로 비쳐 보인다. 그래서 본문은 앱바 높이만큼
    // 아래에서 시작한다.
    final topInset = MediaQuery.paddingOf(context).top + kToolbarHeight;

    Widget body;
    if (state.hasValue) {
      body = AppLoadingOverlay(
        isLoading: state.isLoading,
        child: book == null
            ? Padding(
                padding: EdgeInsets.only(top: topInset),
                child: const _NotFoundBody(),
              )
            : _BookRecordBody(
                userBookId: userBookId,
                book: book,
                topInset: topInset,
              ),
      );
    } else if (state.hasError) {
      body = Padding(
        padding: EdgeInsets.only(top: topInset),
        child: CommunityContentErrorState(
          error: state.error,
          message: '책 기록을 불러오지 못했습니다.',
          onRetry: () =>
              ref.invalidate(bookRecordControllerProvider(userBookId)),
        ),
      );
    } else {
      body = _BookRecordSkeleton(topInset: topInset);
    }

    final colors = AppColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final iconBrightness = dark ? Brightness.light : Brightness.dark;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        foregroundColor: colors.textStrong,
        elevation: 0,
        scrolledUnderElevation: 0,
        // 자주 쓰지 않는 "책 정보 수정"·"서재에서 삭제"는 본문에 늘어놓지 않고 책
        // 메뉴에 모은다.
        actions: [
          if (book != null)
            IconButton(
              tooltip: '책 메뉴',
              icon: const Icon(PhosphorIconsRegular.dotsThree),
              onPressed: () => _openMenu(context, ref, book),
            ),
        ],
        // 투명 앱바는 색 밝기를 어둡다고 읽어 흰 상태 표시줄 아이콘을 요청하므로,
        // 앱 전체 설정과 같은 값을 명시한다(옅은 헤더 배경 위에서도 보이게).
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarBrightness: Theme.of(context).brightness,
          statusBarIconBrightness: iconBrightness,
          systemNavigationBarColor: colors.pageBackground,
          systemNavigationBarIconBrightness: iconBrightness,
        ),
        // 뒤에 지나가는 내용이 글자와 겹쳐 읽히지 않도록 살짝 흐리게 비춘다.
        // 오버레이는 옅게만 얹고 아래 12dp에서 풀어, 헤더 배경(표지 번짐)이 앱바
        // 뒤까지 이어질 때 앱바 아래 경계에 색 차이가 생기지 않게 한다.
        flexibleSpace: ClipRect(
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    colors.pageBackground.withValues(alpha: 0.25),
                    colors.pageBackground.withValues(alpha: 0.25),
                    colors.pageBackground.withValues(alpha: 0),
                  ],
                  stops: [0, (1 - 12 / topInset).clamp(0.0, 1.0), 1],
                ),
              ),
            ),
          ),
        ),
      ),
      // iOS 숫자 키패드의 "완료" 바(키보드 위 44dp)가 노트·독후감 추가 버튼을
      // 가리지 않도록, 떠 있는 동안 그만큼 본문을 위로 비켜 준다.
      body: ValueListenableBuilder<bool>(
        valueListenable: KeyboardDoneBar.isShown,
        child: body,
        builder: (context, shown, child) {
          final reserve = shown && ModalRoute.isCurrentOf(context) == true;
          return Padding(
            padding: EdgeInsets.only(
              bottom: reserve ? KeyboardDoneBar.height : 0,
            ),
            child: child,
          );
        },
      ),
    );
  }

  Future<void> _openMenu(
    BuildContext context,
    WidgetRef ref,
    BookItem book,
  ) async {
    final action = await showModalBottomSheet<_BookMenuAction>(
      context: context,
      isScrollControlled: true,
      // 큰 글자에서 시트가 화면 위까지 차도 상태 표시줄을 피한다(아래쪽 안전
      // 영역은 시트 내부가 처리한다).
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => RecordDialogShell(
        title: '책 메뉴',
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CommunityMenuTile(
              icon: PhosphorIconsRegular.pencilSimple,
              label: '책 정보 수정',
              onTap: () =>
                  Navigator.pop(sheetContext, _BookMenuAction.editInfo),
            ),
            CommunityMenuTile(
              icon: PhosphorIconsRegular.trash,
              label: '서재에서 삭제',
              destructive: true,
              onTap: () => Navigator.pop(sheetContext, _BookMenuAction.delete),
            ),
          ],
        ),
      ),
    );
    if (action == null || !context.mounted) return;
    switch (action) {
      case _BookMenuAction.editInfo:
        // 메뉴를 여는 사이 동기화로 바뀐 최신 책 정보로 편집 폼을 채운다(오래된
        // 값으로 저장해 되돌리지 않도록). 그사이 삭제됐으면 열지 않는다.
        final latest = ref
            .read(bookRecordControllerProvider(userBookId))
            .valueOrNull;
        if (latest == null) return;
        await showBookInfoEditDialog(
          context,
          userBookId: userBookId,
          book: latest,
        );
      case _BookMenuAction.delete:
        await _confirmDelete(context, ref);
    }
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final confirmed = await AppConfirm.show(
      context,
      title: '책 삭제',
      message: '이 책을 서재에서 삭제할까요? 삭제하면 되돌릴 수 없습니다.',
      confirmText: '삭제',
      destructive: true,
    );
    if (!confirmed || !context.mounted) return;

    AppLoading.show(context);
    try {
      await ref
          .read(bookRecordControllerProvider(userBookId).notifier)
          .deleteBook();
      // 삭제를 기다리는 사이 사용자가 이미 뒤로 갔다면 다음 화면까지 닫지 않는다.
      if (context.mounted && ModalRoute.isCurrentOf(context) == true) {
        Navigator.of(context).pop();
      }
    } on ApiException catch (e) {
      if (context.mounted) {
        AppSnackBar.error(context, e.message);
      }
    } finally {
      AppLoading.hide();
    }
  }
}

enum _BookMenuAction { editInfo, delete }

/// 책 헤더 + 상태·진행률 + 구역 하나 모양의 Skeleton.
class _BookRecordSkeleton extends StatelessWidget {
  const _BookRecordSkeleton({required this.topInset});

  /// 투명 앱바 아래까지 띠가 이어지도록 위쪽에 그만큼 채운다.
  final double topInset;

  @override
  Widget build(BuildContext context) {
    return AppSkeletonBody(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _BookBand(
            topPadding: topInset + 12,
            child: const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppSkeletonBookCover(width: _headerCoverWidth),
                SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AppSkeletonLine(widthFactor: 0.25, height: 11),
                      SizedBox(height: 10),
                      AppSkeletonLine(height: 18),
                      SizedBox(height: 6),
                      AppSkeletonLine(widthFactor: 0.6, height: 18),
                      SizedBox(height: 10),
                      AppSkeletonLine(widthFactor: 0.4, height: 13),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 12, 20, 14),
            child: AppSkeletonLine(widthFactor: 0.32, height: 22),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 20),
            child: AppSkeletonLine(height: 4),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 28, 20, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppSkeletonLine(widthFactor: 0.22, height: 14),
                SizedBox(height: 16),
                AppSkeletonLine(height: 16),
                SizedBox(height: 10),
                AppSkeletonLine(widthFactor: 0.7, height: 16),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _NotFoundBody extends StatelessWidget {
  const _NotFoundBody();

  @override
  Widget build(BuildContext context) {
    return const AppStateView(
      title: '책을 찾을 수 없어요',
      description: '서재에서 삭제되었거나 더 이상 볼 수 없는 책이에요.',
    );
  }
}

class _BookRecordBody extends ConsumerWidget {
  const _BookRecordBody({
    required this.userBookId,
    required this.book,
    required this.topInset,
  });

  final int userBookId;
  final BookItem book;

  /// 상태 표시줄 + 앱바 높이. 본문이 투명한 앱바 아래에서 시작하게 하는 값이다.
  final double topInset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(
      bookRecordControllerProvider(userBookId).notifier,
    );
    // 탭 없이 한 줄기로 스크롤한다. 책 헤더·상태·진행률 아래에 내 기록(평가·
    // 노트·독후감)을 먼저 두고, 한 번 정하면 잘 바꾸지 않는 정보(독서 기간·책
    // 정보·태그)와 커뮤니티(생각나눔)를 그 뒤에 둔다.
    return NotificationListener<ScrollStartNotification>(
      // 헤더의 쪽수 입력이 스크롤로 화면 밖에 밀려도 편집 포커스(와 키보드
      // 완료 바)가 남지 않도록, 어디서든 끌기 시작하면 포커스를 푼다.
      onNotification: (notification) {
        if (notification.metrics.axis == Axis.vertical &&
            notification.dragDetails != null) {
          FocusManager.instance.primaryFocus?.unfocus();
        }
        return false;
      },
      child: BookRecordRefreshIndicator(
        edgeOffset: topInset,
        child: CustomScrollView(
          key: PageStorageKey('book-record-$userBookId'),
          // 내용이 짧아도 당겨서 새로고침이 동작하게 한다. 위로 튕겨 오르는
          // 바운스는 막는다 — 앱바가 투명해 헤더 배경 위가 비어 보이기 때문이다.
          physics: const AlwaysScrollableScrollPhysics(
            parent: ClampingScrollPhysics(),
          ),
          // 쪽수 등 입력 중에 스크롤을 시작하면 포커스(커서)도 함께 풀어
          // 편집 상태가 화면 밖으로 밀려도 그대로 남지 않게 한다.
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            // 책 표지·제목 헤더와 내 상태·진행률은 스크롤과 함께 말려 올라간다.
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 앱바 자리를 비워 둔다. 앱바는 투명하게 위에 떠 있고, 헤더
                  // 배경은 이 자리까지 이어서 그려진다.
                  SizedBox(height: topInset),
                  // 이 책(표지·제목)은 가로 전체를 덮는 옅은 띠 위에 올려, 아래의
                  // "내 상태·진행률"과 구분되어 먼저 눈에 들어오게 한다.
                  _BookBand(
                    imageUrl: book.coverImageUrl,
                    title: book.title,
                    extendUp: topInset,
                    // 상태·진행률도 같은 배경 덩어리 안에 둬, 배경이 이 줄 맨 아래에서
                    // 풀려 끝나게 한다(영역 밖으로 삐져나가면 스크롤 조각 경계에서
                    // 얇은 줄이 생긴다).
                    below: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                      // 상태와 진행률은 한 덩어리다: 진행률을 보여주는 책은 윗줄에
                      // 상태·%, 아랫줄에 바·쪽수 입력으로 묶고, 아니면 상태만 둔다.
                      child: _showProgress(book)
                          ? ReadingProgress(
                              userBookId: userBookId,
                              book: book,
                              leading: _statusTile(context, controller),
                            )
                          : _statusTile(context, controller),
                    ),
                    child: _Header(
                      book: book,
                      onEditBookInfo: () => showBookInfoEditDialog(
                        context,
                        userBookId: userBookId,
                        book: book,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 36),
              // 구역마다 따로 만들어져 화면에 가까워질 때 그려진다.
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  // 상태가 바뀌어 앞의 구역이 생기거나 사라져도 뒤 구역의 상태(노트
                  // 상세에서 돌아올 때의 갱신 등)가 옮겨 가지 않도록 구역마다
                  // 키를 준다.
                  ?_reviewQuote(),
                  // 진행 바 아래: 읽는 중·잠시 멈춤이면 "최신 노트에 메모 쓰기" 띠(노트가 없으면
                  // "새 노트 만들기"), 그 아래(또는 맨 앞)에 노트·독후감·생각나눔
                  // 진입 링크 줄. 내용은 이 화면에 펼치지 않고 눌러서 시트로 열어 본다.
                  RecordEntryArea(
                    key: const ValueKey('entries'),
                    userBookId: userBookId,
                    bookTitle: book.title,
                    isbn13: book.isbn13,
                    showWritingNote: _isWriting(book),
                  ),
                  // 카드 대신 "제목 + 옆으로 이어지는 가는 선"으로 구역을 나눈다.
                  // 읽을 책은 출처·난이도·기간을 아직 정하지 않은 단계라 독서
                  // 기간 없이 알게 된 경로만 둔다.
                  if (_showReadingDetails(book)) ...[
                    RecordSection(
                      key: const ValueKey('period'),
                      title: '독서 기간',
                      divided: false,
                      children: [
                        ReadingPeriod(
                          startedAt: book.startedAt,
                          onTapStartedAt: () => _pickDate(
                            context,
                            controller,
                            current: book.startedAt,
                            isStartedAt: true,
                          ),
                          finishedAt: book.finishedAt,
                          onTapFinishedAt: () => _pickDate(
                            context,
                            controller,
                            current: book.finishedAt,
                            isStartedAt: false,
                          ),
                          showFinishedAt: _isFinishedLike(book),
                          // 읽는 중이면 완독일 자리에 시작일부터 며칠째인지 보인다.
                          elapsedDays: book.status == BookStatus.reading
                              ? ReadingPeriod.daysSince(book.startedAt)
                              : null,
                        ),
                      ],
                    ),
                    RecordSection(
                      key: const ValueKey('book-info'),
                      title: '책 정보',
                      divided: false,
                      children: [_factsGrid(context, ref, controller)],
                    ),
                  ] else
                    RecordSection(
                      key: const ValueKey('book-info'),
                      title: '책 정보',
                      divided: false,
                      children: [
                        RecordFacts(
                          facts: [
                            RecordFact(
                              label: '알게 된 경로',
                              value: (book.discoverySource?.isNotEmpty ?? false)
                                  ? book.discoverySource
                                  : null,
                              placeholder: '입력하기',
                              maxLines: 2,
                              onTap: () => _openDiscoverySourceDialog(
                                context,
                                controller,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  // 읽는 중·읽을 책에 이미 남아 있는 평가가 있을 때만(태그 위).
                  ?_ratingSection(),
                  TagSection(
                    key: const ValueKey('tags'),
                    userBookId: userBookId,
                    tags: book.tags,
                  ),
                ]),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 한줄 평 인용(상단). 완독·중단에서 한줄 평이 있을 때만 그린다. 별점은 상태
  /// 줄에 있고, 한줄 평이 없으면 이 줄은 없다(쓰기는 별점 쪽을 눌러 여는 시트에서).
  Widget? _reviewQuote() {
    final review = book.shortReview;
    if (!_showsRating(book) || review == null || review.isEmpty) return null;
    return Padding(
      key: const ValueKey('review'),
      padding: const EdgeInsets.only(top: 12),
      child: ReviewQuote(userBookId: userBookId, book: book),
    );
  }

  /// 읽는 중·잠시 멈춤·읽고 싶음 책의 "평가" 구역(태그 위). 이미 남아 있는 평가
  /// (별점·한줄 평·명작/또 볼래)가 있을 때만 그린다 — 완독·중단은 상단 상태 줄에서
  /// 보이므로 여기서는 그리지 않는다. 읽는 중에는 평가를 새로 쓰라고 권하지 않아
  /// 별점이 없으면 안내 글 없이 있는 것만 보여준다.
  Widget? _ratingSection() {
    if (_showsRating(book)) return null;
    final review = book.shortReview;
    final hasReview = review != null && review.isNotEmpty;
    final hasRating = (book.myRating ?? 0) > 0;
    final hasMarks = book.isMasterpiece || book.wantToReread;
    if (!hasRating && !hasReview && !hasMarks) return null;
    return RecordSection(
      key: const ValueKey('rating'),
      title: '평가',
      divided: false,
      children: [
        if (hasRating || hasMarks)
          RatingSummary(
            userBookId: userBookId,
            book: book,
            canRate: true,
            showPrompt: false,
          ),
        if (hasReview) ReviewQuote(userBookId: userBookId, book: book),
      ],
    );
  }

  /// 별점·한줄 평을 보여주는 상태: 다 읽었거나(완독) 읽기를 접은(중단) 책. 재독
  /// 중(읽는 중·잠시 멈춤)에는 다시 읽는 동안이라 보이지 않는다.
  bool _showsRating(BookItem book) =>
      book.status == BookStatus.finished || book.status == BookStatus.stopped;

  /// 지금 노트를 쓰고 있는 상태(읽는 중·잠시 멈춤). 이때만 "작성 중인 노트"를
  /// 보여주고, 완독·중단·읽고 싶음에서는 보이지 않는다.
  bool _isWriting(BookItem book) =>
      book.status == BookStatus.reading || book.status == BookStatus.paused;

  /// 읽고 싶음 상태만 아니면(읽는 중/멈춤/중단/완독) 출처·독서 기간을
  /// 보여준다 — 요구사항이 명시한 예외는 읽고 싶음뿐이다.
  bool _showReadingDetails(BookItem book) =>
      book.status != BookStatus.wantToRead;

  /// 중단은 완독과, 멈춤은 읽는 중과 같은 취급으로 대응시킨다(사용자 확인
  /// 사항). finishedAt이 있으면 현재 상태가 무엇이든 과거에 한 번이라도
  /// 완독을 마친 책이라(`_onStatusTap`의 완독 재확인 로직과 동일한 근거),
  /// 완독일·재독 횟수·별점/한줄평처럼 "다 읽은 책"에서만 의미 있는 항목의
  /// 노출 여부는 이 값을 기준으로 판단한다.
  bool _isFinishedLike(BookItem book) =>
      book.status == BookStatus.finished ||
      book.status == BookStatus.stopped ||
      book.finishedAt != null;

  /// 진행률 카드를 보여줄지: 읽는 중/멈춤/중단 상태이면서(사용자 확인 사항
  /// — 완독은 제외) 총 진행 상한(오디오북은 100, 그 외는 총쪽수)을 아는
  /// 책만이다. 0은 "모른다"와 동일하게 취급해 빈 슬라이더를 막는다.
  bool _showProgress(BookItem book) {
    const eligibleStatuses = {
      BookStatus.reading,
      BookStatus.paused,
      BookStatus.stopped,
    };
    if (!eligibleStatuses.contains(book.status)) return false;
    final upperBound = book.progressUpperBound;
    return upperBound != null && upperBound > 0;
  }

  /// 완독 팝업에서 고른 출처까지 반영한 진행률 상한. 출처를 아직 고르지
  /// 않았으면 현재 책의 유형을 그대로 따르고, 오디오북이면 쪽수와 무관하게
  /// 100%를 저장한다.
  int? _completedProgressForSource(
    BookItem book,
    BookSourceType? selectedSource,
  ) {
    final isAudioBook =
        selectedSource == BookSourceType.audioBook ||
        (selectedSource == null && book.isAudioBook);
    return isAudioBook ? 100 : book.effectiveTotalPages;
  }

  /// 책 유형·난이도·알게 된 경로를 두 칸씩 묶은 사실 칸. 난이도는 단계마다 정해진
  /// 아이콘·색과 글자로 보여준다.
  Widget _factsGrid(
    BuildContext context,
    WidgetRef ref,
    BookRecordController controller,
  ) {
    final source = BookSourceType.fromApiValue(book.sourceType);
    final platform = book.platformName;
    final difficulty = DifficultyLevel.fromApiValue(book.difficulty);
    final discovery = book.discoverySource;
    void openSource() => _openSourceDialog(context, ref, controller);

    final platformName = platform == null || platform.isEmpty ? null : platform;
    final facts = <RecordFact>[
      RecordFact(
        label: '책 유형',
        value: source?.label,
        // 전자책·오디오북의 플랫폼은 따로 보여주지 않고, 있으면 값 뒤에 가운뎃점으로
        // 구분해 작고 옅게 붙인다(고르는 시트는 책 유형과 같다).
        secondary: platformName,
        onTap: openSource,
      ),
      RecordFact(
        label: '난이도',
        value: difficulty?.label,
        leading: difficulty == null
            ? null
            : Icon(difficulty.icon, size: 18, color: difficulty.color),
        onTap: () => _openDifficultyDialog(context, controller),
      ),
      RecordFact(
        label: '알게 된 경로',
        value: (discovery?.isNotEmpty ?? false) ? discovery : null,
        placeholder: '입력하기',
        maxLines: 2,
        onTap: () => _openDiscoverySourceDialog(context, controller),
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < facts.length; i += 2)
          RecordFacts(
            facts: facts.sublist(
              i,
              i + 2 > facts.length ? facts.length : i + 2,
            ),
          ),
      ],
    );
  }

  /// 독서 상태 줄. 상태는 어느 상태에서나 왼쪽에 두고(일관성), 완독·중단에서는
  /// 오른쪽 끝에 별점과 켜 둔 표시(명작·또 볼래)를 둔다(`완독 ▾ ········ ★★★★☆`).
  /// 읽는 중·잠시 멈춤·읽고 싶음의 평가는 이 줄이 아니라 책 정보 아래 "평가"
  /// 구역에서 있을 때만 보인다.
  Widget _statusTile(BuildContext context, BookRecordController controller) {
    final tile = ReadingStatusTile(
      status: book.status,
      countLabel: _isFinishedLike(book) && book.rereadCount >= 2
          ? '${book.rereadCount}회독'
          : null,
      onTap: () => _openReadingStatusDialog(context, controller),
    );
    return _StatusLine(
      status: tile,
      rating: _showsRating(book)
          ? RatingSummary(userBookId: userBookId, book: book, canRate: true)
          : null,
    );
  }

  Future<void> _openReadingStatusDialog(
    BuildContext context,
    BookRecordController controller,
  ) async {
    final status = await showReadingStatusDialog(
      context,
      initialStatus: book.status,
    );
    if (status == null || !context.mounted) return;
    await _onStatusTap(context, controller, status);
  }

  Future<void> _onStatusTap(
    BuildContext context,
    BookRecordController controller,
    BookStatus tapped,
  ) async {
    if (tapped == BookStatus.finished) {
      // finishedAt이 있으면 과거에 한 번 이상 완독한 책이다(현재 상태가
      // 완독이 아니어도 마찬가지) — 바로 완독 처리하지 않고 완독 횟수
      // 조정 팝업을 띄운다.
      if (book.finishedAt != null) {
        final result = await showRereadDialog(
          context,
          initialCount: book.rereadCount + 1,
          initialWantToReread: book.wantToReread,
        );
        if (result == null) return;
        switch (result) {
          case RereadCountUpdated(:final count, :final wantToReread):
            await controller.updateRecord(
              RecordPatch(
                // 이미 완독 상태면 status를 다시 보내지 않는다 — status가
                // FINISHED인데 finishedAt을 안 보내면 서버가 완독일을 오늘
                // 날짜로 새로 설정해버려(api-doc), 횟수만 고치려던 사용자의
                // 완독일이 의도치 않게 바뀐다. 완독이 아닌 상태(읽는 중 등)
                // 에서 재독을 완료하는 경우에만 상태를 FINISHED로 바꿔
                // 완독일이 오늘로 새로 기록되게 한다.
                status: book.status == BookStatus.finished
                    ? null
                    : tapped.apiValue,
                // 이미 기록된 완독일이 있으면 재독 완료로 상태를 다시
                // FINISHED로 바꿔도 그 날짜를 보낸다. 생략하면 서버가 오늘로
                // 자동 설정하므로, 최초 완독일이 의도치 않게 바뀐다.
                finishedAt: PatchField.value(_formatApiDate(book.finishedAt!)),
                rereadCount: count,
                wantToReread: wantToReread,
                // 총쪽수(오디오북은 100%)를 아는 책은 끝까지로 진행률을
                // 맞춘다(실제 웹 클라이언트와 동일 — 완독인데 진행률이
                // 중간에 멈춰 있는 모순 방지). 재독 팝업은 완독 상태가 아닌
                // 책에서도 열릴 수 있어 이 값이 항상 이미 반영돼 있지는 않다.
                currentPage: book.progressUpperBound,
              ),
            );
          case RereadFinishCancelled():
            // 실제 웹 클라이언트(BookRecordPage.tsx)도 완독 취소 시 재독
            // 횟수를 0으로 되돌린다 — 다음에 다시 완독 처리하면 재독
            // 횟수가 이전 값에서 이어지지 않고 새로 시작해야 자연스럽다.
            await controller.updateRecord(
              RecordPatch(
                status: BookStatus.reading.apiValue,
                currentPage: book.status == BookStatus.finished ? 0 : null,
                rereadCount: 0,
              ),
            );
        }
        return;
      }

      // 출처·난이도·평가(별점·한줄평)가 모두 이미 있으면 물어볼 게 없다 —
      // 팝업 없이 바로 완독 처리한다(요구사항: "입력할 항목이 없으면 즉시
      // 완독 처리"). 이 경우 명작/또 볼래는 팝업에서 손대지 않았으니 기존
      // 값을 그대로 둔다 — 완독 후에도 책 기록 화면의 명작/또 볼래 토글로
      // 계속 바꿀 수 있다.
      if (!finishConfirmNeedsDialog(book)) {
        await controller.updateRecord(
          RecordPatch(
            status: tapped.apiValue,
            currentPage: book.progressUpperBound,
          ),
        );
        return;
      }

      final result = await showFinishConfirmDialog(
        context,
        showSource: BookSourceType.fromApiValue(book.sourceType) == null,
        showDifficulty: DifficultyLevel.fromApiValue(book.difficulty) == null,
        showRatingReview: !hasRatingOrReview(book),
        showFinishedAt: true,
        initialWantToReread: book.wantToReread,
        initialIsMasterpiece: book.isMasterpiece,
      );
      if (result == null) return;
      final completedProgress = _completedProgressForSource(
        book,
        result.sourceType,
      );
      await controller.updateRecord(
        RecordPatch(
          status: tapped.apiValue,
          // 완독 팝업에서 새로 고른 출처의 단위를 따른다. 오디오북은 기존
          // 종이책 쪽수가 아니라 100(%)을 저장해야 한다.
          currentPage: completedProgress,
          wantToReread: result.wantToReread,
          isMasterpiece: result.isMasterpiece,
          // 완독 팝업에서 입력하지 않은 항목(이미 값이 있어 팝업에서 제외된
          // 항목 포함)은 아예 보내지 않는다(기존 값 유지) — 빈 값을 지움
          // 신호로 쓰지 않는다. 완독일도 팝업에서 고르지 않았으면(null)
          // 생략한다 — status가 FINISHED인데 finishedAt을 안 보내면 서버가
          // 오늘 날짜로 채운다(api-doc).
          sourceType: patchIfPresent(result.sourceType?.apiValue),
          difficulty: patchIfPresent(result.difficulty),
          myRating: patchIfPresent(result.myRating),
          shortReview: patchIfPresent(result.shortReview),
          finishedAt: patchIfPresent(
            result.finishedAt == null
                ? null
                : _formatApiDate(result.finishedAt!),
          ),
        ),
      );
      return;
    }

    if (tapped == book.status) return;

    await controller.updateRecord(
      RecordPatch(
        status: tapped.apiValue,
        // 완독을 취소하고 읽는 중으로 돌아가면 다음 독서를 새로 시작하는
        // 흐름이므로, 이전 완독 시점의 진행 쪽수를 남기지 않는다.
        currentPage:
            book.status == BookStatus.finished && tapped == BookStatus.reading
            ? 0
            : null,
      ),
    );
  }

  Future<void> _openSourceDialog(
    BuildContext context,
    WidgetRef ref,
    BookRecordController controller,
  ) async {
    Map<String, List<String>> options;
    try {
      options = await ref.read(platformOptionsProvider.future);
    } catch (_) {
      options = const {};
    }
    if (!context.mounted) return;

    final result = await showSourcePlatformDialog(
      context,
      initialSource: BookSourceType.fromApiValue(book.sourceType),
      initialPlatform: book.platformName,
      platformOptions: options,
      initialDisplayTotalPages: book.displayTotalPages,
      initialStatsTotalPages: book.statsTotalPages,
      initialCurrentPage: book.currentPage,
    );
    if (result == null || !context.mounted) return;

    // 순수 출처 변경이든 전자책 쪽수 변경을 겸하든 항상 리포지토리의 단일
    // 진입점으로 보낸다 — currentPage 정리([BookItem.normalizedCurrentPageForSourceChange]
    // — 출처가 실제로 바뀌고 진행 기록이 있으면 0으로 초기화)를 다이얼로그를
    // 연 시점에 캡처해 둔 [book] 대신 저장 시작 시점의 최신 로컬 행 기준으로
    // 계산하기 위함이다(리포지토리 문서 참고). 사용자에게는
    // [showSourcePlatformDialog]가 출처를 고르는 시점에 미리 경고 확인을
    // 받는다.
    AppLoading.show(context);
    try {
      await controller.updateSourceType(
        sourceType: result.sourceType.apiValue,
        platformName: result.platformName,
        displayTotalPages: result.displayTotalPages,
      );
    } on ApiException catch (e) {
      if (context.mounted) AppSnackBar.error(context, e.message);
    } finally {
      AppLoading.hide();
    }
  }

  Future<void> _openDifficultyDialog(
    BuildContext context,
    BookRecordController controller,
  ) async {
    final value = await showDifficultyDialog(
      context,
      initialDifficulty: book.difficulty,
    );
    if (value == null) return;
    await controller.updateRecord(
      RecordPatch(difficulty: PatchField.value(value)),
    );
  }

  Future<void> _pickDate(
    BuildContext context,
    BookRecordController controller, {
    required DateTime? current,
    required bool isStartedAt,
  }) async {
    final now = DateTime.now();
    // 완독 상태에서 완독일이 아직 없으면 서버가 어차피 오늘로 채운다(아래
    // canClear 주석 참고) — 시트를 열 때도 미리 오늘을 선택해 둬서, 매번
    // 오늘 날짜를 달력에서 다시 찾아 탭하지 않아도 되게 한다.
    final effectiveInitial =
        (!isStartedAt && current == null && book.status == BookStatus.finished)
        ? now
        : current;
    final result = await showReadingDateDialog(
      context,
      initialDate: effectiveInitial,
      lastDate: now,
      isStartedAt: isStartedAt,
      // 완독 상태에서는 완독일을 지울 수 없다 — 서버가 삭제를 무시하고 기존
      // 값(없으면 오늘)을 유지한다(api-doc). 날짜를 없애려면 상태를 먼저
      // 바꿔야 한다.
      canClear: isStartedAt || book.status != BookStatus.finished,
    );
    if (result == null) return;
    // "선택 해제"는 명시적 null(삭제), 날짜 선택은 그 값으로 수정이다.
    // 고르지 않은 쪽(시작일/완독일 중 다른 하나)은 아예 담지 않아 요청에서
    // 빠진다(기존 값 유지).
    final picked = result.cleared
        ? const PatchField<String>.clear()
        : PatchField.value(_formatApiDate(result.date!));
    await controller.updateRecord(
      RecordPatch(
        startedAt: isStartedAt ? picked : null,
        finishedAt: isStartedAt ? null : picked,
      ),
    );
  }

  String _formatApiDate(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  Future<void> _openDiscoverySourceDialog(
    BuildContext context,
    BookRecordController controller,
  ) async {
    final value = await showDiscoverySourceDialog(
      context,
      initialValue: book.discoverySource,
    );
    if (value == null) return;
    await controller.updateRecord(
      RecordPatch(
        // 입력을 비운 채 저장했으면 "지움"(명시적 null)이다 — 빈 문자열은
        // 서버가 삭제가 아니라 값으로 저장하므로 그대로 보내면 안 된다.
        discoverySource: value.isEmpty
            ? const PatchField.clear()
            : PatchField.value(value),
      ),
    );
  }
}

/// 헤더 표지 폭. 배경으로 키워 쓰는 표지가 같은 이미지 캐시 항목을 재사용하도록
/// 두 곳이 같은 값을 쓴다.
const double _headerCoverWidth = 84;

/// 번지는 표지 층을 보이는 영역보다 위아래로 더 크게 그리는 길이(dp). 블러·타일
/// 가장자리가 영역 밖으로 밀려나 보이지 않게 한다(넘친 부분은 잘려 나간다).
const double _backdropBlurBleed = 24;

/// 아래로 풀리는 마스크 영역을 보이는 영역보다 더 크게 잡는 길이(dp). 보이는 맨
/// 아래 줄이 마스크 가장자리의 반쯤 덮인 줄이 되지 않게, 픽셀 한두 줄보다 크기만
/// 하면 된다.
const double _backdropMaskOverrun = 8;

/// 배경으로 키운 표지의 블러 세기. 작을수록 표지의 윤곽·색 구분이 더 살아난다
/// (글자 대비 계산은 균일한 최악 색을 기준으로 해서 이 값과 무관하다).
const double _backdropBlurSigma = 25;

/// 배경으로 키운 표지에서 어느 부분을 보여 줄지(세로 기준: -1이 맨 위, 0이
/// 가운데, 1이 맨 아래). 표지는 세로로 길고 배경은 가로로 넓어 위아래가 잘리는데,
/// 표지의 중요한 그림·제목이 대체로 위쪽에 몰려 있어 위쪽을 더 보여 준다.
const Alignment _backdropCoverAlignment = Alignment(0, -0.6);

/// 헤더 배경이 아래쪽에서 페이지 배경으로 풀리는 구간의 길이(dp). 넓을수록
/// 경계가 부드럽고, 좁을수록 표지 색이 아래까지 진하게 남는다.
const double _backdropFadeLength = 120;

/// 책 표지·제목 뒤에 깔리는 가로 전체 배경. 카드처럼 모서리·그림자를 두지 않고,
/// 그 책의 표지를 크게 번지게(블러) 해서 책마다 다른 색이 자연스럽게 배어
/// 나오게 한다. 표지가 없거나 불러오지 못하면 옅은 브랜드 면 한 색이다.
///
/// 투명 앱바 뒤까지 같은 배경이 이어지도록, [extendUp]만큼 위로 더 그린다
/// (스크롤 헤더 안에서 위쪽 고정 여백 자리에 해당).
///
/// [below]는 헤더 아래에 이어지는 내용(상태·진행률)이다. 배경이 이것까지 함께
/// 덮고 그 맨 아래에서 풀려 끝난다. 배경을 영역 밖으로 삐져나가게 그리면, 스크롤
/// 조각(sliver) 경계를 가로지르는 부분이 스크롤 중 소수점 위치에서 얇은 색 줄로
/// 어긋나 보인다(완독 책에서 한줄평 바로 위에 생기던 줄).
class _BookBand extends StatelessWidget {
  const _BookBand({
    required this.child,
    this.below,
    this.imageUrl,
    this.title = '',
    this.extendUp = 0,
    this.topPadding = 12,
  });

  /// 번지게 할 표지. 없으면(로딩 중 포함) 옅은 브랜드 면 한 색이다.
  final String? imageUrl;
  final String title;
  final Widget child;
  final Widget? below;
  final double extendUp;
  final double topPadding;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: 0,
          right: 0,
          top: -extendUp,
          bottom: 0,
          child: _CoverBackdrop(imageUrl: imageUrl, title: title),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(20, topPadding, 20, 22),
              child: child,
            ),
            ?below,
          ],
        ),
      ],
    );
  }
}

/// 표지를 헤더 폭으로 확대해 번지게 한 뒤, 페이지 배경색을 얹어 어떤 표지(흰색·
/// 검정 포함)에서도 글자 대비가 지켜지는 파스텔로 낮추고, 아래쪽은 마스크로
/// 서서히 투명하게 해 뒤의 페이지 배경과 이어 준다.
///
/// 비율은 최악 표지(검정·흰색·원색)를 놓고 토큰 글자색과의 대비를 계산해 정했다:
/// 표지 50% + 페이지 배경 오버레이(라이트 65%, 다크 50%)에서 제목 라이트
/// 8.5:1·다크 약 7:1, 저자·출판사(textBody) 라이트·다크 모두 5.3:1 이상.
/// 표지가 흰색이면 바탕이 옅은 브랜드 면으로 남아 영역 구분이 유지된다.
///
/// 표지는 헤더의 표지와 같은 [BookCover] 위젯(같은 폭 → 같은 이미지 캐시)을
/// 키워서 쓰므로 이미지를 따로 받지 않는다. 로딩·실패 때의 회색 면과 제목
/// 대체 그림은 확대되면 어색해 [BookCover.plain]으로 끄고, 블러는
/// [RepaintBoundary] 안에 둔다.
class _CoverBackdrop extends StatelessWidget {
  const _CoverBackdrop({required this.imageUrl, required this.title});

  final String? imageUrl;
  final String title;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final url = imageUrl;
    final dark = Theme.of(context).brightness == Brightness.dark;
    // 표지 층은 보이는 영역보다 위아래로 _backdropBlurBleed씩 크게 그려 블러·타일
    // 가장자리가 영역 밖으로 밀려나게 하고, 아래로 풀리는 부분은 페이지색을 덮는
    // 대신 마스크로 투명하게 만든다.
    //
    // 마스크(dstIn)는 사각형 가장자리가 픽셀 경계에 걸리면, 걸친 한 줄에서 "원래 색 ×
    // (덮이지 않은 비율)"이 풀리지 않은 채 남는다. 마스크 영역이 보이는 영역과 같은
    // 크기면 맨 아래 한 줄에서 표지 색이 얇은 줄로 비치므로(헤더 아래 끝이 소수점
    // 위치라 가만히 있어도 보였고, 스크롤 위치에 따라 생겼다 사라졌다),
    // 마스크 영역을 보이는 영역보다 아래로 _backdropMaskOverrun 더 크게 잡고
    // ClipRect로 보이는 영역만 잘라 낸다. 보이는 맨 아래 줄은 항상 마스크에 완전히
    // 덮인 투명 구간이다.
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: ClipRect(
          child: Stack(
            clipBehavior: Clip.none,
            fit: StackFit.expand,
            children: [
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                bottom: -_backdropMaskOverrun,
                child: ShaderMask(
                  blendMode: BlendMode.dstIn,
                  shaderCallback: (bounds) {
                    // 보이는 높이. 마스크는 이 지점에서 완전히 투명이 되고, 그 아래
                    // 여분 구간은 투명으로 이어진다.
                    final visible = bounds.height - _backdropMaskOverrun;
                    final fade = _backdropFadeLength < visible
                        ? _backdropFadeLength
                        : visible;
                    // 직선 구간 몇 개로 풀면 시작·끝 경계가 띠처럼 보여, S자
                    // (smoothstep) 곡선으로 여러 지점을 잡아 경계를 지운다.
                    const steps = 16;
                    final maskColors = <Color>[Colors.black];
                    final maskStops = <double>[0];
                    for (var i = 0; i <= steps; i++) {
                      final t = i / steps;
                      maskStops.add((visible - fade * (1 - t)) / bounds.height);
                      maskColors.add(
                        Colors.black.withValues(alpha: 1 - t * t * (3 - 2 * t)),
                      );
                    }
                    return LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: maskColors,
                      stops: maskStops,
                    ).createShader(bounds);
                  },
                  child: Stack(
                    clipBehavior: Clip.none,
                    fit: StackFit.expand,
                    children: [
                      ColoredBox(color: colors.accentSurface),
                      if (url != null && url.isNotEmpty)
                        Positioned(
                          left: 0,
                          right: 0,
                          top: -_backdropBlurBleed,
                          bottom: -_backdropBlurBleed,
                          child: Opacity(
                            opacity: 0.5,
                            child: ImageFiltered(
                              imageFilter: ui.ImageFilter.blur(
                                sigmaX: _backdropBlurSigma,
                                sigmaY: _backdropBlurSigma,
                                tileMode: TileMode.mirror,
                              ),
                              child: FittedBox(
                                fit: BoxFit.cover,
                                alignment: _backdropCoverAlignment,
                                child: SizedBox(
                                  width: _headerCoverWidth,
                                  child: BookCover(
                                    imageUrl: url,
                                    title: title,
                                    plain: true,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ColoredBox(
                        color: colors.pageBackground.withValues(
                          alpha: dark ? 0.5 : 0.65,
                        ),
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
}

class _Header extends ConsumerWidget {
  const _Header({required this.book, required this.onEditBookInfo});

  final BookItem book;
  final VoidCallback onEditBookInfo;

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

    final cover = SizedBox(
      width: _headerCoverWidth,
      child: BookCover(imageUrl: book.coverImageUrl, title: book.title),
    );

    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (book.category != null) ...[
          // 카테고리색 알약(읽는 중 목록과 같은 위젯).
          CategoryPill(label: book.category!, color: categoryColor),
          const SizedBox(height: 8),
        ],
        Text(
          book.title,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 18,
            height: 1.3,
            letterSpacing: -0.3,
            color: colors.textStrong,
          ),
        ),
        if (book.author.displayedAuthorOrNull case final author?) ...[
          const SizedBox(height: 6),
          Text(
            author,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: colors.textBody,
            ),
          ),
        ],
        if (book.publisher != null && book.publisher!.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            book.publisher!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: colors.textBody),
          ),
        ],
      ],
    );

    // 표지와 제목 영역을 누르면 책 정보 수정 시트가 열린다.
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: onEditBookInfo,
          borderRadius: BorderRadius.circular(8),
          child: cover,
        ),
        const SizedBox(width: 16),
        Expanded(
          child: InkWell(
            onTap: onEditBookInfo,
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(width: double.infinity, child: info),
          ),
        ),
      ],
    );
  }
}

/// 독서 상태 줄 배치. 상태는 항상 왼쪽에 두고, [rating]이 있으면 오른쪽 끝에 둔다
/// (`완독 ▾ ········ ★★★★☆`). 한 줄에 다 들어가지 않으면(좁은 폭·큰 글자) 평가가
/// 다음 줄로 내려가며, 어느 경우에도 평가 버튼을 줄여 터치 영역을 깎지 않는다.
class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.status, this.rating});

  final Widget status;
  final Widget? rating;

  @override
  Widget build(BuildContext context) {
    final rating = this.rating;
    if (rating == null) {
      return Align(alignment: Alignment.centerLeft, child: status);
    }
    // Wrap은 자식에게 부모 폭을 상한으로 줘서 상태 안의 Flexible이 안전하다. 폭을
    // 다 채워야 spaceBetween이 평가를 오른쪽 끝에 붙인다.
    return SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        children: [status, rating],
      ),
    );
  }
}
