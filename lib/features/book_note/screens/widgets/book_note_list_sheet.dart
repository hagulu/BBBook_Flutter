import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../../shared/widgets/app_section.dart';
import '../../../../shared/widgets/app_skeleton.dart';
import '../../../../shared/widgets/app_state_view.dart';
import '../../../../shared/widgets/record_dialog_shell.dart';
import '../../../auth/providers/auth_access_providers.dart';
import '../../../book_record/providers/book_record_providers.dart';
import '../../providers/book_note_providers.dart';
import '../book_note_detail_screen.dart';
import 'book_note_row.dart';

/// 노트 상세 화면을 연다. 돌아오면 그 책의 노트 목록을 로컬 DB에서 다시 읽는다.
///
/// 상세를 연 위젯이 대기 중에 사라졌으면(책 기록 화면이 닫히는 등) 폐기된
/// [WidgetRef]를 쓰지 않도록 [context]가 살아 있을 때만 갱신한다. [noteId]가
/// 없으면 새 노트다. [openMemoComposerOnStart]를 켜면 상세가 준비된 뒤 메모 작성
/// 시트를 곧바로 띄우고, [focusMemoId]를 주면 그 메모가 화면 가운데 부근에 오도록
/// 이동한다.
Future<void> openBookNote(
  BuildContext context,
  WidgetRef ref, {
  required int ownerUserId,
  required int userBookId,
  required String bookTitle,
  int? noteId,
  bool openMemoComposerOnStart = false,
  int? focusMemoId,
  bool instant = false,
}) async {
  // [instant]면 전환 애니메이션 없이 바로 띄운다(홈 화면 위젯 바로 가기).
  final Widget Function(BuildContext) builder;
  builder = (_) => BookNoteDetailScreen(
    ownerUserId: ownerUserId,
    userBookId: userBookId,
    bookTitle: bookTitle,
    noteId: noteId,
    openMemoComposerOnStart: openMemoComposerOnStart,
    focusMemoId: focusMemoId,
    instant: instant,
  );
  await Navigator.of(context).push<void>(
    instant
        ? PageRouteBuilder<void>(
            transitionDuration: Duration.zero,
            reverseTransitionDuration: Duration.zero,
            pageBuilder: (context, _, _) => builder(context),
          )
        : MaterialPageRoute(builder: builder),
  );
  if (!context.mounted) return;
  ref.invalidate(bookNoteListProvider(userBookId));
}

/// 시트에서 고른 것. [noteId]가 null이면 "새 노트"다(시트를 그냥 닫으면 이 값
/// 자체가 null로 돌아와 구분된다).
class _NotePick {
  const _NotePick(this.noteId);

  final int? noteId;
}

/// 책 기록 상세의 "노트 기록" 시트. 한 책의 노트 전체를 시트에서 훑어보고 하나를
/// 눌러 상세로 들어가거나, 제목 줄의 "새 노트"로 새로 쓴다. 한 책에 노트가 많지
/// 않아 새 화면 없이 시트로 보여준다.
///
/// 시트는 고른 것만 돌려주고, 상세 화면은 시트가 닫힌 뒤 이 함수가 연다 — 시트의
/// context·ref는 닫히면 폐기되기 때문이다. 시트가 열려 있는 사이 바뀌었을 수 있는
/// 소유자·책·쓰기 가능 여부는 닫힌 뒤에 다시 확인한다. 서버와의 동기화는 시트에
/// 두지 않고 책 기록 상세의 당겨서 새로고침이 맡는다.
Future<void> showBookNoteSheet(
  BuildContext context,
  WidgetRef ref, {
  required int userBookId,
  required String bookTitle,
}) async {
  final openedOwnerId = ref.read(recordOwnerIdProvider);
  if (openedOwnerId == null) return;
  final pick = await showModalBottomSheet<_NotePick>(
    context: context,
    isScrollControlled: true,
    // 큰 글자에서 시트가 화면 위까지 차도 상태 표시줄을 피한다.
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _BookNoteSheet(userBookId: userBookId),
  );
  if (pick == null || !context.mounted) return;

  // 그사이 계정이 바뀌었거나 책이 사라졌으면(삭제 동기화 등) 열지 않는다. 새
  // 노트는 책 상태가 읽고 싶음으로 돌아갔으면 쓰지 않는다.
  final ownerUserId = ref.read(recordOwnerIdProvider);
  if (ownerUserId == null || ownerUserId != openedOwnerId) return;
  final latest = ref.read(bookRecordControllerProvider(userBookId)).valueOrNull;
  if (latest == null) return;
  final noteId = pick.noteId;
  if (noteId == null && !ref.read(canWriteRecordsProvider(userBookId))) return;
  await openBookNote(
    context,
    ref,
    ownerUserId: ownerUserId,
    userBookId: userBookId,
    bookTitle: latest.title,
    noteId: noteId,
  );
}

class _BookNoteSheet extends ConsumerWidget {
  const _BookNoteSheet({required this.userBookId});

  final int userBookId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ownerUserId = ref.watch(recordOwnerIdProvider);
    // 읽고 싶음 책은 새 노트를 쓰지 않는다. 책 상태를 구독해 시트가 열려 있는
    // 동안 상태가 바뀌어도 따라간다.
    final canWrite = ref.watch(canWriteRecordsProvider(userBookId));
    final asyncNotes = ref.watch(bookNoteListProvider(userBookId));
    // 재조회 중에도 이전 목록을 그대로 보여준다. 값이 아직 없을 때만
    // 오류·Skeleton으로 간다.
    final notes = asyncNotes.valueOrNull;

    final Widget body;
    if (asyncNotes.hasError && (notes == null || notes.isEmpty)) {
      body = SingleChildScrollView(
        child: AppStateView.error(
          error: asyncNotes.error,
          title: '노트를 불러오지 못했습니다.',
          onRetry: () => ref.invalidate(bookNoteListProvider(userBookId)),
          compact: true,
        ),
      );
    } else if (notes == null) {
      body = const AppSkeletonBody(child: AppSkeletonTextRows(count: 3));
    } else if (notes.isEmpty) {
      body = SingleChildScrollView(
        child: AppStateView.empty(
          title: '아직 노트가 없어요',
          description: '읽으며 떠오른 생각과 기억하고 싶은 문장을 남겨 보세요.',
          compact: true,
        ),
      );
    } else {
      body = ListView.separated(
        shrinkWrap: true,
        primary: false,
        itemCount: notes.length,
        separatorBuilder: (_, _) => const AppRowDivider(),
        itemBuilder: (context, index) {
          final summary = notes[index];
          return BookNoteRow(
            key: ValueKey(summary.note.id),
            summary: summary,
            // 목록은 최신순(updated_at DESC)이므로, 오래된 항목일수록 작은 번호가
            // 붙도록 뒤에서부터 센다.
            noteNumber: notes.length - index,
            onTap: ownerUserId == null
                ? null
                : () => Navigator.pop(context, _NotePick(summary.note.id)),
          );
        },
      );
    }

    return RecordDialogSurface(
      // 노트가 많아도 시트가 화면을 다 덮지 않게 높이에 상한을 둔다. 본문은 짧을 때는
      // 내용만큼 줄고 길 때만 스크롤된다.
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.7,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const RecordDialogHandle(),
            const SizedBox(height: RecordDialogMetrics.handleToHeader),
            RecordDialogHeader(
              title: '노트',
              trailing: canWrite && ownerUserId != null
                  ? RecordDialogHeaderButton(
                      label: '새 노트',
                      icon: PhosphorIconsRegular.plus,
                      onPressed: () =>
                          Navigator.pop(context, const _NotePick(null)),
                    )
                  : null,
            ),
            const SizedBox(height: 8),
            // 노트 행의 눌림·포커스 효과가 불투명한 시트 면에 가려지지 않도록 투명 Material 위에
            // 그린다.
            Flexible(
              child: Material(type: MaterialType.transparency, child: body),
            ),
          ],
        ),
      ),
    );
  }
}
