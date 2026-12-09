import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../book_record/models/record_labels.dart';
import '../../../bookshelf/providers/bookshelf_providers.dart';
import '../../providers/unified_search_providers.dart';
import '../../services/unified_search_service.dart';

/// 통합 검색 필터 패널(명작/독서 상태/카테고리/태그/난이도). 완독 탭에 있던
/// 필터를 옮겨 오며 독서 상태를 더했다. 명작은 항상 맨 위, 독서 상태는 5종,
/// 난이도는 [DifficultyLevel] 3종 고정 노출이고, 카테고리/태그는 로컬 DB의
/// 책장 책에서 실제 사용 중인 값만 distinct로 추출한다(서버 카테고리/태그
/// API는 사용 안 함).
///
/// `RecordDialogShell`의 바텀시트 콘텐츠로 쓰이므로 자체 표면(배경·모서리)은
/// 갖지 않는다.
class SearchFilterPanel extends ConsumerWidget {
  const SearchFilterPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filter = ref.watch(
      unifiedSearchQueryProvider.select((query) => query.filter),
    );
    final notifier = ref.read(unifiedSearchQueryProvider.notifier);
    final categories =
        ref.watch(shelfCategoryOptionsProvider).valueOrNull ?? const [];
    final tags = ref.watch(shelfTagOptionsProvider).valueOrNull ?? const [];
    final categoryColors = {
      for (final category
          in ref.watch(bookCategoriesProvider).valueOrNull ?? const [])
        category.name: category.color,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            SearchFilterChip(
              label: '명작',
              selected: filter.masterpieceOnly,
              selectedColor: AppColors.highlightGold,
              selectedTextColor: AppColors.of(context).textStrong,
              selectedBorderColor: null,
              leading: Icon(
                filter.masterpieceOnly
                    ? PhosphorIconsFill.crown
                    : PhosphorIconsRegular.crown,
                size: 14,
                color: filter.masterpieceOnly
                    ? AppColors.of(context).textStrong
                    : AppColors.of(context).textMuted,
              ),
              onTap: () => notifier.setMasterpieceOnly(!filter.masterpieceOnly),
            ),
          ],
        ),
        const SizedBox(height: 16),
        const _SectionLabel('독서 상태'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            SearchFilterChip(
              label: '전체',
              selected: filter.statuses.isEmpty,
              onTap: notifier.clearStatuses,
            ),
            for (final status in UnifiedSearchService.statusSectionOrder)
              SearchFilterChip(
                label: status.label,
                selected: filter.statuses.contains(status),
                onTap: () => notifier.toggleStatus(status),
              ),
          ],
        ),
        const SizedBox(height: 16),
        if (categories.isNotEmpty) ...[
          const _SectionLabel('카테고리'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              SearchFilterChip(
                label: '전체',
                selected: filter.categories.isEmpty,
                onTap: notifier.clearCategories,
              ),
              for (final category in categories)
                SearchFilterChip(
                  label: category,
                  selected: filter.categories.contains(category),
                  leading: _CategoryColorDot(
                    color:
                        categoryColors[category] ??
                        AppColors.of(context).controlInactive,
                  ),
                  onTap: () => notifier.toggleCategory(category),
                ),
            ],
          ),
          const SizedBox(height: 16),
        ],
        if (tags.isNotEmpty) ...[
          const _SectionLabel('태그'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final tag in tags)
                SearchFilterChip(
                  label: '#${tag.name}',
                  selected: filter.tagIds.contains(tag.id),
                  onTap: () => notifier.toggleTag(tag.id),
                ),
            ],
          ),
          const SizedBox(height: 16),
        ],
        const _SectionLabel('난이도'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            SearchFilterChip(
              label: '전체',
              selected: filter.difficulty == null,
              onTap: () => notifier.setDifficulty(null),
            ),
            for (final level in DifficultyLevel.values)
              SearchFilterChip(
                label: level.label,
                selected: filter.difficulty == level.apiValue,
                onTap: () => notifier.setDifficulty(level.apiValue),
              ),
          ],
        ),
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: AppColors.of(context).textMuted,
      ),
    );
  }
}

class _CategoryColorDot extends StatelessWidget {
  const _CategoryColorDot({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(shape: BoxShape.circle, color: color),
    );
  }
}

/// 필터 시트의 선택 알약. 검색 결과 유형(책·노트·독후감) 선택도 같은 모양을 쓴다.
class SearchFilterChip extends StatelessWidget {
  const SearchFilterChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.leading,
    this.selectedColor,
    this.selectedTextColor,
    this.selectedBorderColor,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget? leading;
  final Color? selectedColor;
  final Color? selectedTextColor;
  final Color? selectedBorderColor;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: selected
                ? (selectedColor ?? AppColors.of(context).accentFill)
                : AppColors.of(context).surfaceSubtle,
            borderRadius: BorderRadius.circular(999),
            // 밝은 선택 배경은 보더를 함께 써서 상태를 명확히 구분한다.
            border: selected
                ? Border.all(
                    color:
                        selectedBorderColor ??
                        AppColors.of(context).accentForeground,
                    width: 1.2,
                  )
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (leading != null) ...[leading!, const SizedBox(width: 6)],
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: selected
                      ? (selectedTextColor ?? AppColors.of(context).textStrong)
                      : AppColors.of(context).textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 필터 바텀시트 제목줄 오른쪽의 "초기화" 버튼. 검색어는 필터 기준이
/// 아니므로 건드리지 않고 필터 기준만 지운다. 지울 기준이 없으면(활성 필터
/// 0개) 아예 표시하지 않는다.
class SearchFilterResetButton extends ConsumerWidget {
  const SearchFilterResetButton({super.key, required this.onReset});

  /// 필터 기준 초기화 직후 호출된다(결과 목록을 맨 위로 되돌리는 용도).
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeCount = ref.watch(
      unifiedSearchQueryProvider.select((query) => query.filter.activeCount),
    );
    if (activeCount == 0) return const SizedBox.shrink();
    return TextButton.icon(
      style: TextButton.styleFrom(
        minimumSize: const Size(0, 32),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        foregroundColor: AppColors.of(context).accentForeground,
        backgroundColor: AppColors.of(
          context,
        ).accentSurface.withValues(alpha: 0.4),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      ),
      onPressed: () {
        ref.read(unifiedSearchQueryProvider.notifier).resetFilter();
        onReset();
      },
      icon: const Icon(PhosphorIconsRegular.arrowsClockwise, size: 14),
      label: const Text(
        '초기화',
        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
    );
  }
}
