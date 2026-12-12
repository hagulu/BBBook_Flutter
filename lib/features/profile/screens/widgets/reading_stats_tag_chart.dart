import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../../core/theme/app_theme.dart';
import '../../models/reading_stats_summary.dart';
import 'reading_stats_reveal.dart';

const _kDefaultVisibleCount = 5;

/// 태그별 완독 권수를 가로 막대 그래프로 표시한다. [tags]는 이미 개수
/// 내림차순으로 정렬돼 있다고 가정한다(`reading_stats_calculator.dart`).
/// 기본 5개만 보여주고, 5개를 초과하면 "더보기"로 전체를 펼친다.
class ReadingStatsTagChart extends StatefulWidget {
  const ReadingStatsTagChart({super.key, required this.tags});

  final List<ReadingStatsTag> tags;

  @override
  State<ReadingStatsTagChart> createState() => _ReadingStatsTagChartState();
}

class _ReadingStatsTagChartState extends State<ReadingStatsTagChart> {
  bool _showAll = false;

  @override
  Widget build(BuildContext context) {
    final tags = widget.tags;
    final maxCount = tags.isEmpty ? 0 : tags.first.count;
    final hasMore = tags.length > _kDefaultVisibleCount;

    final visibleTags = _showAll ? tags : tags.take(_kDefaultVisibleCount);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          container: true,
          label: _semanticsLabel(visibleTags),
          excludeSemantics: true,
          child: ReadingStatsReveal(
            builder: (context, revealed) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (order, tag)
                    in tags.take(_kDefaultVisibleCount).indexed)
                  _TagBarRow(
                    tag: tag,
                    maxCount: maxCount,
                    revealed: revealed,
                    order: order,
                  ),
                if (hasMore)
                  AnimatedSize(
                    duration: const Duration(milliseconds: 240),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.topCenter,
                    child: _showAll
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              // 펼친 행은 등장 애니메이션 없이 바로 최종
                              // 길이로 보인다(펼칠 때마다 수백 개가 다시
                              // 재생되지 않게).
                              for (final tag in tags.skip(
                                _kDefaultVisibleCount,
                              ))
                                _TagBarRow(
                                  tag: tag,
                                  maxCount: maxCount,
                                  revealed: true,
                                ),
                            ],
                          )
                        : const SizedBox(width: double.infinity),
                  ),
              ],
            ),
          ),
        ),
        if (hasMore) ...[
          const SizedBox(height: 4),
          Align(
            child: TextButton(
              onPressed: () => setState(() => _showAll = !_showAll),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.of(context).accentForeground,
                minimumSize: const Size(96, 40),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 160),
                    child: Text(
                      _showAll ? '접기' : '더보기',
                      key: ValueKey(_showAll),
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  AnimatedRotation(
                    turns: _showAll ? .5 : 0,
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOutCubic,
                    child: const Icon(PhosphorIconsRegular.caretDown, size: 16),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// 막대 하나가 차오르는 시간. 순서([_TagBarRow.order])마다 조금씩 늦게
/// 시작해 위에서부터 차례로 차오른다.
const _kBarDuration = Duration(milliseconds: 900);
const _kBarStagger = .09;

class _TagBarRow extends StatelessWidget {
  const _TagBarRow({
    required this.tag,
    required this.maxCount,
    required this.revealed,
    this.order,
  });

  final ReadingStatsTag tag;
  final int maxCount;

  /// 화면에 보이기 전에는 막대를 비워 두었다가 보이면 차오른다.
  final bool revealed;

  /// 함께 차오르는 막대 묶음 안에서의 순서(위에서부터 0). null이면 등장
  /// 애니메이션 없이 최종 길이로 그린다.
  final int? order;

  /// 채워진 막대. 순서가 없거나 "애니메이션 줄이기"가 켜져 있으면 바로 최종
  /// 길이로, 아니면 화면에 보인 뒤 0에서 차오른다.
  Widget _bar(BuildContext context, double maxWidth, double ratio) {
    final fill = DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.of(context).progressFill,
        borderRadius: BorderRadius.circular(4),
      ),
    );
    final order = this.order;
    if (order == null || MediaQuery.disableAnimationsOf(context)) {
      return SizedBox(height: 8, width: maxWidth * ratio, child: fill);
    }
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: revealed ? ratio : 0),
      duration: _kBarDuration,
      curve: Interval(
        (order * _kBarStagger).clamp(0.0, 0.4),
        1,
        curve: Curves.easeOutCubic,
      ),
      builder: (context, value, child) =>
          SizedBox(height: 8, width: maxWidth * value, child: child),
      child: fill,
    );
  }

  @override
  Widget build(BuildContext context) {
    final ratio = maxCount <= 0 ? 0.0 : (tag.count / maxCount).clamp(0.0, 1.0);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  tag.tagName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppColors.of(context).textStrong,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${tag.count}권',
                maxLines: 1,
                style: TextStyle(
                  color: AppColors.of(context).textStrong,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          LayoutBuilder(
            builder: (context, constraints) {
              return Stack(
                alignment: Alignment.centerLeft,
                children: [
                  Container(
                    height: 8,
                    decoration: BoxDecoration(
                      color: AppColors.of(context).border,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  _bar(context, constraints.maxWidth, ratio),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

String _semanticsLabel(Iterable<ReadingStatsTag> tags) {
  final items = tags.map((tag) => '${tag.tagName} ${tag.count}권').join(', ');
  return '태그별 완독 가로 막대 그래프. $items';
}
