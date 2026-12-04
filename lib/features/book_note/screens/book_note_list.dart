import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../../shared/widgets/app_state_view.dart';
import '../../../shared/widgets/community_content.dart';
import '../../auth/providers/auth_access_providers.dart';
import '../../discussion/utils/discussion_date.dart';
import '../models/book_note.dart';
import '../providers/book_note_providers.dart';
import 'book_note_detail_screen.dart';
import 'widgets/book_note_refresh_indicator.dart';

/// 책 기록 상세의 노트 탭. [bookNoteListProvider]가 로컬 DB만 조회하고,
/// 상세 화면에서 돌아오면 로컬 목록을 다시 읽는다. 서버와의 동기화(dirty
/// push + 전체/증분 새로고침)는 당겨서 새로고침([BookNoteRefreshIndicator])
/// 또는 앱 저장/수정/삭제 직후의 백그라운드 push로만 일어난다.
class BookNoteList extends ConsumerWidget {
  const BookNoteList({
    super.key,
    required this.userBookId,
    required this.bookTitle,
  });

  final int userBookId;
  final String bookTitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ownerUserId = ref.watch(recordOwnerIdProvider);
    final asyncNotes = ref.watch(bookNoteListProvider(userBookId));

    return Stack(
      children: [
        BookNoteRefreshIndicator(
          child: CustomScrollView(
            key: const PageStorageKey('book-note-list'),
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              switch (asyncNotes) {
                AsyncData(:final value) when value.isEmpty =>
                  const SliverFillRemaining(
                    hasScrollBody: false,
                    child: AppStateView.empty(
                      title: '아직 노트가 없어요',
                      description: '읽으며 떠오른 생각과 기억하고 싶은 문장을 남겨 보세요.',
                    ),
                  ),
                AsyncData(:final value) => SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 96),
                  sliver: SliverList.separated(
                    itemCount: value.length,
                    separatorBuilder: (_, _) => Divider(
                      height: 1,
                      color: AppColors.of(
                        context,
                      ).border.withValues(alpha: 0.6),
                    ),
                    itemBuilder: (context, index) {
                      final summary = value[index];
                      return _NoteRow(
                        summary: summary,
                        // 목록은 최신순(updated_at DESC)이므로, 오래된 항목일수록
                        // 작은 번호가 붙도록 뒤에서부터 센다.
                        noteNumber: value.length - index,
                        onTap: ownerUserId == null
                            ? null
                            : () => _openNote(
                                context,
                                ref,
                                ownerUserId: ownerUserId,
                                noteId: summary.note.id,
                              ),
                      );
                    },
                  ),
                ),
                AsyncError(:final error) => SliverFillRemaining(
                  hasScrollBody: false,
                  child: CommunityContentErrorState(
                    error: error,
                    message: '노트를 불러오지 못했습니다.',
                    onRetry: () =>
                        ref.invalidate(bookNoteListProvider(userBookId)),
                  ),
                ),
                _ => const SliverFillRemaining(
                  child: AppSkeletonBody(
                    padding: EdgeInsets.fromLTRB(20, 8, 20, 0),
                    child: AppSkeletonTextRows(),
                  ),
                ),
              },
            ],
          ),
        ),
        Positioned(
          right: 16,
          bottom: 16,
          child: FloatingActionButton(
            heroTag: 'book-note-add-$userBookId',
            onPressed: ownerUserId == null
                ? null
                : () => _openNote(context, ref, ownerUserId: ownerUserId),
            tooltip: '노트 추가',
            shape: const CircleBorder(),
            backgroundColor: AppColors.of(context).accentFill,
            foregroundColor: AppColors.of(context).textStrong,
            elevation: 2,
            child: const Icon(PhosphorIconsRegular.plus),
          ),
        ),
      ],
    );
  }

  Future<void> _openNote(
    BuildContext context,
    WidgetRef ref, {
    required int ownerUserId,
    int? noteId,
  }) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => BookNoteDetailScreen(
          ownerUserId: ownerUserId,
          userBookId: userBookId,
          bookTitle: bookTitle,
          noteId: noteId,
        ),
      ),
    );
    ref.invalidate(bookNoteListProvider(userBookId));
  }
}

/// 노트 한 줄. 카드 없이 번호 칸 · 제목/메타 · 쪽수만 두고 가는 선으로 나눈다.
/// 눌러서 여는 행이라는 건 목록 형태 자체로 전달하고 화살표는 쓰지 않는다.
class _NoteRow extends StatelessWidget {
  const _NoteRow({
    required this.summary,
    required this.noteNumber,
    required this.onTap,
  });

  final BookNoteSummary summary;
  final int noteNumber;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final title = summary.note.title?.trim();
    final hasTitle = title != null && title.isNotEmpty;
    final pageLabel = summary.pageLabel;
    return Semantics(
      button: onTap != null,
      label:
          '노트 $noteNumber, ${hasTitle ? title : '제목 없는 노트'}, 메모 ${summary.memoCount}개'
          '${pageLabel == null ? '' : ', $pageLabel'}',
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 30,
                child: Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    noteNumber.toString().padLeft(2, '0'),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: colors.controlInactive,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      hasTitle ? title : '제목 없는 노트',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        height: 1.3,
                        fontWeight: hasTitle
                            ? FontWeight.w600
                            : FontWeight.w500,
                        letterSpacing: -0.2,
                        color: hasTitle ? colors.textStrong : colors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '메모 ${summary.memoCount}개 · '
                      '${formatRelativeDiscussionDate(summary.note.updatedAt)}',
                      style: TextStyle(fontSize: 12, color: colors.textMuted),
                    ),
                  ],
                ),
              ),
              if (pageLabel != null) ...[
                const SizedBox(width: 12),
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(
                    pageLabel,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: colors.textMuted,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
