import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../../shared/widgets/app_section.dart';
import '../../../../shared/widgets/app_skeleton.dart';
import '../../../../shared/widgets/app_state_view.dart';
import '../../../../shared/widgets/record_dialog_shell.dart';
import '../../../auth/providers/auth_access_providers.dart';
import '../../../book_record/providers/book_record_providers.dart';
import '../../providers/book_reflection_providers.dart';
import '../book_reflection_detail_screen.dart';
import '../book_reflection_editor_screen.dart';
import 'book_reflection_row.dart';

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

/// 시트에서 고른 것. [reflectionId]가 null이면 "새 독후감"이다(시트를 그냥 닫으면
/// 이 값 자체가 null로 돌아와 구분된다).
class _ReflectionPick {
  const _ReflectionPick(this.reflectionId);

  final int? reflectionId;
}

/// 책 기록 상세의 "독후감 기록" 시트. 한 책의 독후감 전체를 시트에서 훑어보고 하나를
/// 눌러 상세로 들어가거나, 제목 줄의 "새 독후감"으로 새로 쓴다. 한 책에 독후감이
/// 많지 않아 새 화면 없이 시트로 보여준다.
///
/// 시트는 고른 것만 돌려주고, 상세·작성 화면은 시트가 닫힌 뒤 이 함수가 연다 —
/// 시트의 context·ref는 닫히면 폐기되기 때문이다. 시트가 열려 있는 사이 바뀌었을 수
/// 있는 소유자·책·쓰기 가능 여부는 닫힌 뒤에 다시 확인한다. 서버와의 동기화는 시트에
/// 두지 않고 책 기록 상세의 당겨서 새로고침이 맡는다.
Future<void> showBookReflectionSheet(
  BuildContext context,
  WidgetRef ref, {
  required int userBookId,
  required String bookTitle,
}) async {
  final openedOwnerId = ref.read(recordOwnerIdProvider);
  if (openedOwnerId == null) return;
  final pick = await showModalBottomSheet<_ReflectionPick>(
    context: context,
    isScrollControlled: true,
    // 큰 글자에서 시트가 화면 위까지 차도 상태 표시줄을 피한다.
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _BookReflectionSheet(userBookId: userBookId),
  );
  if (pick == null || !context.mounted) return;

  // 그사이 계정이 바뀌었거나 책이 사라졌으면(삭제 동기화 등) 열지 않는다. 새
  // 독후감은 책 상태가 읽고 싶음으로 돌아갔으면 쓰지 않는다.
  final ownerUserId = ref.read(recordOwnerIdProvider);
  if (ownerUserId == null || ownerUserId != openedOwnerId) return;
  final latest = ref.read(bookRecordControllerProvider(userBookId)).valueOrNull;
  if (latest == null) return;
  final reflectionId = pick.reflectionId;
  if (reflectionId == null) {
    if (!ref.read(canWriteRecordsProvider(userBookId))) return;
    await openBookReflectionEditor(
      context,
      ownerUserId: ownerUserId,
      userBookId: userBookId,
      bookTitle: latest.title,
    );
    return;
  }
  await openBookReflection(
    context,
    ownerUserId: ownerUserId,
    userBookId: userBookId,
    bookTitle: latest.title,
    reflectionId: reflectionId,
  );
}

class _BookReflectionSheet extends ConsumerWidget {
  const _BookReflectionSheet({required this.userBookId});

  final int userBookId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ownerUserId = ref.watch(recordOwnerIdProvider);
    // 읽고 싶음 책은 새 독후감을 쓰지 않는다. 책 상태를 구독해 시트가 열려 있는
    // 동안 상태가 바뀌어도 따라간다.
    final canWrite = ref.watch(canWriteRecordsProvider(userBookId));
    final showVisibility = ref.watch(canUseAccountFeaturesProvider);
    final asyncReflections = ref.watch(bookReflectionListProvider(userBookId));
    // 재조회 중에도 이전 목록을 그대로 보여준다. 값이 아직 없을 때만
    // 오류·Skeleton으로 간다.
    final reflections = asyncReflections.valueOrNull;

    final Widget body;
    if (asyncReflections.hasError &&
        (reflections == null || reflections.isEmpty)) {
      body = SingleChildScrollView(
        child: AppStateView.error(
          error: asyncReflections.error,
          title: '독후감을 불러오지 못했습니다.',
          onRetry: () => ref.invalidate(bookReflectionListProvider(userBookId)),
          compact: true,
        ),
      );
    } else if (reflections == null) {
      body = const AppSkeletonBody(child: AppSkeletonTextRows(count: 3));
    } else if (reflections.isEmpty) {
      body = SingleChildScrollView(
        child: AppStateView.empty(
          title: '아직 독후감이 없어요',
          description: '책을 읽고 떠오른 생각을 글로 남겨 보세요.',
          compact: true,
        ),
      );
    } else {
      body = ListView.separated(
        shrinkWrap: true,
        primary: false,
        itemCount: reflections.length,
        separatorBuilder: (_, _) => const AppRowDivider(),
        itemBuilder: (context, index) {
          final reflection = reflections[index];
          return BookReflectionRow(
            key: ValueKey(reflection.id),
            reflection: reflection,
            showVisibility: showVisibility,
            // 시트 안이라 본문 미리보기를 한 줄로 줄여 여러 개가 있어도 길어지지 않게
            // 한다.
            compact: true,
            onTap: ownerUserId == null
                ? null
                : () => Navigator.pop(context, _ReflectionPick(reflection.id)),
          );
        },
      );
    }

    return RecordDialogSurface(
      // 독후감이 많아도 시트가 화면을 다 덮지 않게 높이에 상한을 둔다. 본문은 짧을 때는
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
              title: '독후감',
              trailing: canWrite && ownerUserId != null
                  ? RecordDialogHeaderButton(
                      label: '새 독후감',
                      icon: PhosphorIconsRegular.plus,
                      onPressed: () =>
                          Navigator.pop(context, const _ReflectionPick(null)),
                    )
                  : null,
            ),
            const SizedBox(height: 8),
            Flexible(child: body),
          ],
        ),
      ),
    );
  }
}
