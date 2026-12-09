import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../state/app_state.dart';
import '../profile_screen.dart';

/// 화면 오른쪽 위 내 정보 버튼(이름 첫 글자 동그라미). 누르면 내 정보 화면.
class ProfileButton extends StatelessWidget {
  const ProfileButton({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ProfileScreen()));

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final name = context.select<AppState, String>((s) => s.currentUser?.name ?? '');
    final letter = name.trim().isEmpty ? '나' : name.trim().characters.first;
    return Padding(
      padding: const EdgeInsets.only(left: 2, right: 10),
      child: Tooltip(
        message: '내 정보',
        child: InkResponse(
          radius: 24,
          onTap: () => open(context),
          child: CircleAvatar(
            radius: 16,
            backgroundColor: cs.primaryContainer,
            foregroundColor: cs.onPrimaryContainer,
            child: Text(letter, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
          ),
        ),
      ),
    );
  }
}
