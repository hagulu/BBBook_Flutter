import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../auth/providers/auth_access_providers.dart';
import '../../../book_note/providers/book_note_providers.dart';
import '../../../book_note/screens/book_note_list_screen.dart';

/// 책 기록 상세의 "메모 작성" 한 줄 띠. 읽는 중·잠시 멈춤에서 진행 바 바로 아래에
/// 놓여, 가장 최근에 손댄(노트 또는 메모) 노트를 눌러 곧바로 메모를 쓰러 간다.
/// 눈에 띄게 꾸미지 않고 아주 연한 면의 한 줄(`✎ 메모 작성 · 12월 3일 노트`)로만
/// 두고, 아이콘은 연필 하나만 쓴다. 진행 바(가는 선)와 그 아래 버튼들 사이에서
/// 조용히 구분된다.
///
/// 눌러서 노트 상세를 열고 최신 메모로 이동한 뒤 메모 작성 시트를 바로 띄운다(시트를
/// 닫으면 노트 상세에 머문다). 노트가 없으면 아무것도 그리지 않는다 — 첫 노트는
/// 아래 "노트" 버튼으로 들어가 목록에서 시작한다. 호출부가 읽는 중·잠시 멈춤일 때만
/// 이 띠를 둔다.
class WritingNoteTile extends ConsumerWidget {
  const WritingNoteTile({
    super.key,
    required this.userBookId,
    required this.bookTitle,
  });

  final int userBookId;
  final String bookTitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ownerUserId = ref.watch(recordOwnerIdProvider);
    final notes = ref.watch(bookNoteListProvider(userBookId)).valueOrNull;
    // 목록은 최근 수정순이라 첫 항목이 가장 최근에 손댄 노트다.
    final latest = notes == null || notes.isEmpty ? null : notes.first;
    if (latest == null || ownerUserId == null) return const SizedBox.shrink();

    final colors = AppColors.of(context);
    // 제목을 안 지은 노트는 시작한 날로 부른다("12월 3일 노트").
    final name = latest.displayTitle;

    void open() {
      FocusManager.instance.primaryFocus?.unfocus();
      openBookNote(
        context,
        ref,
        ownerUserId: ownerUserId,
        userBookId: userBookId,
        bookTitle: bookTitle,
        noteId: latest.note.id,
        // "메모 작성" 그대로, 노트가 열리면 작성 시트까지 바로 띄운다.
        openMemoComposerOnStart: true,
      );
    }

    return Padding(
      // 진행 바와 간격을 둬서 두 덩어리가 구분되게 한다(그 아래 버튼과의 간격은
      // 묶어서 배치하는 쪽이 정한다).
      padding: const EdgeInsets.only(top: 16),
      child: Semantics(
        button: true,
        label: '메모 작성, $name',
        onTap: open,
        excludeSemantics: true,
        child: Material(
          color: colors.surfaceSubtle,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: open,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    // 이 영역에서 쓰는 유일한 아이콘: 메모를 쓴다는 뜻의 연필.
                    Icon(
                      PhosphorIconsRegular.pencilSimple,
                      size: 16,
                      color: colors.accentForeground,
                    ),
                    const SizedBox(width: 8),
                    // 한 문장처럼 읽히도록 동작과 노트 이름을 한 줄에 이어 둔다.
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          text: '메모 작성',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: colors.textStrong,
                          ),
                          children: [
                            TextSpan(
                              text: '  ·  $name',
                              style: TextStyle(
                                fontWeight: FontWeight.w500,
                                color: colors.textMuted,
                              ),
                            ),
                          ],
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13.5, height: 1.35),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
