import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../book_community/screens/widgets/book_community_preview_section.dart';
import '../../../book_community/screens/widgets/book_sharing_sheet.dart';
import '../../../book_note/providers/book_note_providers.dart';
import '../../../book_note/screens/widgets/book_note_list_sheet.dart';
import '../../../book_reflection/providers/book_reflection_providers.dart';
import '../../../book_reflection/screens/widgets/book_reflection_list_sheet.dart';
import '../../providers/book_record_providers.dart';

/// 책 기록 상세의 진입 링크 줄: 노트 · 독후감 · 생각나눔. 아이콘·윤곽선·채운 면 없이 브랜드색
/// 글자 링크만 줄 전체 폭에 균등하게 펼쳐 놓고 칸 사이 가는 세로선으로 서로 구분한다. 채운 면은 위의
/// "최신 노트에 메모 쓰기" 띠(쓰기 = 주 동작)에만 있어 이 줄은 보는 곳(보조)으로 조용히 구분된다. 내용은 이
/// 화면에 펼치지 않고 눌러서 시트로 열어 본다.
///
/// - 노트·독후감은 각각 그 책의 목록을 바텀시트로 연다(새 화면이 아니다). 개수는 보이지 않고,
///   비었거나 조회 중·실패일 때의 안내와 첫 글 쓰기는 시트가 맡는다.
/// - 생각나눔은 ISBN이 있는 책에서만 보이고, 누르면 시트에서 독자평·공개 독후감·토론을
///   고른다.
/// - 읽고 싶음 책은 새로 쓰지 않으므로 이미 쓴 기록이 있는 종류만 보인다. 조회가 실패했으면
///   시트에서 다시 시도할 수 있게 남긴다. 보일 링크가 하나도 없으면 줄 자체를 접는다.
class RecordEntryLinks extends ConsumerWidget {
  const RecordEntryLinks({
    super.key,
    required this.userBookId,
    required this.bookTitle,
    required this.isbn13,
    this.topSpacing = 16,
  });

  final int userBookId;
  final String bookTitle;
  final String? isbn13;

  /// 위 요소와의 간격.
  final double topSpacing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canWrite = ref.watch(canWriteRecordsProvider(userBookId));
    final notes = ref.watch(bookNoteListProvider(userBookId));
    final reflections = ref.watch(bookReflectionListProvider(userBookId));
    final isbn = isbn13;

    // 쓸 수 있는 책은 항상 보인다. 읽고 싶음은 기록이 있거나(또는 조회가 실패해
    // 확인할 수 없을 때만) 보인다. 재조회가 실패해도 Riverpod은 이전 값(빈
    // 목록일 수도 있다)을 쥐고 있어, 값이 없거나 비어 있을 때의 실패를 먼저 본다.
    bool visible(AsyncValue<List<Object?>> async) {
      final count = async.valueOrNull?.length;
      if (async.hasError && (count == null || count == 0)) return true;
      if (count == null) return canWrite;
      return canWrite || count > 0;
    }

    // 진행률 숫자 입력이 포커스를 쥔 채 시트·화면을 열지 않도록 먼저 푼다.
    void go(void Function() open) {
      FocusManager.instance.primaryFocus?.unfocus();
      open();
    }

    final items = <RecordEntryItem>[
      if (visible(notes))
        RecordEntryItem(
          label: '노트',
          semanticsLabel: '노트 목록 열기',
          onTap: () => go(
            () => showBookNoteSheet(
              context,
              ref,
              userBookId: userBookId,
              bookTitle: bookTitle,
            ),
          ),
        ),
      if (visible(reflections))
        RecordEntryItem(
          label: '독후감',
          // 다른 독자의 "공개 독후감"과 구분되게 내 글임을 풀어서 읽는다.
          semanticsLabel: '내 독후감 목록 열기',
          onTap: () => go(
            () => showBookReflectionSheet(
              context,
              ref,
              userBookId: userBookId,
              bookTitle: bookTitle,
            ),
          ),
        ),
      if (isbn != null && isbn.isNotEmpty)
        RecordEntryItem(
          label: '생각나눔',
          semanticsLabel: '생각나눔 항목 선택',
          onTap: () => go(() async {
            final target = await pickBookCommunityTarget(context);
            if (target == null || !context.mounted) return;
            // 시트가 열려 있는 사이 동기화로 책이 바뀌었을 수 있으니, 닫힌 뒤 최신
            // 책의 ISBN으로 연다(그사이 삭제됐거나 ISBN이 없어졌으면 열지 않는다).
            final latest = ref
                .read(bookRecordControllerProvider(userBookId))
                .valueOrNull;
            final latestIsbn = latest?.isbn13;
            if (latest == null || latestIsbn == null || latestIsbn.isEmpty) {
              return;
            }
            await openBookCommunityTarget(
              context,
              isbn13: latestIsbn,
              bookTitle: latest.title,
              target: target,
            );
          }),
        ),
    ];
    if (items.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: EdgeInsets.only(top: topSpacing),
      child: RecordEntryLinkBar(items: items),
    );
  }
}

/// 진입 링크 하나의 내용.
class RecordEntryItem {
  const RecordEntryItem({
    required this.label,
    required this.semanticsLabel,
    required this.onTap,
  });

  final String label;

  /// 화면 읽기 프로그램이 읽을 이름(예: "노트 목록 열기").
  final String semanticsLabel;
  final VoidCallback onTap;
}

const double _linkHeight = 44;

TextStyle _labelStyle(AppPalette colors) => TextStyle(
  fontSize: 13,
  height: 1.3,
  fontWeight: FontWeight.w700,
  color: colors.accentForeground,
);

/// 링크를 칸 수만큼 줄 전체 폭에 균등하게 펼치고 칸 사이에 가는 세로선을 둔다(표시
/// 전용). 글자가 커져 한 줄에 다 안 들어가면 같은 링크가 세로 목록(링크 사이 가는 선)으로
/// 바뀐다. 폭은 실제 글자 배율·굵게 보기를 적용해 재서 판단한다.
class RecordEntryLinkBar extends StatelessWidget {
  const RecordEntryLinkBar({super.key, required this.items});

  final List<RecordEntryItem> items;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final hairline = Divider(
      height: 1,
      thickness: 1,
      color: colors.border.withValues(alpha: 0.6),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final horizontal =
            constraints.hasBoundedWidth &&
            _fitsInRow(context, colors, constraints.maxWidth);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (horizontal)
              SizedBox(
                height: _linkHeight,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < items.length; i++) ...[
                      if (i > 0)
                        Center(
                          child: Container(
                            width: 1,
                            height: 14,
                            color: colors.border,
                          ),
                        ),
                      Expanded(child: _Link(item: items[i], centered: true)),
                    ],
                  ],
                ),
              )
            else
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < items.length; i++) ...[
                    if (i > 0) hairline,
                    _Link(item: items[i], centered: false),
                  ],
                ],
              ),
          ],
        );
      },
    );
  }

  /// 가장 긴 이름이 칸(좌우 여백 12dp씩 제외)에 들어가고, 한 줄 높이가 고정 높이에 들어오는지.
  /// 화면에 그려지는 Text와 같은 글자 설정으로 잰다.
  bool _fitsInRow(BuildContext context, AppPalette colors, double width) {
    final scaler = MediaQuery.textScalerOf(context);
    if (scaler.scale(13) * 1.3 > _linkHeight - 12) return false;
    final base = DefaultTextStyle.of(context).style;
    final bold = MediaQuery.boldTextOf(context);
    TextStyle effective(TextStyle style) {
      final merged = base.merge(style);
      return bold
          ? merged.merge(const TextStyle(fontWeight: FontWeight.bold))
          : merged;
    }

    var widest = 0.0;
    for (final item in items) {
      final painter = TextPainter(
        text: TextSpan(text: item.label, style: effective(_labelStyle(colors))),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      if (painter.width > widest) widest = painter.width;
      painter.dispose();
    }
    // 칸 사이 세로선(1dp)을 뺀 폭을 칸 수로 나눈다.
    final slot = (width - (items.length - 1)) / items.length;
    return slot >= widest + 24;
  }
}

/// 링크 하나. 한 줄 배치에서는 칸 전체(글자는 칸 가운데), 세로 목록에서는 줄 전체가 눌린다. 눌리는 곳은 그 영역 전체이고,
/// 눌림·키보드 포커스는 그 칸 안에만 연한 브랜드색 면으로 보인다.
class _Link extends StatelessWidget {
  const _Link({required this.item, required this.centered});

  final RecordEntryItem item;

  /// 한 줄 배치(true)인지 세로 목록(false)인지. 한 줄 배치에서는 칸 안 가운데에 놓인다.
  final bool centered;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final text = Text(
      item.label,
      style: _labelStyle(colors),
      maxLines: centered ? 1 : 2,
      overflow: TextOverflow.ellipsis,
      textAlign: centered ? TextAlign.center : TextAlign.start,
    );
    return Semantics(
      button: true,
      label: item.semanticsLabel,
      child: InkWell(
        onTap: item.onTap,
        borderRadius: BorderRadius.circular(10),
        overlayColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.focused)) {
            return colors.accentForeground.withValues(alpha: 0.20);
          }
          if (states.contains(WidgetState.pressed)) {
            return colors.accentForeground.withValues(alpha: 0.10);
          }
          return null;
        }),
        // 이름 글자는 위 Semantics의 이름으로 한 번만 읽히게 한다.
        child: ExcludeSemantics(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: _linkHeight),
            child: Padding(
              padding: centered
                  ? const EdgeInsets.symmetric(horizontal: 12)
                  : const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              child: Align(
                alignment: centered ? Alignment.center : Alignment.centerLeft,
                child: text,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
