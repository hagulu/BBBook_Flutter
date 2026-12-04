import 'package:flutter/material.dart';

import '../../../shared/widgets/app_state_view.dart';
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
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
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
/// 알려주는 대신, 이용할 수 없다는 사실과 이유를 화면에 바로 보여준다.
class _NoIsbnNotice extends StatelessWidget {
  const _NoIsbnNotice();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.5,
      child: const AppStateView(
        title: '생각나눔을 이용할 수 없어요',
        description: 'ISBN이 없는 책은 독자평·공개 독후감·토론을 이용할 수 없어요.',
      ),
    );
  }
}
