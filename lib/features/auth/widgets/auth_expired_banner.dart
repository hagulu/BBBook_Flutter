import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../core/theme/app_theme.dart';
import '../providers/auth_notifier.dart';
import '../screens/onboarding_screen.dart';

/// 로그인이 만료되어(`requiresLogin`) 서버 동기화가 멈춘 동안 보이는 안내.
///
/// 이 상태에서는 인증이 필요한 요청이 서버로 나가기 전에 앱이 막는다
/// ([AuthNotifier.ensureSession]). 사용자가 알아채지 못하면 동기화가 조용히
/// 멈춘 채로 남으므로, 책장 상단과 마이 화면에서 인증이 풀려 있는 동안 계속
/// 보여 준다. 누르면 같은 계정으로 다시 로그인하는 화면으로 가며, 기록은
/// 그대로 남아 있다(`docs/policies/auth-session.md`).
///
/// 인증이 풀려 있지 않으면 높이가 없다 — [margin]도 보일 때만 적용된다.
class AuthExpiredBanner extends ConsumerWidget {
  const AuthExpiredBanner({super.key, this.margin = EdgeInsets.zero});

  final EdgeInsetsGeometry margin;

  void _openReauthentication(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const OnboardingScreen(reauthentication: true),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final requiresLogin = ref.watch(
      authNotifierProvider.select((auth) => auth.requiresLogin),
    );
    if (!requiresLogin) return const SizedBox.shrink();

    final colors = AppColors.of(context);
    return Padding(
      padding: margin,
      child: Semantics(
        button: true,
        excludeSemantics: true,
        label: '로그인이 만료되었습니다. 다시 로그인해야 기록이 동기화됩니다.',
        // 하위 semantics를 제외하므로 탭 동작을 여기에도 연결해야 스크린 리더로
        // 누를 수 있다.
        onTap: () => _openReauthentication(context),
        child: Material(
          color: colors.highlightGoldSurface,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => _openReauthentication(context),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(
                      PhosphorIconsFill.warningCircle,
                      size: 22,
                      color: colors.error,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '로그인이 만료되었어요',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: colors.textStrong,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '다시 로그인해야 기록이 서버와 동기화돼요. 기록은 이 기기에 그대로 남아 있어요.',
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.4,
                            color: colors.textBody,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '다시 로그인',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: colors.textStrong,
                              ),
                            ),
                            const SizedBox(width: 2),
                            Icon(
                              PhosphorIconsRegular.caretRight,
                              size: 14,
                              color: colors.textStrong,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
