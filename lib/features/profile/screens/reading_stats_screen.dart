import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/app_banner_ad.dart';
import '../../../shared/widgets/app_bar_title.dart';
import '../../../shared/widgets/app_loading.dart';
import '../../../shared/widgets/app_section.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../../shared/widgets/app_state_view.dart';
import '../models/reading_stats_summary.dart';
import '../providers/reading_stats_providers.dart';
import 'widgets/reading_stats_category_chart.dart';
import 'widgets/reading_stats_monthly_chart.dart';
import 'widgets/reading_stats_tag_chart.dart';
import 'widgets/reading_stats_year_picker.dart';
import 'widgets/stat_figures.dart';

/// 구역과 구역 사이 간격. 카드 대신 구역 제목 줄이 경계를 알려 준다.
const double _sectionGap = 28;

/// 구역 제목 줄과 그 아래 내용 사이 간격.
const double _headingGap = 14;

/// 독서 리포트 화면(`docs/porting-reference/stats-screen.md`). 화면 제목과 연도
/// 선택은 AppBar에 함께 배치한다. 카드 없이 "구역 제목 + 가는 선" 아래에 숫자와
/// 차트를 바로 둔다.
class ReadingStatsScreen extends ConsumerStatefulWidget {
  const ReadingStatsScreen({super.key});

  @override
  ConsumerState<ReadingStatsScreen> createState() => _ReadingStatsScreenState();
}

class _ReadingStatsScreenState extends ConsumerState<ReadingStatsScreen> {
  int? _selectedYear;

  @override
  Widget build(BuildContext context) {
    final years = ref.watch(readingStatsYearsProvider).valueOrNull ?? const [];
    final summaryAsync = ref.watch(readingStatsSummaryProvider(_selectedYear));

    return Scaffold(
      backgroundColor: AppColors.of(context).pageBackground,
      appBar: AppBar(
        title: const AppBarTitle('독서 리포트'),
        backgroundColor: AppColors.of(context).pageBackground,
        foregroundColor: AppColors.of(context).textStrong,
        elevation: 0,
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(
              child: ReadingStatsYearPicker(
                years: years,
                selectedYear: _selectedYear,
                onChanged: (year) => setState(() => _selectedYear = year),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 이전 값이 있는데 동일 연도로 다시 로딩 중이면(백그라운드
              // 동기화로 인한 재조회 등, `bookshelfSyncVersionProvider` 참고)
              // 전체를 로딩 표시로 덮어쓰지 않고 공통
              // [AppLoadingOverlay]만 얹는다(`book_detail_screen.dart`와 같은
              // 관례). 값이 아직 없으면(최초 진입, 연도 전환 직후) Skeleton을
              // 보여준다.
              if (summaryAsync.hasValue)
                AppLoadingOverlay(
                  isLoading: summaryAsync.isLoading,
                  child: _StatsContent(
                    stats: summaryAsync.value!,
                    selectedYear: _selectedYear,
                  ),
                )
              else if (summaryAsync.hasError)
                _ErrorState(
                  error: summaryAsync.error!,
                  onRetry: () => ref.invalidate(
                    readingStatsSummaryProvider(_selectedYear),
                  ),
                )
              else
                const _LoadingState(),
            ],
          ),
        ),
      ),
    );
  }
}

/// 요약 숫자 3칸 + 차트 구역 하나 모양의 Skeleton.
class _LoadingState extends StatelessWidget {
  const _LoadingState();

  @override
  Widget build(BuildContext context) {
    return const AppSkeleton(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSkeletonLine(widthFactor: 0.2, height: 14),
          SizedBox(height: _headingGap),
          Row(
            children: [
              Expanded(child: _FigureSkeleton()),
              SizedBox(width: 16),
              Expanded(child: _FigureSkeleton()),
              SizedBox(width: 16),
              Expanded(child: _FigureSkeleton()),
            ],
          ),
          SizedBox(height: _sectionGap),
          AppSkeletonLine(widthFactor: 0.3, height: 14),
          SizedBox(height: _headingGap),
          AppSkeletonBox(height: 200, radius: 10),
        ],
      ),
    );
  }
}

class _FigureSkeleton extends StatelessWidget {
  const _FigureSkeleton();

  @override
  Widget build(BuildContext context) {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSkeletonLine(width: 52, height: 22),
        SizedBox(height: 8),
        AppSkeletonLine(width: 64, height: 11),
      ],
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: AppStateView.error(
        error: error,
        title: '독서 리포트를 불러오지 못했습니다.',
        onRetry: onRetry,
      ),
    );
  }
}

class _StatsContent extends StatelessWidget {
  const _StatsContent({required this.stats, required this.selectedYear});

  final ReadingStatsSummary stats;
  final int? selectedYear;

  @override
  Widget build(BuildContext context) {
    final moreFigures = _moreFigures(stats);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const AppSectionHeading(title: '요약', bottomSpacing: _headingGap),
        StatFigureRow(
          valueSize: 22,
          figures: [
            StatFigure(
              value: _formatThousands(stats.finishedCount),
              unit: '권',
              label: '완독',
            ),
            StatFigure(
              value: _formatThousands(stats.totalPages),
              unit: 'p',
              label: '읽은 페이지',
            ),
            StatFigure(
              value: _formatThousands(stats.noteMemoCount),
              unit: '개',
              label: '메모',
            ),
          ],
        ),
        if (stats.categoryStats.isNotEmpty) ...[
          const SizedBox(height: _sectionGap),
          const AppSectionHeading(title: '장르별 비율', bottomSpacing: _headingGap),
          ReadingStatsCategoryChart(categories: stats.categoryStats),
        ],
        if (stats.tagStats.length >= 5) ...[
          const SizedBox(height: _sectionGap),
          const AppSectionHeading(title: '태그별 통계', bottomSpacing: 8),
          ReadingStatsTagChart(tags: stats.tagStats),
        ],
        const AppBannerAd(topSpacing: 20),
        const SizedBox(height: _sectionGap),
        AppSectionHeading(
          title: '월별 완독',
          bottomSpacing: _headingGap,
          trailing: stats.monthlyYear == null
              ? null
              : Text(
                  '${stats.monthlyYear}년',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.of(context).textMuted,
                  ),
                ),
        ),
        ReadingStatsMonthlyChart(monthlyStats: stats.monthlyStats),
        if (moreFigures.isNotEmpty) ...[
          const SizedBox(height: _sectionGap),
          const AppSectionHeading(title: '추가 지표', bottomSpacing: _headingGap),
          StatFigureRow(figures: moreFigures),
        ],
        if (stats.finishedCount == 0) ...[
          const SizedBox(height: 32),
          _EmptyState(selectedYear: selectedYear),
        ],
      ],
    );
  }
}

// "많이 읽은 출판사"는 일단 표시에서 제외한다(요청에 따른 임시 제거 —
// 데이터 자체는 [ReadingStatsSummary.mostReadPublisher]에 그대로 남아 있다).
List<StatFigure> _moreFigures(ReadingStatsSummary stats) {
  return [
    if (stats.rereadCount > 0)
      StatFigure(value: '${stats.rereadCount}', unit: '회', label: '재독 횟수'),
    if (stats.masterpieceCount > 0)
      StatFigure(value: '${stats.masterpieceCount}', unit: '권', label: '인생책'),
    if (stats.averageRating != null)
      StatFigure(
        value: stats.averageRating!.toStringAsFixed(1),
        unit: '점',
        label: '평균 평점',
      ),
  ];
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.selectedYear});

  final int? selectedYear;

  @override
  Widget build(BuildContext context) {
    final year = selectedYear;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: AppStateView.empty(
        title: year == null ? '완독 기록이 없어요' : '$year년의 독서 기록이 없어요',
        description: '책을 완독하면 이곳에 기록이 쌓여요.',
      ),
    );
  }
}

String _formatThousands(int value) {
  final text = value.toString();
  final buffer = StringBuffer();
  for (var i = 0; i < text.length; i++) {
    if (i > 0 && (text.length - i) % 3 == 0) buffer.write(',');
    buffer.write(text[i]);
  }
  return buffer.toString();
}
