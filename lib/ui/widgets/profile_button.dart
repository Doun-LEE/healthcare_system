import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../state/app_state.dart';
import '../profile_screen.dart';

/// 화면 오른쪽 위 내 정보 버튼(이름 첫 글자 동그라미 + 아래 '내 정보' 글자). 누르면 내 정보 화면.
/// 동그라미만 있으면 처음 쓰는 사람이 무슨 버튼인지 몰라(2026-12-14) 이름을 늘 같이 보여 준다 —
/// 오늘·헬스장 화면은 앱바가 빽빽해 옆으로 늘리지 않고 아래에 작게 적는다(너비는 종전과 같음).
class ProfileButton extends StatelessWidget {
  const ProfileButton({super.key});

  static const label = '내 정보';

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ProfileScreen()));

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final name = context.select<AppState, String>((s) => s.currentUser?.name ?? '');
    final letter = name.trim().isEmpty ? '나' : name.trim().characters.first;
    // 앱바 글자색(테마마다 다름)을 따라가야 어두운 앱바에서도 읽힌다.
    final fg = IconTheme.of(context).color ?? cs.onSurface;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Center(
        child: Semantics(
          button: true,
          label: label,
          excludeSemantics: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => open(context),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 44, minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    CircleAvatar(
                      radius: 13,
                      backgroundColor: cs.primaryContainer,
                      foregroundColor: cs.onPrimaryContainer,
                      child: Text(letter,
                          textScaler: TextScaler.noScaling, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5, height: 1)),
                    ),
                    const SizedBox(height: 2),
                    Text(label,
                        maxLines: 1,
                        softWrap: false,
                        // 앱바 높이가 고정이라 글자 크기 설정이 커도 넘치지 않게 조금만 따라간다.
                        textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.15),
                        style: TextStyle(fontSize: 10, height: 1.1, fontWeight: FontWeight.w700, color: fg.withValues(alpha: 0.85))),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
