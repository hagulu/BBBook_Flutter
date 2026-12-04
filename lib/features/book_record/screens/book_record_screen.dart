import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/network/patch_field.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/author_display.dart';
import '../../../shared/widgets/app_confirm.dart';
import '../../../shared/widgets/app_loading.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../../shared/widgets/app_snackbar.dart';
import '../../../shared/widgets/app_state_view.dart';
import '../../../shared/widgets/community_content.dart';
import '../../../shared/widgets/keyboard_done_bar.dart';
import '../../book_note/screens/book_note_list.dart';
import '../../book_reflection/screens/book_reflection_list.dart';
import '../../bookshelf/models/book_item.dart';
import '../../bookshelf/models/book_status.dart';
import '../../bookshelf/models/record_patch.dart';
import '../../bookshelf/providers/bookshelf_providers.dart';
import '../../bookshelf/screens/widgets/book_cover.dart';
import '../models/record_labels.dart';
import '../providers/book_record_providers.dart';
import 'book_sharing_list.dart';
import 'widgets/book_info_edit_dialog.dart';
import 'widgets/book_record_tab_view.dart';
import 'widgets/finish_confirm_dialog.dart';
import 'widgets/meta_dialogs.dart';
import 'widgets/rating_review_section.dart';
import 'widgets/reading_period.dart';
import 'widgets/reading_progress.dart';
import 'widgets/reading_status_tile.dart';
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
}

/// 책 헤더 + 탭 바 + 정보 탭(상태·진행률) 모양의 Skeleton.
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
                AppSkeletonBox(width: 84, height: 126, radius: 5),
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
            padding: EdgeInsets.symmetric(vertical: 14),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                AppSkeletonLine(width: 32, height: 14),
                AppSkeletonLine(width: 32, height: 14),
                AppSkeletonLine(width: 32, height: 14),
                AppSkeletonLine(width: 48, height: 14),
              ],
            ),
          ),
          Divider(height: 1, color: AppColors.of(context).border),
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 18, 20, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppSkeletonLine(widthFactor: 0.22, height: 26),
                SizedBox(height: 14),
                AppSkeletonLine(height: 4),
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
    final isWantToRead = book.status == BookStatus.wantToRead;

    return DefaultTabController(
      length: isWantToRead ? 2 : 4,
      initialIndex: 0,
      // 헤더의 쪽수 입력이 스크롤로 화면 밖에 밀려도 편집 포커스(와 키보드
      // 완료 바)가 남지 않도록, 어디서든 끌기 시작하면 포커스를 푼다.
      child: NotificationListener<ScrollStartNotification>(
        onNotification: (notification) {
          // 세로로 끌 때만 편집을 끝낸다. 탭을 가로로 넘기는 동안에는 입력 중인
          // 쪽수를 그대로 둔다.
          if (notification.metrics.axis == Axis.vertical &&
              notification.dragDetails != null) {
            FocusManager.instance.primaryFocus?.unfocus();
          }
          return false;
        },
        child: BookRecordNestedScrollView(
          headerSliverBuilder: (context, innerBoxIsScrolled) => [
            // 앱바 자리를 비워 두는 투명한 고정 막. 책 헤더는 이 아래로 스크롤되어
            // 앱바 뒤로 비치고, 탭 바는 이 막 바로 아래에 붙는다.
            SliverPersistentHeader(
              pinned: true,
              delegate: _TopInsetDelegate(topInset),
            ),
            // 책 표지·제목 헤더는 스크롤과 함께 말려 올라가고(사용자 확인
            // 사항), 탭 바만 상단에 고정한다. 헤더는 여기 한 곳에만 있고 탭
            // 콘텐츠마다 따로 넣지 않는다 — NestedScrollView가 활성 탭의
            // 스크롤에 맞춰 이 헤더를 공유해서 접어준다.
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 이 책(표지·제목)은 가로 전체를 덮는 옅은 띠 위에 올려, 아래의
                  // "내 상태·진행률"과 구분되어 먼저 눈에 들어오게 한다.
                  _BookBand(
                    imageUrl: book.coverImageUrl,
                    title: book.title,
                    extendUp: topInset,
                    child: _Header(
                      book: book,
                      onEditBookInfo: () => showBookInfoEditDialog(
                        context,
                        userBookId: userBookId,
                        book: book,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // 자주 고치는 "내 상태·진행률"을 탭 바 위에 둬서 어느
                        // 탭에서든 오가지 않고 바로 고친다. 책 정보 수정(위 띠)과
                        // 상태 변경은 서로 다른 탭 영역이다.
                        // 상태와 진행률은 한 덩어리다: 진행률을 보여주는 책은 윗줄에
                        // 상태·%, 아랫줄에 바·쪽수 입력으로 묶고, 아니면 상태만 둔다.
                        if (_showProgress(book))
                          ReadingProgress(
                            userBookId: userBookId,
                            book: book,
                            leading: _statusTile(context, controller),
                          )
                        else
                          _statusTile(context, controller),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            SliverPersistentHeader(
              pinned: true,
              delegate: _TabBarHeaderDelegate(
                TabBar(
                  tabs: [
                    const Tab(text: '정보'),
                    if (!isWantToRead) const Tab(text: '노트'),
                    if (!isWantToRead) const Tab(text: '독후감'),
                    const Tab(text: '생각나눔'),
                  ],
                  // 탭이 4개라 기본 labelPadding(좌우 16)으로는 좁은 화면에서
                  // '생각나눔'이 잘린다.
                  labelPadding: const EdgeInsets.symmetric(horizontal: 8),
                  labelColor: AppColors.of(context).textStrong,
                  unselectedLabelColor: AppColors.of(context).textMuted,
                  indicatorColor: AppColors.of(context).accentForeground,
                  dividerColor: AppColors.of(context).border,
                ),
              ),
            ),
          ],
          body: BookRecordTabView(
            children: [
              ListView(
                key: const PageStorageKey('book-record-info'),
                // 쪽수 등 입력 중에 스크롤을 시작하면 포커스(커서)도 함께 풀어
                // 편집 상태가 화면 밖으로 밀려도 그대로 남지 않게 한다.
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 36),
                children: [
                  // 카드 대신 "제목 + 옆으로 이어지는 가는 선"으로 구역을 나눈다.
                  // 상태·진행률은 위 헤더에 있다.
                  if (_showReadingDetails(book)) ...[
                    // 이 책에 대한 내 평가: 별점·한줄평(완독 이후)과 켜진 명작·또
                    // 볼래 표시. 고치는 일은 이 줄을 눌러 여는 시트에서만 한다.
                    // 완독 전에는 켜진 표시가 있을 때만 줄이 나타난다.
                    if (_isFinishedLike(book))
                      RecordSection(
                        topSpacing: 0,
                        divided: false,
                        children: [
                          RatingReviewSection(
                            userBookId: userBookId,
                            book: book,
                          ),
                        ],
                      )
                    else if (book.isMasterpiece || book.wantToReread)
                      RecordSection(
                        topSpacing: 0,
                        divided: false,
                        children: [
                          RatingMarksRow(
                            userBookId: userBookId,
                            book: book,
                            canRate: false,
                          ),
                        ],
                      ),
                    RecordSection(
                      title: '독서 기간',
                      topSpacing:
                          _isFinishedLike(book) ||
                              book.isMasterpiece ||
                              book.wantToReread
                          ? 28
                          : 0,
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
                        ),
                      ],
                    ),
                    RecordSection(
                      title: '책 정보',
                      divided: false,
                      children: [_factsGrid(context, ref, controller)],
                    ),
                  ] else
                    // 읽을 책은 출처·난이도·기간을 아직 정하지 않은 단계라 알게 된
                    // 경로만 둔다. 다른 값과 같은 라벨 위·값 아래 모양이다.
                    RecordSection(
                      title: '책 정보',
                      topSpacing: 0,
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
                  TagSection(userBookId: userBookId, tags: book.tags),
                  const SizedBox(height: 24),
                  Center(
                    child: InkWell(
                      onTap: () => _confirmDelete(context, ref),
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: 12,
                          horizontal: 16,
                        ),
                        child: Text(
                          '서재에서 삭제',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.of(context).textMuted,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (!isWantToRead)
                BookNoteList(userBookId: userBookId, bookTitle: book.title),
              if (!isWantToRead)
                BookReflectionList(
                  userBookId: userBookId,
                  bookTitle: book.title,
                ),
              BookSharingList(
                userBookId: userBookId,
                bookTitle: book.title,
                isbn13: book.isbn13,
              ),
            ],
          ),
        ),
      ),
    );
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
      if (context.mounted) Navigator.of(context).pop();
    } on ApiException catch (e) {
      if (context.mounted) {
        AppSnackBar.error(context, e.message);
      }
    } finally {
      AppLoading.hide();
    }
  }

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

  Widget _statusTile(BuildContext context, BookRecordController controller) {
    return ReadingStatusTile(
      status: book.status,
      countLabel: _isFinishedLike(book) && book.rereadCount >= 2
          ? '${book.rereadCount}회독'
          : null,
      onTap: () => _openReadingStatusDialog(context, controller),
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

/// 투명한 앱바 높이만큼 상단을 비워 두는 고정 막.
class _TopInsetDelegate extends SliverPersistentHeaderDelegate {
  const _TopInsetDelegate(this.height);

  final double height;

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) => SizedBox(height: height);

  @override
  bool shouldRebuild(covariant _TopInsetDelegate oldDelegate) =>
      height != oldDelegate.height;
}

/// 탭 바를 스크롤 상단에 고정하기 위한 델리게이트.
class _TabBarHeaderDelegate extends SliverPersistentHeaderDelegate {
  const _TabBarHeaderDelegate(this.tabBar);

  final TabBar tabBar;

  @override
  double get minExtent => tabBar.preferredSize.height;

  @override
  double get maxExtent => tabBar.preferredSize.height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return ColoredBox(
      color: AppColors.of(context).pageBackground,
      child: tabBar,
    );
  }

  @override
  bool shouldRebuild(covariant _TabBarHeaderDelegate oldDelegate) =>
      tabBar != oldDelegate.tabBar;
}

/// 헤더 표지 폭. 배경으로 키워 쓰는 표지가 같은 이미지 캐시 항목을 재사용하도록
/// 두 곳이 같은 값을 쓴다.
const double _headerCoverWidth = 84;

/// 헤더 배경이 책 정보 밴드 아래로 더 내려가는 길이(dp).
const double _backdropBleed = 32;

/// 책 표지·제목 뒤에 깔리는 가로 전체 배경. 카드처럼 모서리·그림자를 두지 않고,
/// 그 책의 표지를 크게 번지게(블러) 해서 책마다 다른 색이 자연스럽게 배어
/// 나오게 한다. 표지가 없거나 불러오지 못하면 옅은 브랜드 면 한 색이다.
///
/// 투명 앱바 뒤까지 같은 배경이 이어지도록, [extendUp]만큼 위로 더 그린다
/// (스크롤 헤더 안에서 위쪽 고정 여백 자리에 해당).
class _BookBand extends StatelessWidget {
  const _BookBand({
    required this.child,
    this.imageUrl,
    this.title = '',
    this.extendUp = 0,
    this.topPadding = 12,
  });

  /// 번지게 할 표지. 없으면(로딩 중 포함) 옅은 브랜드 면 한 색이다.
  final String? imageUrl;
  final String title;
  final Widget child;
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
          // 배경이 밴드 아래로 _backdropBleed만큼 더 내려가 상태 줄 뒤까지 번진다
          // (아래 내용은 이 배경 위에 그려지고, 레이아웃 높이는 그대로다).
          bottom: -_backdropBleed,
          child: _CoverBackdrop(imageUrl: imageUrl, title: title),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(20, topPadding, 20, 22),
          child: child,
        ),
      ],
    );
  }
}

/// 표지를 헤더 폭으로 확대해 번지게 한 뒤, 페이지 배경색을 얹어 어떤 표지(흰색·
/// 검정 포함)에서도 글자 대비가 지켜지는 파스텔로 낮추고, 아래쪽은 페이지
/// 배경으로 풀어 다음 영역과 이어 준다.
///
/// 비율은 최악 표지(검정·흰색·원색)를 놓고 토큰 글자색과의 대비를 계산해 정했다:
/// 표지 50% + 페이지 배경 오버레이(라이트 60%, 다크 45%)에서 제목 7:1,
/// 저자·출판사(textBody) 4.5:1 이상. 표지가 흰색이면 바탕이 옅은 브랜드 면으로
/// 남아 영역 구분이 유지된다.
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
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: ClipRect(
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(color: colors.accentSurface),
              if (url != null && url.isNotEmpty)
                Opacity(
                  opacity: 0.5,
                  child: ImageFiltered(
                    imageFilter: ui.ImageFilter.blur(
                      sigmaX: 28,
                      sigmaY: 28,
                      tileMode: TileMode.mirror,
                    ),
                    child: FittedBox(
                      fit: BoxFit.cover,
                      child: SizedBox(
                        width: _headerCoverWidth,
                        child: BookCover(
                          imageUrl: url,
                          title: title,
                          borderRadius: 0,
                          plain: true,
                        ),
                      ),
                    ),
                  ),
                ),
              ColoredBox(
                color: colors.pageBackground.withValues(
                  alpha: dark ? 0.45 : 0.6,
                ),
              ),
              // 아래쪽 48dp만 페이지 배경으로 풀어 다음 영역과 이어 준다(높이 비율이
              // 아니라 고정 길이라 제목이 길어 띠가 커져도 색 띠가 늘지 않는다).
              LayoutBuilder(
                builder: (context, constraints) {
                  final h = constraints.maxHeight;
                  double at(double fromBottom) =>
                      (1 - fromBottom / h).clamp(0.0, 1.0);
                  return DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          colors.pageBackground.withValues(alpha: 0),
                          colors.pageBackground.withValues(alpha: 0),
                          colors.pageBackground.withValues(alpha: 0.25),
                          colors.pageBackground.withValues(alpha: 0.75),
                          colors.pageBackground,
                        ],
                        stops: [0, at(48), at(32), at(16), 1],
                      ),
                    ),
                  );
                },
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

    final cover = Container(
      width: _headerCoverWidth,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(5),
        boxShadow: [
          BoxShadow(
            color: colors.shadowStrong,
            blurRadius: 12,
            spreadRadius: -3,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      // 흰 표지가 옅은 배경에 묻히지 않도록 가는 윤곽선을 위에 덧그린다.
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: colors.border),
      ),
      child: BookCover(
        imageUrl: book.coverImageUrl,
        title: book.title,
        borderRadius: 5,
      ),
    );

    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (book.category != null) ...[
          // 카테고리색 알약. 배경이 표지 번짐이라 바탕이 일정하지 않으므로, 옅은
          // 페이지 배경 위에 카테고리색 18%를 얹어 알약 색을 고정한다.
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: Color.alphaBlend(
                (categoryColor ?? colors.controlInactive).withValues(
                  alpha: 0.18,
                ),
                colors.pageBackground.withValues(alpha: 0.7),
              ),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              book.category!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: colors.textBody,
              ),
            ),
          ),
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
