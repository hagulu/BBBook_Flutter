import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/app_bar_title.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../../shared/widgets/app_state_view.dart';
import '../../../shared/widgets/community_content.dart';
import '../../auth/providers/auth_access_providers.dart';
import '../../book_record/providers/book_record_providers.dart';
import '../providers/book_reflection_providers.dart';
import 'book_reflection_detail_screen.dart';
import 'book_reflection_editor_screen.dart';
import 'widgets/book_reflection_refresh_indicator.dart';
import 'widgets/book_reflection_row.dart';

/// 독후감 상세(읽기·수정·삭제 진입) 화면을 연다.
Future<void> openBookReflection(
  BuildContext context, {
  required int ownerUserId,
  required int userBookId,
  required String bookTitle,
  required int reflectionId,
}) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => BookReflectionDetailScreen(
        ownerUserId: ownerUserId,
        userBookId: userBookId,
        bookTitle: bookTitle,
        reflectionId: reflectionId,
      ),
    ),
  );
}

/// 새 독후감 작성 화면을 연다. 저장·공개 전환·삭제는 동기화 버전
/// ([bookReflectionSyncVersionProvider])으로 목록이 알아서 다시 읽으므로 돌아온
/// 뒤 따로 갱신하지 않는다.
Future<void> openBookReflectionEditor(
  BuildContext context, {
  required int ownerUserId,
  required int userBookId,
  required String bookTitle,
}) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => BookReflectionEditorScreen(
        ownerUserId: ownerUserId,
        userBookId: userBookId,
        bookTitle: bookTitle,
      ),
    ),
  );
}

/// 한 책의 독후감 전체 목록. 책 기록 상세는 독후감을 펼치지 않고, 진입줄의
/// "독후감"으로 이 화면에 들어와 읽고 쓴다. [bookReflectionListProvider]가 로컬 DB만
/// 조회한다. 서버와의 동기화(전체/증분 새로고침)는 당겨서 새로고침
/// ([BookReflectionRefreshIndicator])으로만 일어난다 — 노트 목록
/// (`BookNoteListScreen`)과 같은 원칙.
class BookReflectionListScreen extends ConsumerWidget {
  const BookReflectionListScreen({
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
    // 새 독후감을 쓸 수 있는지(읽고 싶음 책은 쓰지 않는다). 책 상태를 구독해
    // 이 화면이 열려 있는 동안 상태가 바뀌어도 따라간다.
    final canWrite = ref.watch(canWriteRecordsProvider(userBookId));
    final showVisibility = ref.watch(canUseAccountFeaturesProvider);
    final asyncReflections = ref.watch(bookReflectionListProvider(userBookId));
    // 재조회 중에도 이전 목록을 그대로 보여준다. 값이 아직 없을 때만
    // 오류·Skeleton으로 간다.
    final reflections = asyncReflections.valueOrNull;

    return Scaffold(
      backgroundColor: colors.pageBackground,
      appBar: AppBar(
        title: AppBarTitle('독후감', subtitle: bookTitle),
        backgroundColor: colors.pageBackground,
        foregroundColor: colors.textStrong,
        elevation: 0,
      ),
      // 독후감이 하나도 없으면 빈 상태의 "독후감 쓰기"가 그 자리를 맡는다.
      floatingActionButton:
          canWrite &&
              ownerUserId != null &&
              reflections != null &&
              reflections.isNotEmpty
          ? FloatingActionButton(
              heroTag: 'book-reflection-add-$userBookId',
              onPressed: () => openBookReflectionEditor(
                context,
                ownerUserId: ownerUserId,
                userBookId: userBookId,
                bookTitle: bookTitle,
              ),
              tooltip: '독후감 쓰기',
              shape: const CircleBorder(),
              backgroundColor: colors.accentFill,
              foregroundColor: colors.textStrong,
              elevation: 2,
              child: const Icon(PhosphorIconsRegular.plus),
            )
          : null,
      body: BookReflectionRefreshIndicator(
        child: CustomScrollView(
          key: PageStorageKey('book-reflection-list-$userBookId'),
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            if (asyncReflections.hasError &&
                (reflections == null || reflections.isEmpty))
              SliverFillRemaining(
                hasScrollBody: false,
                child: CommunityContentErrorState(
                  error: asyncReflections.error,
                  message: '독후감을 불러오지 못했습니다.',
                  onRetry: () =>
                      ref.invalidate(bookReflectionListProvider(userBookId)),
                ),
              )
            else if (reflections == null)
              const SliverFillRemaining(
                child: AppSkeletonBody(
                  padding: EdgeInsets.fromLTRB(24, 8, 24, 0),
                  child: AppSkeletonTextRows(),
                ),
              )
            else if (reflections.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: AppStateView.empty(
                  title: '아직 독후감이 없어요',
                  description: '책을 읽고 떠오른 생각을 글로 남겨 보세요.',
                  actionLabel: canWrite && ownerUserId != null
                      ? '독후감 쓰기'
                      : null,
                  onAction: canWrite && ownerUserId != null
                      ? () => openBookReflectionEditor(
                          context,
                          ownerUserId: ownerUserId,
                          userBookId: userBookId,
                          bookTitle: bookTitle,
                        )
                      : null,
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 96),
                sliver: SliverList.separated(
                  itemCount: reflections.length,
                  separatorBuilder: (_, _) => const CommunityContentDivider(),
                  itemBuilder: (context, index) {
                    final reflection = reflections[index];
                    return BookReflectionRow(
                      key: ValueKey(reflection.id),
                      reflection: reflection,
                      showVisibility: showVisibility,
                      onTap: ownerUserId == null
                          ? null
                          : () => openBookReflection(
                              context,
                              ownerUserId: ownerUserId,
                              userBookId: userBookId,
                              bookTitle: bookTitle,
                              reflectionId: reflection.id,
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
