import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/widgets/app_snackbar.dart';
import '../../../book_note/providers/book_note_providers.dart';
import '../../../book_reflection/providers/book_reflection_providers.dart';

/// 책 기록 상세 전체의 당겨서 새로고침. 노트와 독후감을 함께 동기화한다(최초엔
/// 전체, 이후엔 증분). 두 동기화는 계정 단위 컨트롤러가 진행 중인 작업을 공유해
/// 겹쳐 눌러도 중복 요청이 나가지 않는다. 성공은 갱신된 목록으로 전달하고,
/// 실패일 때만 한 번 알린다.
///
/// 앱바가 본문 위에 투명하게 떠 있어 본문이 화면 맨 위부터 시작하므로,
/// 새로고침 표시가 앱바 뒤에 가려지지 않게 [edgeOffset]만큼 내려서 띄운다.
class BookRecordRefreshIndicator extends ConsumerWidget {
  const BookRecordRefreshIndicator({
    super.key,
    required this.child,
    required this.edgeOffset,
  });

  final Widget child;
  final double edgeOffset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return RefreshIndicator(
      edgeOffset: edgeOffset,
      onRefresh: () async {
        await Future.wait([
          ref
              .read(bookNoteSyncControllerProvider.notifier)
              .syncNow(userInitiated: true),
          ref
              .read(bookReflectionSyncControllerProvider.notifier)
              .syncNow(userInitiated: true),
        ]);
        if (!context.mounted) return;
        final failed =
            ref.read(bookNoteSyncControllerProvider).hasError ||
            ref.read(bookReflectionSyncControllerProvider).hasError;
        if (failed) {
          AppSnackBar.error(context, '동기화에 실패했습니다. 잠시 후 다시 시도해 주세요.');
        }
      },
      child: child,
    );
  }
}
