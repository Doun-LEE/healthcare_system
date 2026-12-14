import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../engine/recovery.dart';
import '../../state/app_state.dart';

/// 부위 회복 시간이 막 지났을 때 '회복됐나요?'를 묻는 카드.
/// 답에 따라 그 부위 회복 시간을 조금씩 늘리거나 줄여, 회복률(%)을 다시 계산한다.
class RecoveryAskCard extends StatelessWidget {
  const RecoveryAskCard({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final c = state.recoveryCheck;
    if (c == null) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final h = DateTime.now().difference(c.lastAt).inHours;
    return Card(
      color: cs.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(Icons.self_improvement, color: cs.onSecondaryContainer),
              const SizedBox(width: 8),
              Expanded(child: Text('${c.group.label} 회복됐나요?', style: text.titleMedium?.copyWith(color: cs.onSecondaryContainer))),
              IconButton(
                tooltip: '안 할래요',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close),
                onPressed: () => state.answerRecovery(c.group, null),
              ),
            ]),
            Text(
              '${c.group.label} 운동 끝난 지 $h시간, 예상 회복 시간(${c.hours.round()}시간)이 지났어요. '
              '느낌을 알려 주면 다음부터 회복 계산에 반영해요.',
              style: text.bodySmall?.copyWith(color: cs.onSecondaryContainer),
            ),
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final f in RecoveryFeel.values)
                OutlinedButton(
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 38), padding: const EdgeInsets.symmetric(horizontal: 12)),
                  onPressed: () async {
                    await state.answerRecovery(c.group, f);
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                      content: Text(f == RecoveryFeel.fresh
                          ? '${c.group.label} 회복 완료로 기록했어요.'
                          : '${c.group.label} 회복 시간을 늘려서 다시 계산했어요 (약 ${recoveryHoursFor(c.group, state.currentUser).round()}시간).'),
                    ));
                  },
                  child: Text(f.label),
                ),
            ]),
          ],
        ),
      ),
    );
  }
}
