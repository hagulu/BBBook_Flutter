import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../shared/widgets/record_dialog_shell.dart';
import '../../../book_record/screens/widgets/entry_button.dart';
import 'book_community_preview_section.dart';

/// 책 기록 상세의 "생각나눔" 시트. 다른 독자들의 이야기로 가는 세 갈래(독자평·
/// 공개 독후감·토론) 중 하나를 고르게 하고, 고른 목적지를 돌려준다(닫으면 null).
/// 목록을 여는 일은 호출부가 한다 — 시트가 열려 있는 사이 바뀌었을 수 있는 최신
/// 책의 ISBN으로 열기 위해서다. 개수는 조회하지 않아 네트워크 요청 없이 바로
/// 열린다.
Future<BookCommunityTarget?> pickBookCommunityTarget(BuildContext context) {
  final border = AppColors.of(context).border.withValues(alpha: 0.6);
  return showModalBottomSheet<BookCommunityTarget>(
    context: context,
    isScrollControlled: true,
    // 큰 글자에서 시트가 화면 위까지 차도 상태 표시줄을 피한다.
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) => RecordDialogShell(
      title: '생각나눔',
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          EntryButton(
            label: '독자평',
            description: '다른 독자들이 남긴 한 줄 평',
            onTap: () =>
                Navigator.pop(sheetContext, BookCommunityTarget.reviews),
          ),
          Divider(height: 1, color: border),
          EntryButton(
            label: '공개 독후감',
            description: '다른 독자들이 공개한 독후감 읽어 보기',
            onTap: () =>
                Navigator.pop(sheetContext, BookCommunityTarget.reflections),
          ),
          Divider(height: 1, color: border),
          EntryButton(
            label: '토론',
            description: '책을 두고 나누는 이야기',
            onTap: () =>
                Navigator.pop(sheetContext, BookCommunityTarget.discussions),
          ),
        ],
      ),
    ),
  );
}
