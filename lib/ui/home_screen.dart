import 'dart:math';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/catalog.dart';
import '../engine/muscle_stats.dart';
import '../engine/stats.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import 'app_theme.dart';
import 'copy_routine.dart';
import 'day_page.dart';
import 'day_plan_view.dart';
import 'widgets/drink_sheet.dart';
import 'widgets/ai_coach_sheet.dart';
import 'partner_profile_screen.dart';
import 'widgets/level_card.dart';
import 'widgets/place.dart';
import 'widgets/partner_widgets.dart';
import 'friends_screen.dart';
import 'widgets/gym_update_banner.dart';
import 'widgets/profile_button.dart';
import 'widgets/recovery_ask.dart';

// 하단 탭 순서: 오늘 · 달력 · 홈 · 기록 · 헬스장 (내 정보는 오른쪽 위 버튼).
const _tabToday = 0, _tabStats = 3;

/// 홈: 오늘 운동 요약, 이번 주 현황, 파트너, 바로가기.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.onGoToTab});

  /// 탭 인덱스로 이동 (0 오늘, 1 달력, 2 홈, 3 기록, 4 헬스장).
  final void Function(int) onGoToTab;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final user = state.currentUser!;
    final now = DateTime.now();
    final today = state.today;
    final plan = state.todayPlan;
    final text = Theme.of(context).textTheme;
    final (wFrom, wTo) = Stats.rangeFor('week', now);
    final week = Stats.summarize(state.myPlans, from: wFrom, to: wTo);
    final plannedThisWeek = state.myPlans.where((p) => !p.isOff && !p.date.isBefore(wFrom) && p.date.isBefore(wFrom.add(const Duration(days: 7)))).length;
    final upcoming = state.myPlans.where((p) => p.date.isAfter(today) && !p.isOff).take(3).toList();
    final style = themeStyleOf(context);

    return Scaffold(
      appBar: AppBar(
        // 해병대 인사는 길어서 두 줄까지 작게 보여 준다.
        title: Text(
          style.greeting(now.hour, user.name),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: style == AppThemeStyle.marine ? Theme.of(context).appBarTheme.titleTextStyle?.copyWith(fontSize: 16, height: 1.25) : null,
        ),
        actions: [
          IconButton(
            tooltip: '친구 · 채팅',
            icon: Badge(
              isLabelVisible: state.unreadTotal > 0,
              label: Text('${state.unreadTotal}'),
              child: const Icon(Icons.people_outline),
            ),
            onPressed: () => FriendsScreen.open(context),
          ),
          IconButton(tooltip: '동기화', icon: Icon(state.cloudSignedIn ? Icons.cloud_done_outlined : Icons.cloud_off_outlined), onPressed: state.cloudSignedIn ? () => state.syncNow() : () => ProfileButton.open(context)),
          const ProfileButton(),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: [
          // 친구 목록(상단): 누르면 채팅, 안 읽은 메시지는 배지
          const FriendsStrip(),
          ThemedQuoteBanner(date: now, plan: plan),
          const SizedBox(height: 4),
          const InboxBanner(),
          const GymUpdateBanner(),
          const SizedBox(height: 6),

          // 회복 시간이 막 지난 부위: '회복됐나요?'
          const RecoveryAskCard(),

          // 오늘 운동(가장 크게): 상태에 따라 시작·이어서·기록 보기
          _TodayHero(plan: plan, onGo: () => onGoToTab(_tabToday), onStats: () => onGoToTab(_tabStats)),

          // 바로가기(하단 탭에 없는 것만)
          const SizedBox(height: 8),
          Row(children: [
            _Quick(icon: Icons.auto_awesome, label: 'AI 코치', onTap: () => showAiCoach(context, today)),
            _Quick(icon: Icons.group_outlined, label: '파트너 운동', onTap: () => showPartnerPicker(context, today)),
            _Quick(icon: Icons.history, label: '지난 루틴', onTap: () => copyPastRoutineDialog(context, today)),
            _Quick(icon: Icons.local_bar_outlined, label: '술 약속', onTap: () => showDrinkSheet(context, today)),
          ]),

          // 이번 주: 요일 점 + 지난주 같은 기간과 비교
          const SizedBox(height: 8),
          _WeekCard(state: state, wFrom: wFrom, week: week, planned: plannedThisWeek),

          // 부위별 회복 상태(지금 기준)
          _RecoveryCard(items: MuscleRecovery.compute(state.myPlans, user: user)),

          // 최근 운동 한 번
          if (state.myPlans.where((p) => p.isFinished && !p.isRest && p.date.isBefore(today)).isNotEmpty)
            _LastSession(plan: (state.myPlans.where((p) => p.isFinished && !p.isRest && p.date.isBefore(today)).toList()
                  ..sort((a, b) => b.date.compareTo(a.date)))
                .first),

          // 다음 일정
          if (upcoming.isNotEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('다음 운동', style: text.titleMedium),
                    const SizedBox(height: 4),
                    for (final p in upcoming)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: _DateBadge(date: p.date),
                        title: Text(p.displayTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text('${p.exercises.length}개 · ${p.estimatedMinutes}분${p.partnerName != null ? ' · 👥 ${p.partnerName}' : ''}'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => DayPage.open(context, p.date),
                      ),
                  ],
                ),
              ),
            ),

          // 레벨(아래쪽에 작게)
          const SizedBox(height: 4),
          LevelCard(profile: user, compact: true, onTap: () => PartnerProfileScreen.openMine(context, onEdit: () => ProfileButton.open(context))),
        ],
      ),
    );
  }
}

String _vol(double t) => t >= 1000 ? '${(t / 1000).toStringAsFixed(1)}t' : '${t.round()}kg';

/// 오늘 운동 카드. 계획 없음 → 생성, 시작 전 → 운동 시작, 하는 중 → 진행률 + 이어서, 끝 → 요약.
class _TodayHero extends StatelessWidget {
  const _TodayHero({required this.plan, required this.onGo, required this.onStats});
  final DayPlan? plan;
  final VoidCallback onGo, onStats;

  @override
  Widget build(BuildContext context) {
    final state = context.read<AppState>();
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final p = plan;
    final today = state.today;
    final off = p == null || p.isOff;
    final fg = off ? cs.onSurface : cs.onPrimaryContainer;
    final main = p == null ? const <PlannedExercise>[] : p.exercises.where((e) => !e.warmup && !e.skipMine).toList();
    final total = main.fold<int>(0, (a, e) => a + e.sets.length);
    final done = main.fold<int>(0, (a, e) => a + e.sets.where((s) => s.completed).length);
    final started = p != null && !p.isFinished && (p.isStarted || done > 0);
    var vol = 0.0;
    for (final e in main) {
      final ex = exerciseById(e.exerciseId);
      if (ex == null || ex.loadType == LoadType.cardio) continue;
      for (final s in e.sets) {
        if (s.completed) vol += s.effectiveWeight * s.effectiveReps;
      }
    }

    Widget pill(IconData icon, String label) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(color: fg.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(20)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 14, color: fg),
            const SizedBox(width: 4),
            Text(label, style: text.labelMedium?.copyWith(color: fg)),
          ]),
        );

    return Card(
      color: off ? cs.surfaceContainerHigh : cs.primaryContainer,
      child: InkWell(
        onTap: onGo,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Text(
                  p == null ? '오늘 운동' : p.isOff ? '오늘은 쉬는 날' : p.isFinished ? '오늘 운동 완료' : started ? '운동 중' : '오늘 운동',
                  style: text.labelLarge?.copyWith(color: fg.withValues(alpha: 0.75)),
                ),
                const Spacer(),
                if (p != null && p.isFinished) Icon(Icons.check_circle, color: cs.primary),
              ]),
              const SizedBox(height: 4),
              Text(
                p == null ? '계획 없음' : p.isOff ? '휴식일' : p.displayTitle,
                style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w800, color: fg),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              if (p != null && !p.isOff) ...[
                const SizedBox(height: 10),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  pill(Icons.fitness_center, '${main.length}개 운동'),
                  pill(Icons.schedule, '약 ${p.estimatedMinutes}분'),
                  if (placeLabel(context, p).isNotEmpty) pill(Icons.place_outlined, placeLabel(context, p).replaceFirst(' · 📍 ', '')),
                  if (p.partnerName != null) pill(Icons.group, '${p.partnerName}와 함께'),
                ]),
                if (!p.isFinished && !started) ...[
                  const SizedBox(height: 10),
                  Text(
                    main.take(4).map((e) => exerciseById(e.exerciseId)?.name ?? '').join(' · ') + (main.length > 4 ? ' 외 ${main.length - 4}개' : ''),
                    style: text.bodySmall?.copyWith(color: fg.withValues(alpha: 0.8)),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
                if (started || p.isFinished) ...[
                  const SizedBox(height: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: total == 0 ? 0 : done / total,
                      minHeight: 8,
                      backgroundColor: fg.withValues(alpha: 0.1),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '$done/$total세트 · 볼륨 ${_vol(vol)}${p.isFinished && p.rpe != null ? ' · 강도 ${p.rpe}/10' : ''}',
                    style: text.bodySmall?.copyWith(color: fg.withValues(alpha: 0.85), fontWeight: FontWeight.w600),
                  ),
                ],
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: p.isFinished
                      ? OutlinedButton.icon(onPressed: onStats, icon: const Icon(Icons.insights), label: const Text('기록 보기'))
                      : FilledButton.icon(
                          onPressed: onGo,
                          icon: Icon(started ? Icons.play_circle_outline : Icons.play_arrow),
                          label: Text(started ? '이어서 하기' : '운동 시작'),
                        ),
                ),
              ],
              if (p == null) ...[
                const SizedBox(height: 4),
                Text('버튼 하나로 이번 주 루틴을 만들어요.', style: text.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () => state.generatePlans(from: today, to: today.add(const Duration(days: 6)), restDays: state.manualRestDays),
                    icon: const Icon(Icons.auto_awesome),
                    label: const Text('이번 주 루틴 생성'),
                  ),
                ),
              ],
              if (p != null && p.isOff) ...[
                const SizedBox(height: 4),
                Text('푹 쉬는 것도 훈련이에요. 아래에서 근육 회복 상태를 확인하세요.', style: text.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 이번 주: 요일 점 + 숫자 3개(지난주 같은 요일까지와 비교).
class _WeekCard extends StatelessWidget {
  const _WeekCard({required this.state, required this.wFrom, required this.week, required this.planned});
  final AppState state;
  final DateTime wFrom;
  final StatsSummary week;
  final int planned;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final today = state.today;
    final last = Stats.summarize(state.myPlans,
        from: wFrom.subtract(const Duration(days: 7)), to: today.subtract(const Duration(days: 7)));
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Text('이번 주', style: text.titleMedium),
              const Spacer(),
              Text('${week.sessions}/$planned회 완료', style: text.bodyMedium?.copyWith(color: cs.primary, fontWeight: FontWeight.w700)),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              for (var i = 0; i < 7; i++)
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => DayPage.open(context, wFrom.add(Duration(days: i))),
                    child: _DayDot(
                      date: wFrom.add(Duration(days: i)),
                      plan: state.planOn(wFrom.add(Duration(days: i))),
                      isToday: i == today.weekday % 7,
                    ),
                  ),
                ),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              _MiniStat(label: '세트', value: '${week.totalSets}', now: week.totalSets.toDouble(), before: last.totalSets.toDouble()),
              _MiniStat(label: '볼륨', value: _vol(week.totalTonnage), now: week.totalTonnage, before: last.totalTonnage),
              _MiniStat(label: '연속', value: '${state.currentStreakWeeks}주'),
            ]),
          ],
        ),
      ),
    );
  }
}

/// 숫자 하나 + 지난주 대비(있을 때만).
class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.label, required this.value, this.now, this.before});
  final String label, value;
  final double? now, before;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    String? diff;
    Color? dc;
    if (now != null && before != null && before! > 0) {
      final pct = ((now! - before!) / before! * 100).round();
      diff = pct == 0 ? '지난주와 같음' : '지난주 ${pct > 0 ? '▲' : '▼'}${pct.abs()}%';
      dc = pct > 0 ? cs.primary : pct < 0 ? cs.error : cs.onSurfaceVariant;
    }
    return Expanded(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 3),
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: BoxDecoration(color: cs.surfaceContainerHighest.withValues(alpha: 0.5), borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: text.labelSmall?.copyWith(color: cs.onSurfaceVariant)),
          Text(value, style: text.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
          Text(diff ?? ' ', style: text.labelSmall?.copyWith(color: dc ?? cs.onSurfaceVariant), maxLines: 1, overflow: TextOverflow.ellipsis),
        ]),
      ),
    );
  }
}

/// 부위별 회복: 부위마다 가장 덜 회복된 근육 기준 %. 운동한 적 없는 부위는 빼고.
class _RecoveryCard extends StatelessWidget {
  const _RecoveryCard({required this.items});
  final List<MuscleRecovery> items;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final byGroup = <MuscleGroup, int>{};
    for (final r in items) {
      if (r.lastAt == null || r.muscle.group == MuscleGroup.cardio) continue;
      byGroup[r.muscle.group] = min(byGroup[r.muscle.group] ?? 100, r.percent);
    }
    if (byGroup.isEmpty) return const SizedBox.shrink();
    final groups = [for (final g in MuscleGroup.values) if (byGroup.containsKey(g)) g];
    final ready = [for (final g in groups) if (byGroup[g]! >= 90) g.label];
    final tired = [for (final g in groups) if (byGroup[g]! < 60) g.label];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('근육 회복', style: text.titleMedium),
            const SizedBox(height: 2),
            Text(
              [
                if (ready.isNotEmpty) '${ready.join('·')} 준비 완료',
                if (tired.isNotEmpty) '${tired.join('·')} 아직 피로',
              ].join(' · ').ifEmpty('대부분 회복 중이에요'),
              style: text.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            Row(children: [
              for (final g in groups)
                Expanded(
                  child: Column(children: [
                    SizedBox(
                      width: 42,
                      height: 42,
                      child: Stack(alignment: Alignment.center, children: [
                        CircularProgressIndicator(
                          value: byGroup[g]! / 100,
                          strokeWidth: 4,
                          backgroundColor: cs.surfaceContainerHighest,
                          color: byGroup[g]! >= 90 ? cs.primary : byGroup[g]! >= 60 ? cs.tertiary : cs.error,
                        ),
                        Text('${byGroup[g]}', style: text.labelSmall?.copyWith(fontWeight: FontWeight.w800)),
                      ]),
                    ),
                    const SizedBox(height: 4),
                    Text(g.label, style: text.labelSmall),
                  ]),
                ),
            ]),
          ],
        ),
      ),
    );
  }
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

/// 마지막으로 끝낸 운동 한 번.
class _LastSession extends StatelessWidget {
  const _LastSession({required this.plan});
  final DayPlan plan;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final s = Stats.summarize([plan], from: plan.date, to: plan.date);
    final days = DateTime.now().difference(plan.date).inDays;
    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
        leading: _DateBadge(date: plan.date),
        title: Text('최근 운동 · ${days <= 1 ? '어제' : '$days일 전'}', style: text.labelMedium?.copyWith(color: cs.onSurfaceVariant)),
        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(plan.displayTitle, style: text.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
          Text('${s.totalSets}세트 · 볼륨 ${_vol(s.totalTonnage)}${plan.rpe != null ? ' · 강도 ${plan.rpe}/10' : ''}', style: text.bodySmall),
        ]),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => DayPage.open(context, plan.date),
      ),
    );
  }
}

/// 날짜 동그라미(월/일 + 요일).
class _DateBadge extends StatelessWidget {
  const _DateBadge({required this.date});
  final DateTime date;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    const wd = ['일', '월', '화', '수', '목', '금', '토'];
    return Container(
      width: 44,
      padding: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(color: cs.secondaryContainer, borderRadius: BorderRadius.circular(10)),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(wd[date.weekday % 7], style: text.labelSmall?.copyWith(color: cs.onSecondaryContainer)),
        Text('${date.month}/${date.day}', style: text.labelMedium?.copyWith(fontWeight: FontWeight.w800, color: cs.onSecondaryContainer)),
      ]),
    );
  }
}

class _Quick extends StatelessWidget {
  const _Quick({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(children: [
            CircleAvatar(backgroundColor: cs.secondaryContainer, child: Icon(icon, color: cs.onSecondaryContainer)),
            const SizedBox(height: 4),
            Text(label, style: Theme.of(context).textTheme.labelSmall),
          ]),
        ),
      ),
    );
  }
}

class _DayDot extends StatelessWidget {
  const _DayDot({required this.date, required this.plan, required this.isToday});
  final DateTime date;
  final DayPlan? plan;
  final bool isToday;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    const wd = ['일', '월', '화', '수', '목', '금', '토'];
    Color c;
    IconData? icon;
    if (plan == null) {
      c = cs.surfaceContainerHighest;
    } else if (plan!.isOff) {
      c = cs.tertiaryContainer;
      icon = Icons.self_improvement;
    } else if (plan!.isFinished) {
      c = cs.primary;
      icon = Icons.check;
    } else {
      c = cs.primaryContainer;
      icon = Icons.fitness_center;
    }
    return Column(children: [
      Text(wd[date.weekday % 7], style: Theme.of(context).textTheme.labelSmall?.copyWith(fontWeight: isToday ? FontWeight.bold : null)),
      const SizedBox(height: 4),
      Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: isToday ? Border.all(color: cs.primary, width: 2) : null),
        child: icon == null ? null : Icon(icon, size: 16, color: plan!.isFinished ? cs.onPrimary : cs.onSurface),
      ),
    ]);
  }
}
