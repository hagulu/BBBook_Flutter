import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../../core/network/patch_field.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../shared/widgets/record_dialog_shell.dart';
import '../../../bookshelf/models/book_item.dart';
import '../../../bookshelf/models/record_patch.dart';
import '../../providers/book_record_providers.dart';
import 'icon_option_selector.dart';
import 'record_input_panel.dart';
import 'star_rating.dart';

/// 별점·한줄 평·명작·또 볼래를 한 시트에서 함께 고친다. 정보 화면에는 별과 한줄
/// 평, 켜진 표시의 아이콘만 조용히 보이고, 고치는 일은 이 시트에서만 한다.
///
/// 시트 안의 값은 초안이고, 저장을 눌러야 바뀐 항목만 한 번에 반영된다(배경을
/// 눌러 닫으면 버려진다). [canRate]가 false(완독 전)면 별점과 한줄 평은 숨기고
/// 표시만 보여준다. [focusReview]가 true면(정보 화면의 한줄 평을 눌러 열었을 때)
/// 열자마자 한줄 평 입력에 커서가 놓인다.
Future<void> showRatingSheet(
  BuildContext context, {
  required int userBookId,
  required BookItem book,
  required bool canRate,
  bool focusReview = false,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (context) => _RatingSheet(
      userBookId: userBookId,
      book: book,
      canRate: canRate,
      focusReview: focusReview,
    ),
  );
}

class _RatingSheet extends ConsumerStatefulWidget {
  const _RatingSheet({
    required this.userBookId,
    required this.book,
    required this.canRate,
    required this.focusReview,
  });

  final int userBookId;
  final BookItem book;
  final bool canRate;
  final bool focusReview;

  @override
  ConsumerState<_RatingSheet> createState() => _RatingSheetState();
}

class _RatingSheetState extends ConsumerState<_RatingSheet> {
  late final _review = TextEditingController(
    text: widget.book.shortReview ?? '',
  );
  late double _rating = widget.book.myRating ?? 0;
  late bool _isMasterpiece = widget.book.isMasterpiece;
  late bool _wantToReread = widget.book.wantToReread;

  @override
  void dispose() {
    _review.dispose();
    super.dispose();
  }

  /// 바뀐 항목만 한 번의 수정 요청으로 보낸다. 안 바뀌었으면 요청 없이 닫는다.
  Future<void> _save() async {
    final book = widget.book;
    final review = _review.text.trim();
    final patch = RecordPatch(
      // 같은 별을 다시 눌러 0이 된 것은 "0점"이 아니라 평가 삭제라 명시적
      // null로 보낸다.
      myRating: widget.canRate && _rating != (book.myRating ?? 0)
          ? (_rating == 0
                ? const PatchField.clear()
                : PatchField.value(_rating))
          : null,
      // 입력을 비웠으면 "지움"(명시적 null)이다 — 빈 문자열을 그대로 보내면
      // 서버가 삭제가 아니라 빈 값으로 저장한다.
      shortReview: widget.canRate && review != (book.shortReview ?? '')
          ? (review.isEmpty
                ? const PatchField.clear()
                : PatchField.value(review))
          : null,
      isMasterpiece: _isMasterpiece != book.isMasterpiece
          ? _isMasterpiece
          : null,
      wantToReread: _wantToReread != book.wantToReread ? _wantToReread : null,
    );
    final changed =
        patch.myRating != null ||
        patch.shortReview != null ||
        patch.isMasterpiece != null ||
        patch.wantToReread != null;
    Navigator.of(context).pop();
    if (!changed) return;
    await ref
        .read(bookRecordControllerProvider(widget.userBookId).notifier)
        .updateRecord(patch);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return RecordDialogShell(
      title: widget.canRate ? '별점과 한줄 평' : '표시',
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.canRate) ...[
            Center(
              child: StarRatingInput(
                rating: _rating,
                size: 34,
                extent: 50,
                onChanged: (value) => setState(() => _rating = value),
              ),
            ),
            const SizedBox(height: 16),
          ],
          Row(
            children: [
              Expanded(
                child: BoolIconOption(
                  label: '명작',
                  compact: true,
                  value: _isMasterpiece,
                  filledIcon: PhosphorIconsFill.crown,
                  regularIcon: PhosphorIconsRegular.crown,
                  // 옅은 면 위 글자도 읽히는 호박색 토큰(정보 화면의 켜진 표시와
                  // 같은 색).
                  activeColor: colors.memoThoughtForeground,
                  onChanged: (value) => setState(() => _isMasterpiece = value),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: BoolIconOption(
                  // 완독 팝업과 같은 반말 라벨 — "내가 나에게 남기는 기록" 원칙.
                  label: '또 볼래',
                  compact: true,
                  value: _wantToReread,
                  filledIcon: PhosphorIconsFill.repeat,
                  regularIcon: PhosphorIconsRegular.repeat,
                  activeColor: colors.error,
                  onChanged: (value) => setState(() => _wantToReread = value),
                ),
              ),
            ],
          ),
          if (widget.canRate) ...[
            const SizedBox(height: 16),
            RecordInputPanel(
              controller: _review,
              autofocus: widget.focusReview,
              minLines: 3,
              maxLines: 5,
              maxLength: 150,
              hintText: '이 책에 대한 한 줄 평을 남겨보세요.',
            ),
          ],
        ],
      ),
      buttons: [RecordDialogButton(label: '저장', onPressed: _save)],
    );
  }
}
