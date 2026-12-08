import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../app/main_shell_layout.dart';
import '../../auth/providers/auth_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/app_alert.dart';
import '../../../shared/widgets/app_confirm.dart';
import '../../../shared/widgets/app_loading.dart';
import '../../../shared/widgets/app_section.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../../shared/widgets/app_state_view.dart';
import '../../auth/providers/auth_access_providers.dart';
import '../../auth/providers/auth_notifier.dart';
import '../../auth/screens/onboarding_screen.dart';
import '../../auth/widgets/social_login_section.dart';
import '../../book_record/screens/widgets/entry_button.dart';
import '../../record_sync/providers/logout_record_sync_provider.dart';
import '../../storage_mode/providers/storage_mode_providers.dart';
import '../models/profile_me.dart';
import '../providers/profile_providers.dart';
import 'my_discussion_answers_screen.dart';
import 'my_discussions_screen.dart';
import 'my_reflections_screen.dart';
import 'my_reviews_screen.dart';
import 'profile_edit_screen.dart';
import 'reading_stats_screen.dart';
import 'widgets/stat_figures.dart';

/// 프로필(개인 페이지) 메인 화면(`docs/porting-reference/profile-main-screen.md`).
///
/// 저장 방식(서버/로컬) 전환 등 포팅 문서 범위 밖의 기능은 이 화면이 아니라
/// [MainShell]의 프로필 탭 전용 설정 아이콘 → 별도 설정 화면에 둔다.
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 계정이 없으면 서버 프로필도, 내가 쓴 공개 글도 없다. 상단만 로그인
    // 유도로 바꾸고 로컬 데이터로 만들 수 있는 독서 리포트는 그대로 둔다.
    if (!ref.watch(canUseAccountFeaturesProvider)) {
      return const _StandaloneProfileContent();
    }

    final profileAsync = ref.watch(profileMeProvider);
    final user = ref.watch(authNotifierProvider.select((auth) => auth.user));
    final localProfile = user == null
        ? null
        : ProfileMe(
            id: user.id,
            nickname: user.nickname,
            email: null,
            profileImageUrl: user.profileImageUrl,
          );

    return profileAsync.when(
      loading: () => localProfile == null
          ? const _ProfileSkeleton()
          : _ProfileContent(profile: localProfile),
      error: (error, stackTrace) => localProfile != null
          ? _ProfileContent(profile: localProfile)
          : _CenteredMessage(
              text: '프로필을 불러오지 못했습니다.',
              action: TextButton(
                onPressed: () {
                  ref.read(apiClientProvider).requestUserRetry();
                  ref.invalidate(profileMeProvider);
                },
                child: const Text('다시 시도'),
              ),
            ),
      data: (profile) => _ProfileContent(profile: profile),
    );
  }
}

/// 구역과 구역 사이 간격. 구역 제목 줄이 경계를 알려 주므로 카드 사이 간격보다
/// 넉넉히 둔다.
const double _sectionGap = 28;

/// 로그인하지 않고 쓰는 사용자의 MY 화면.
///
/// 기존 프로필 영역 자리를 로그인 유도로 바꾸고(요구사항 6), 서버 계정을
/// 전제로 하는 "내 글 모아보기"와 로그아웃은 감춘다. 독서 리포트는 로컬
/// 서재 데이터로만 계산하므로 그대로 보여준다.
class _StandaloneProfileContent extends StatelessWidget {
  const _StandaloneProfileContent();

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        20,
        20,
        MainShellNavigationLayout.contentBottomPadding(context),
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _LoginPrompt(),
          SizedBox(height: _sectionGap),
          _ReportSection(),
        ],
      ),
    );
  }
}

/// 프로필 영역 자리에 들어가는 로그인 유도. 상자 없이 짧은 색 선 · 안내 한 줄 ·
/// 소셜 로그인 버튼만 둔다(빈 화면 공통 표현과 같은 문법).
class _LoginPrompt extends StatelessWidget {
  const _LoginPrompt();

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Container(
            width: 24,
            height: 2,
            decoration: BoxDecoration(
              color: colors.accentForeground,
              borderRadius: BorderRadius.circular(1),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Semantics(
          header: true,
          child: Text(
            '로그인하고 더 많은 기능을 사용해보세요',
            style: TextStyle(
              fontSize: 18,
              height: 1.35,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
              color: colors.textStrong,
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '기록 동기화, 독자평·토론 참여를 쓸 수 있습니다.',
          style: TextStyle(
            fontSize: 13.5,
            height: 1.6,
            color: colors.textMuted,
          ),
        ),
        const SizedBox(height: 20),
        const SocialLoginSection(compact: true),
      ],
    );
  }
}

class _CenteredMessage extends StatelessWidget {
  const _CenteredMessage({required this.text, this.action});

  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(text, style: TextStyle(color: AppColors.of(context).textMuted)),
          if (action != null) ...[const SizedBox(height: 8), action!],
        ],
      ),
    );
  }
}

/// 프로필 + 독서 리포트 + 내 글 모아보기([_ProfileContent]) 모양의 Skeleton.
/// 서버 프로필도 로컬 사용자 정보도 아직 없을 때만 쓴다.
class _ProfileSkeleton extends StatelessWidget {
  const _ProfileSkeleton();

  @override
  Widget build(BuildContext context) {
    return const AppSkeletonBody(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Column(
              children: [
                AppSkeletonCircle(size: 76),
                SizedBox(height: 10),
                AppSkeletonLine(width: 96, height: 18),
                SizedBox(height: 6),
                AppSkeletonLine(width: 140, height: 13),
              ],
            ),
          ),
          SizedBox(height: _sectionGap),
          AppSkeletonLine(widthFactor: 0.3, height: 14),
          SizedBox(height: 14),
          _StatsSkeletonRow(),
          SizedBox(height: _sectionGap),
          AppSkeletonLine(widthFactor: 0.3, height: 14),
          SizedBox(height: 6),
          _MenuRowSkeleton(),
          AppRowDivider(),
          _MenuRowSkeleton(),
        ],
      ),
    );
  }
}

/// 독서 리포트 요약 3칸이 들어올 자리의 Skeleton 내용.
class _StatsSkeletonRow extends StatelessWidget {
  const _StatsSkeletonRow();

  @override
  Widget build(BuildContext context) {
    return const Row(
      children: [
        Expanded(child: _StatsSkeletonColumn()),
        SizedBox(width: 16),
        Expanded(child: _StatsSkeletonColumn()),
        SizedBox(width: 16),
        Expanded(child: _StatsSkeletonColumn()),
      ],
    );
  }
}

class _StatsSkeletonColumn extends StatelessWidget {
  const _StatsSkeletonColumn();

  @override
  Widget build(BuildContext context) {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSkeletonLine(width: 44, height: 20),
        SizedBox(height: 8),
        AppSkeletonLine(width: 64, height: 11),
      ],
    );
  }
}

/// 내 글 모아보기 한 줄([EntryButton])이 들어올 자리의 Skeleton 내용.
class _MenuRowSkeleton extends StatelessWidget {
  const _MenuRowSkeleton();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 18),
      child: AppSkeletonLine(widthFactor: 0.25, height: 16),
    );
  }
}

class _ProfileContent extends ConsumerWidget {
  const _ProfileContent({required this.profile});

  final ProfileMe profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final requiresLogin = ref.watch(
      authNotifierProvider.select((auth) => auth.requiresLogin),
    );
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        20,
        20,
        MainShellNavigationLayout.contentBottomPadding(context),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ProfileCard(profile: profile),
          if (requiresLogin) ...[
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      const OnboardingScreen(reauthentication: true),
                ),
              ),
              icon: const Icon(PhosphorIconsRegular.signIn),
              label: const Text('기록 동기화를 위해 다시 로그인'),
            ),
          ],
          const SizedBox(height: _sectionGap),
          const _ReportSection(),
          const SizedBox(height: _sectionGap),
          const _MyContentSection(),
          const SizedBox(height: 24),
          const _LogoutButton(),
        ],
      ),
    );
  }
}

class _ProfileCard extends ConsumerWidget {
  const _ProfileCard({required this.profile});

  final ProfileMe profile;

  Future<void> _showSanction(BuildContext context, WidgetRef ref) async {
    AppLoading.show(context);
    try {
      await ref.read(authNotifierProvider.notifier).refreshCurrentUser();
    } finally {
      AppLoading.hide();
    }
    if (!context.mounted) return;
    final user = ref.read(authNotifierProvider).user;
    final sanction = user?.sanction;
    if (user?.isSanctioned != true) {
      await AppAlert.show(context, title: '징계 안내', message: '현재 징계 중이 아닙니다.');
      return;
    }

    final endsAt = sanction?.endsAt?.toLocal();
    final period = sanction?.isPermanent == true
        ? '영구 징계'
        : endsAt == null
        ? '해제 예정 정보 없음'
        : '${MaterialLocalizations.of(context).formatMediumDate(endsAt)} '
              '${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(endsAt))}까지';
    await AppAlert.show(
      context,
      title: '징계 안내',
      message:
          '사유: ${sanction?.reasonLabel?.isNotEmpty == true ? sanction!.reasonLabel! : '사유 정보 없음'}\n'
          '기간: $period\n\n'
          '공개 독후감·독자평·토론·답변 작성과 수정, 완독 책장 공개가 제한됩니다.',
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final nickname = profile.nickname ?? '사용자';
    final sanctionColor = AppColors.of(context).error;
    final isSanctioned = ref.watch(
      authNotifierProvider.select((auth) => auth.user?.isSanctioned == true),
    );
    return Semantics(
      button: true,
      label: '프로필 수정',
      explicitChildNodes: true,
      child: Material(
        color: AppColors.of(context).pageBackground,
        child: InkWell(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const ProfileEditScreen()),
          ),
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    _Avatar(
                      imageUrl: profile.profileImageUrl,
                      nickname: nickname,
                      size: 76,
                    ),
                    if (isSanctioned)
                      Positioned(
                        right: -10,
                        bottom: -8,
                        child: IconButton.filledTonal(
                          tooltip: '징계 상세 보기',
                          iconSize: 22,
                          constraints: const BoxConstraints(
                            minWidth: 36,
                            minHeight: 36,
                          ),
                          style: IconButton.styleFrom(
                            foregroundColor: sanctionColor,
                            backgroundColor: AppColors.of(context).surface,
                          ),
                          icon: const Icon(PhosphorIconsFill.warningCircle),
                          onPressed: () => _showSanction(context, ref),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  nickname,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: AppColors.of(context).textStrong,
                  ),
                ),
                if (profile.email != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    profile.email!,
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.of(context).textMuted,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({
    required this.imageUrl,
    required this.nickname,
    this.size = 56,
  });

  final String? imageUrl;
  final String nickname;
  final double size;

  @override
  Widget build(BuildContext context) {
    final url = imageUrl;
    if (url == null || url.isEmpty) {
      return CircleAvatar(
        radius: size / 2,
        backgroundColor: AppColors.of(context).accentSurface,
        child: Text(
          _initialOf(nickname),
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: AppColors.of(context).accentForeground,
          ),
        ),
      );
    }
    return ClipOval(
      child: Image.network(
        url,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) => CircleAvatar(
          radius: size / 2,
          backgroundColor: AppColors.of(context).accentSurface,
          child: Text(
            _initialOf(nickname),
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: AppColors.of(context).accentForeground,
            ),
          ),
        ),
      ),
    );
  }
}

/// 독서 리포트 구역. 제목 줄과 큰 숫자 3개를 누르면 독서 리포트 화면으로
/// 이동한다. 상자 없이 구역 제목 + 숫자만 둔다.
class _ReportSection extends ConsumerWidget {
  const _ReportSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final statsAsync = ref.watch(profileStatsSummaryProvider);
    final stats = statsAsync.valueOrNull;

    void open() => Navigator.of(
      context,
    ).push<void>(MaterialPageRoute(builder: (_) => const ReadingStatsScreen()));

    // 요약만 불러오지 못해도 리포트 화면은 열 수 있어야 한다(리포트 화면은 같은
    // 오류에서도 계산을 이어 간다). 제목 줄은 누를 수 있게 두고, 그 아래에
    // 다시 시도만 보여준다.
    if (stats == null && statsAsync.hasError) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            label: '독서 리포트 열기',
            onTap: open,
            excludeSemantics: true,
            child: InkWell(
              onTap: open,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: AppSectionHeading(
                  title: '독서 리포트',
                  bottomSpacing: 0,
                  trailing: Icon(
                    PhosphorIconsRegular.caretRight,
                    size: 14,
                    color: AppColors.of(context).controlInactive,
                  ),
                ),
              ),
            ),
          ),
          AppStateView.error(
            error: statsAsync.error,
            title: '요약을 불러오지 못했습니다.',
            onRetry: () => ref.invalidate(profileStatsSummaryProvider),
            compact: true,
          ),
        ],
      );
    }

    // 구역 전체가 하나의 시맨틱스 버튼으로 묶이면서 내부 값의 시맨틱스는
    // 제외되므로, 완독 권수·읽은 페이지·많이 읽은 분야 값을 라벨에 함께 담아
    // 스크린 리더에서도 읽히게 한다.
    final semanticsLabel = stats == null
        ? '독서 리포트, 불러오는 중'
        : '독서 리포트, 완독 ${_formatThousands(stats.finishedCount)}권, '
              '읽은 페이지 ${_formatThousands(stats.totalPages)}페이지, '
              '많이 읽은 분야 ${stats.mostReadCategory?.categoryName ?? '없음'}';

    return Semantics(
      button: true,
      label: semanticsLabel,
      onTap: open,
      excludeSemantics: true,
      child: InkWell(
        onTap: open,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppSectionHeading(
                title: '독서 리포트',
                bottomSpacing: 14,
                trailing: Icon(
                  PhosphorIconsRegular.caretRight,
                  size: 14,
                  color: AppColors.of(context).controlInactive,
                ),
              ),
              if (stats == null)
                const AppSkeleton(child: _StatsSkeletonRow())
              else
                StatFigureRow(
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
                      value: stats.mostReadCategory?.categoryName ?? '–',
                      label: '많이 읽은 분야',
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 내 글 모아보기 구역. 아이콘 타일 4개 대신 제목 줄 아래 한 줄짜리 진입 행을
/// 얇은 선으로 나눠 쌓는다(상세 화면의 진입 행과 같은 모양).
class _MyContentSection extends StatelessWidget {
  const _MyContentSection();

  @override
  Widget build(BuildContext context) {
    void open(Widget screen) => Navigator.of(
      context,
    ).push<void>(MaterialPageRoute(builder: (_) => screen));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const AppSectionHeading(title: '내 글 모아보기', bottomSpacing: 0),
        EntryButton(
          label: '독후감',
          semanticsLabel: '내가 작성한 독후감',
          onTap: () => open(const MyReflectionsScreen()),
        ),
        const AppRowDivider(),
        EntryButton(
          label: '독자평',
          semanticsLabel: '내가 작성한 독자평',
          onTap: () => open(const MyReviewsScreen()),
        ),
        const AppRowDivider(),
        EntryButton(
          label: '토론',
          semanticsLabel: '내가 작성한 토론',
          onTap: () => open(const MyDiscussionsScreen()),
        ),
        const AppRowDivider(),
        EntryButton(
          label: '토론 댓글',
          semanticsLabel: '내가 작성한 토론 댓글',
          onTap: () => open(const MyDiscussionAnswersScreen()),
        ),
      ],
    );
  }
}

class _LogoutButton extends ConsumerWidget {
  const _LogoutButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Align(
      alignment: Alignment.center,
      child: TextButton(
        onPressed: () => _logout(context, ref),
        style: TextButton.styleFrom(
          foregroundColor: AppColors.of(context).textMuted,
          padding: const EdgeInsets.symmetric(horizontal: 4),
        ),
        child: const Text(
          '로그아웃',
          style: TextStyle(fontSize: 12, decoration: TextDecoration.underline),
        ),
      ),
    );
  }

  Future<void> _logout(BuildContext context, WidgetRef ref) async {
    // 로그아웃 시 로컬 데이터 처리는 저장 방식을 따른다
    // (auth_notifier.dart의 logout()). 두 경우의 결과가 정반대라 무엇이
    // 남고 무엇이 사라지는지 먼저 정확히 알려야 한다.
    // - 로컬 저장: 서버에 사본이 없는 유일본이라 기록을 지우지 않고 계정
    //   연결만 끊는다. 이후 "로그인 없이 사용하기"로 그대로 이어 쓴다.
    // - 서버 동기화: 서버 사본이 있으므로 이 기기의 사본을 비운다. 아직
    //   올리지 못한 변경만 복구할 수 없다.
    //
    // storageModeProvider(FutureProvider)를 read해 valueOrNull만 보면, 이
    // 화면 진입 전에 아무도 이 provider를 구독하지 않았을 경우 최초 상태가
    // AsyncLoading이라 실제로 로컬 모드여도 서버 모드용 문구가 뜬다.
    // StorageModeStore.isLocal()을 직접 await해 확정된 값으로 판단한다.
    //
    // 확인 팝업·최종 동기화를 기다리는 사이 이 화면이 제거되면 [ref]를 더
    // 읽을 수 없다. 사용자가 이미 로그아웃을 골랐으므로 흐름이 끊기지 않게
    // 쓸 대상을 먼저 잡아 둔다.
    final auth = ref.read(authNotifierProvider.notifier);
    final logoutSync = ref.read(logoutRecordSyncProvider);
    final isLocal = await ref.read(storageModeStoreProvider).isLocal();
    if (!context.mounted) return;
    final confirmed = await AppConfirm.show(
      context,
      title: '로그아웃',
      message: isLocal
          ? '동기화가 꺼져 있어 기록은 이 기기에만 있습니다. 로그아웃해도 기록과 '
                '사진은 지우지 않고 계정 연결만 해제하며, "로그인 없이 사용하기"로 '
                '다시 들어오면 그대로 이어서 볼 수 있습니다. 로그아웃할까요?'
          : '로그아웃할까요?',
      confirmText: '로그아웃',
      cancelText: '취소',
      destructive: !isLocal,
    );
    if (!confirmed) return;
    if (!isLocal) {
      if (!context.mounted) return;
      if (!await _syncBeforeLogout(context, logoutSync)) return;
    }
    await auth.logout();
  }

  /// 서버 동기화 모드는 로그아웃하며 이 기기의 기록을 지우므로, 그 전에
  /// 마지막 동기화를 시도한다. 그래도 서버에 올리지 못한 기록이 남으면
  /// 로그아웃을 멈추고 다시 시도할지, 기록을 포기하고 로그아웃할지 묻는다.
  /// 팝업을 그냥 닫으면 로그아웃하지 않는다. 계속 진행해도 되면 true.
  Future<bool> _syncBeforeLogout(
    BuildContext context,
    LogoutRecordSync logoutSync,
  ) async {
    while (true) {
      AppLoading.show(context);
      final bool hasUnsynced;
      try {
        hasUnsynced = await logoutSync.syncAndCheckUnsynced();
      } finally {
        AppLoading.hide();
      }
      if (!hasUnsynced) return true;
      if (!context.mounted) return false;
      final forceLogout = await AppConfirm.choose(
        context,
        title: '로그아웃',
        message: '동기화되지 않은 기록이 있습니다. 지금 로그아웃하면 해당 기록이 삭제될 수 있습니다.',
        confirmText: '로그아웃',
        cancelText: '다시 시도',
        destructive: true,
      );
      if (forceLogout == null) return false;
      if (forceLogout) return true;
      if (!context.mounted) return false;
    }
  }
}

String _initialOf(String nickname) =>
    nickname.isEmpty ? '?' : nickname[0].toUpperCase();

String _formatThousands(int value) {
  final digits = value.abs().toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
    buffer.write(digits[i]);
  }
  return (value < 0 ? '-' : '') + buffer.toString();
}
