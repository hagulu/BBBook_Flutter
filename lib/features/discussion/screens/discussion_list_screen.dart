import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/ads/ad_slot_planner.dart';
import '../../../shared/ads/ads_enabled_provider.dart';
import '../../../shared/widgets/app_bar_title.dart';
import '../../../shared/widgets/app_inline_banner_ad.dart';
import '../../../shared/widgets/app_state_view.dart';
import '../../../shared/widgets/community_content.dart';
import '../../auth/providers/auth_access_providers.dart';
import '../../auth/widgets/sanction_restricted_alert.dart';
import '../models/discussion_topic.dart';
import '../providers/discussion_providers.dart';
import 'discussion_detail_screen.dart';
import 'discussion_form_screen.dart';
import 'widgets/discussion_topic_card.dart';

/// 책 한 권의 주제 토론 목록(`/books/{isbn}/discussions` 대응).
///
/// 필터는 "열린 토론"(기본)/"전체" 두 가지이며, 전체를 고르면 `includeClosed`로
/// 다시 조회한다. 목록은 커서 기반 무한 스크롤이다.
class DiscussionListScreen extends ConsumerStatefulWidget {
  const DiscussionListScreen({
    super.key,
    required this.isbn13,
    required this.bookTitle,
  });

  final String isbn13;
  final String bookTitle;

  @override
  ConsumerState<DiscussionListScreen> createState() =>
      _DiscussionListScreenState();
}

class _DiscussionListScreenState extends ConsumerState<DiscussionListScreen> {
  final _scrollController = ScrollController();
  bool _includeClosed = false;

  DiscussionListArgs get _args =>
      (isbn13: widget.isbn13, includeClosed: _includeClosed);

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 200) {
      ref.read(discussionListControllerProvider(_args).notifier).loadMore();
    }
  }

  Future<void> _openForm() async {
    final createdId = await Navigator.of(context).push<int>(
      MaterialPageRoute(
        builder: (_) => DiscussionFormScreen.create(
          isbn13: widget.isbn13,
          bookTitle: widget.bookTitle,
        ),
      ),
    );
    if (!mounted) return;
    if (createdId != null) {
      await _openDetail(createdId);
    }
  }

  Future<void> _openDetail(int topicId) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => DiscussionDetailScreen(topicId: topicId),
      ),
    );
    if (!mounted) return;
    // 상세에서 작성/수정/닫기/삭제가 일어났을 수 있어 목록을 최신화한다.
    await ref.read(discussionListControllerProvider(_args).notifier).refresh();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(discussionListControllerProvider(_args));
    final adsEnabled = ref.watch(adsEnabledProvider);

    return Scaffold(
      appBar: AppBar(
        title: AppBarTitle(widget.bookTitle, subtitle: '주제 토론'),
        backgroundColor: AppColors.of(context).pageBackground,
        foregroundColor: AppColors.of(context).textStrong,
        elevation: 0,
      ),
      body: SafeArea(
        top: false,
        child: switch (state) {
          AsyncData(:final value) => _TopicList(
            scrollController: _scrollController,
            state: value,
            includeClosed: _includeClosed,
            onFilterChanged: (value) => setState(() => _includeClosed = value),
            onRefresh: () => ref
                .read(discussionListControllerProvider(_args).notifier)
                .refresh(),
            onOpen: _openDetail,
            adsEnabled: adsEnabled,
          ),
          AsyncError(:final error) => CommunityContentErrorState(
            error: error,
            message: '토론을 불러오지 못했습니다.',
            onRetry: () =>
                ref.invalidate(discussionListControllerProvider(_args)),
          ),
          _ => const CommunityContentLoadingState(),
        },
      ),
      // 토론 목록 조회는 인증이 필요 없지만 작성은 계정이 있어야 한다.
      floatingActionButton: ref.watch(canUseAccountFeaturesProvider)
          ? FloatingActionButton(
              onPressed: ref.watch(canPublishCommunityContentProvider)
                  ? _openForm
                  : () => showSanctionRestrictedAlert(context),
              tooltip: '토론 작성',
              shape: const CircleBorder(),
              backgroundColor: AppColors.of(context).accentFill,
              foregroundColor: AppColors.of(context).textStrong,
              elevation: 2,
              child: const Icon(PhosphorIconsRegular.plus),
            )
          : null,
    );
  }
}

class _TopicList extends StatelessWidget {
  const _TopicList({
    required this.scrollController,
    required this.state,
    required this.includeClosed,
    required this.onFilterChanged,
    required this.onRefresh,
    required this.onOpen,
    required this.adsEnabled,
  });

  final ScrollController scrollController;
  final DiscussionListState<DiscussionTopic> state;
  final bool includeClosed;
  final ValueChanged<bool> onFilterChanged;
  final Future<void> Function() onRefresh;
  final void Function(int topicId) onOpen;
  final bool adsEnabled;

  @override
  Widget build(BuildContext context) {
    final filterRow = CommunityContentListHeader(
      title: '함께 나누는 생각',
      subtitle: '같은 책, 서로 다른 시선',
      trailing: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          _FilterChip(
            label: '열린 토론',
            isSelected: !includeClosed,
            onTap: () => onFilterChanged(false),
          ),
          _FilterChip(
            label: '전체',
            isSelected: includeClosed,
            onTap: () => onFilterChanged(true),
          ),
        ],
      ),
    );

    if (state.items.isEmpty) {
      return RefreshIndicator(
        onRefresh: onRefresh,
        child: ListView(
          controller: scrollController,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 24),
          children: [
            filterRow,
            // 높이를 고정하지 않고 최소 높이만 준다. 가로 화면이나 큰 글자에서
            // 안내·버튼이 배정된 높이보다 커지면 넘치지 않고 목록과 함께 스크롤된다.
            ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: MediaQuery.sizeOf(context).height * 0.45,
              ),
              // 열린 토론만 보는 중이면 마감된 토론이 있을 수 있어, 전체로 바꿔
              // 볼 길을 같이 알려 준다.
              child: includeClosed
                  ? const AppStateView.empty(title: '아직 등록된 토론이 없어요')
                  : AppStateView.empty(
                      title: '지금 열린 토론이 없어요',
                      description: '마감된 토론도 함께 볼 수 있어요.',
                      actionLabel: '전체 토론 보기',
                      onAction: () => onFilterChanged(true),
                    ),
            ),
          ],
        ),
      );
    }

    // 토론 목록에 8행마다 배너 광고를 끼워 넣는다(맨 위 필터 행은 제외).
    // adsEnabled가 꺼져 있으면(추후 광고 제거 구매 등) 광고 항목 자체를
    // 끼워 넣지 않는다.
    final entries = adsEnabled
        ? interleaveAdSlots(state.items, rowsPerAd: 8)
        : [for (final item in state.items) ItemAdSlotEntry(item)];

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView.separated(
        controller: scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 112),
        itemCount: 1 + entries.length + (state.isLoadingMore ? 1 : 0),
        separatorBuilder: (_, index) => index == 0
            ? const SizedBox.shrink()
            : const CommunityContentDivider(),
        itemBuilder: (context, index) {
          if (index == 0) return filterRow;
          final itemIndex = index - 1;
          if (itemIndex >= entries.length) {
            return const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: CommunityContentPageLoader(),
            );
          }
          final entry = entries[itemIndex];
          return switch (entry) {
            ItemAdSlotEntry(:final item) => DiscussionTopicCard(
              key: ValueKey(item.id),
              topic: item,
              onTap: () => onOpen(item.id),
            ),
            AdAdSlotEntry(:final afterCount) => AppInlineBannerAd(
              key: ValueKey('discussion-ad-$afterCount'),
            ),
          };
        },
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: isSelected,
      onSelected: (_) => onTap(),
      showCheckmark: false,
      selectedColor: AppColors.of(context).accentFill,
      backgroundColor: AppColors.of(context).pageBackground,
      side: BorderSide(
        color: isSelected ? Colors.transparent : AppColors.of(context).border,
      ),
      shape: const StadiumBorder(),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      labelStyle: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: isSelected
            ? AppColors.of(context).textStrong
            : AppColors.of(context).textMuted,
      ),
    );
  }
}
