import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/app_bar_title.dart';
import '../../../shared/widgets/app_section.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../../shared/widgets/app_state_view.dart';
import '../../../shared/widgets/community_content.dart';
import '../../auth/providers/auth_access_providers.dart';
import '../../book_record/providers/book_record_providers.dart';
import '../providers/book_note_providers.dart';
import 'book_note_detail_screen.dart';
import 'widgets/book_note_refresh_indicator.dart';
import 'widgets/book_note_row.dart';

/// 노트 상세 화면을 연다. 돌아오면 그 책의 노트 목록을 로컬 DB에서 다시 읽는다.
///
/// 상세를 연 위젯이 대기 중에 사라졌으면(책 기록 화면이 닫히는 등) 폐기된
/// [WidgetRef]를 쓰지 않도록 [context]가 살아 있을 때만 갱신한다. [noteId]가
/// 없으면 새 노트다. [openMemoComposerOnStart]를 켜면 상세가 준비된 뒤 메모 작성
/// 시트를 곧바로 띄운다.
Future<void> openBookNote(
  BuildContext context,
  WidgetRef ref, {
  required int ownerUserId,
  required int userBookId,
  required String bookTitle,
  int? noteId,
  bool openMemoComposerOnStart = false,
}) async {
  await Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => BookNoteDetailScreen(
        ownerUserId: ownerUserId,
        userBookId: userBookId,
        bookTitle: bookTitle,
        noteId: noteId,
        openMemoComposerOnStart: openMemoComposerOnStart,
      ),
    ),
  );
  if (!context.mounted) return;
  ref.invalidate(bookNoteListProvider(userBookId));
}

/// 한 책의 노트 전체 목록. 책 기록 상세는 가장 최근 노트 하나만 보여주고, 전체는
/// 진입줄의 "노트"로 이 화면에 들어와 본다. [bookNoteListProvider]가 로컬 DB만 조회하고, 서버와의
/// 동기화(dirty push + 전체/증분 새로고침)는 당겨서 새로고침
/// ([BookNoteRefreshIndicator]) 또는 저장/수정/삭제 직후의 백그라운드 push로만
/// 일어난다.
class BookNoteListScreen extends ConsumerWidget {
  const BookNoteListScreen({
    super.key,
    required this.userBookId,
    required this.bookTitle,
  });

  final int userBookId;
  final String bookTitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = AppColors.of(context);
    final ownerUserId = ref.watch(recordOwnerIdProvider);
    // 새 노트를 쓸 수 있는지(읽고 싶음 책은 쓰지 않는다). 책 상태를 구독해 이
    // 화면이 열려 있는 동안 상태가 바뀌어도 따라간다.
    final canWrite = ref.watch(canWriteRecordsProvider(userBookId));
    final asyncNotes = ref.watch(bookNoteListProvider(userBookId));
    // 재조회 중에도 이전 목록을 그대로 보여준다(상세에서 돌아올 때 Skeleton이
    // 깜빡이지 않게). 값이 아직 없을 때만 오류·Skeleton으로 간다.
    final notes = asyncNotes.valueOrNull;

    return Scaffold(
      backgroundColor: colors.pageBackground,
      appBar: AppBar(
        title: AppBarTitle('노트', subtitle: bookTitle),
        backgroundColor: colors.pageBackground,
        foregroundColor: colors.textStrong,
        elevation: 0,
      ),
      // 노트가 하나도 없으면 빈 상태의 "노트 쓰기"가 그 자리를 맡는다.
      floatingActionButton:
          canWrite && ownerUserId != null && notes != null && notes.isNotEmpty
          ? FloatingActionButton(
              heroTag: 'book-note-add-$userBookId',
              onPressed: () => openBookNote(
                context,
                ref,
                ownerUserId: ownerUserId,
                userBookId: userBookId,
                bookTitle: bookTitle,
              ),
              tooltip: '노트 쓰기',
              shape: const CircleBorder(),
              backgroundColor: colors.accentFill,
              foregroundColor: colors.textStrong,
              elevation: 2,
              child: const Icon(PhosphorIconsRegular.plus),
            )
          : null,
      body: BookNoteRefreshIndicator(
        child: CustomScrollView(
          key: PageStorageKey('book-note-list-$userBookId'),
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            if (asyncNotes.hasError && (notes == null || notes.isEmpty))
              SliverFillRemaining(
                hasScrollBody: false,
                child: CommunityContentErrorState(
                  error: asyncNotes.error,
                  message: '노트를 불러오지 못했습니다.',
                  onRetry: () =>
                      ref.invalidate(bookNoteListProvider(userBookId)),
                ),
              )
            else if (notes == null)
              const SliverFillRemaining(
                child: AppSkeletonBody(
                  padding: EdgeInsets.fromLTRB(20, 8, 20, 0),
                  child: AppSkeletonTextRows(),
                ),
              )
            else if (notes.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: AppStateView.empty(
                  title: '아직 노트가 없어요',
                  description: '읽으며 떠오른 생각과 기억하고 싶은 문장을 남겨 보세요.',
                  actionLabel: canWrite && ownerUserId != null ? '노트 쓰기' : null,
                  onAction: canWrite && ownerUserId != null
                      ? () => openBookNote(
                          context,
                          ref,
                          ownerUserId: ownerUserId,
                          userBookId: userBookId,
                          bookTitle: bookTitle,
                        )
                      : null,
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 96),
                sliver: SliverList.separated(
                  itemCount: notes.length,
                  separatorBuilder: (_, _) => const AppRowDivider(),
                  itemBuilder: (context, index) {
                    final summary = notes[index];
                    return BookNoteRow(
                      key: ValueKey(summary.note.id),
                      summary: summary,
                      // 목록은 최신순(updated_at DESC)이므로, 오래된 항목일수록
                      // 작은 번호가 붙도록 뒤에서부터 센다.
                      noteNumber: notes.length - index,
                      onTap: ownerUserId == null
                          ? null
                          : () => openBookNote(
                              context,
                              ref,
                              ownerUserId: ownerUserId,
                              userBookId: userBookId,
                              bookTitle: bookTitle,
                              noteId: summary.note.id,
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
}
