import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../core/theme/app_theme.dart';
import '../../book_community/screens/widgets/book_community_preview_section.dart';

/// 책 기록 상세의 "생각나눔" 탭.
///
/// ISBN이 있으면 [BookCommunityPreviewSection]을 보여준다. 이미 내 책장에
/// 있는 책이라 `showReviewButton: true`로 독자평 버튼을 개수 무관하게 항상
/// 띄우고, `userBookId`로 내가 이미 쓴 공개 독후감 수를 독후감 배지에서
/// 뺀다(그 책의 독후감 탭에 따로 보이므로 여기서는 "다른 사람이 쓴 개수"만
/// 의미가 있다). 독자평/공개 독후감/토론 모두 ISBN 기준 API라 직접 등록한
/// 책(ISBN 없음)에서는 진입할 수 없어, 이용할 수 없다는 안내를 화면에 보여준다.
class BookSharingList extends StatelessWidget {
  const BookSharingList({
    super.key,
    required this.userBookId,
    required this.bookTitle,
    required this.isbn13,
  });

  final int userBookId;
  final String bookTitle;

  final String? isbn13;

  @override
  Widget build(BuildContext context) {
    final isbn = isbn13;
    return ListView(
      key: const PageStorageKey('book-record-sharing'),
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 32),
      children: [
        if (isbn == null || isbn.isEmpty)
          const _NoIsbnNotice()
        else
          BookCommunityPreviewSection(
            isbn13: isbn,
            bookTitle: bookTitle,
            userBookId: userBookId,
            showReviewButton: true,
          ),
      ],
    );
  }
}

/// ISBN이 없는 책의 안내. 눌러도 이용할 수 없는 버튼을 늘어놓고 눌렀을 때만
/// 알려주는 대신, 이용할 수 없다는 사실과 이유를 화면에 바로 보여준다
/// (노트·독후감 탭의 빈 상태와 같은 규격).
class _NoIsbnNotice extends StatelessWidget {
  const _NoIsbnNotice();

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 48, 16, 0),
      child: Column(
        children: [
          Icon(
            PhosphorIconsRegular.chatsCircle,
            size: 44,
            color: colors.controlInactive,
          ),
          const SizedBox(height: 14),
          Text(
            '생각나눔을 이용할 수 없습니다.',
            style: TextStyle(
              color: colors.textStrong,
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'ISBN이 없는 책은 독자평·공개 독후감·토론을 이용할 수 없습니다.',
            textAlign: TextAlign.center,
            style: TextStyle(color: colors.textMuted, height: 1.4),
          ),
        ],
      ),
    );
  }
}
