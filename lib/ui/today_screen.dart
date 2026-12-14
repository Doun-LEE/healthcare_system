import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../engine/splits.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import 'copy_routine.dart';
import 'day_page.dart';
import 'day_plan_view.dart';
import 'widgets/ai_coach_sheet.dart';
import 'widgets/partner_widgets.dart';
import 'widgets/plan_overview.dart';
import 'friends_screen.dart';
import 'widgets/gym_update_banner.dart';
import 'widgets/week_strip.dart';
import 'widgets/profile_button.dart';

class TodayScreen extends StatelessWidget {
  const TodayScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final plan = state.todayPlan;
    final user = state.currentUser!;
    final now = state.today;
    const wd = ['월', '화', '수', '목', '금', '토', '일'];

    final working = plan != null && plan.isStarted && !plan.isFinished;
    final scrolls = plan != null && !plan.isRest && !state.needsGymPick(plan);
    return Scaffold(
      endDrawer: plan == null || plan.isRest || plan.exercises.isEmpty ? null : PlanOverviewDrawer(plan: plan),
      drawerEdgeDragWidth: 36,
      appBar: AppBar(
        // 아이콘이 많아 좁은 폰에서 날짜가 '11월 1…'로 잘리지 않게, 잘리는 대신 살짝 줄인다.
        title: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text('${now.month}월 ${now.day}일 (${wd[now.weekday - 1]})')),
        actions: [
          if (plan == null || !plan.isFinished)
            IconButton(
              tooltip: 'AI 코치로 루틴 짜기',
              icon: const Icon(Icons.auto_awesome),
              onPressed: () => showAiCoach(context, now),
            ),
          IconButton(
            tooltip: '친구 · 채팅',
            icon: Badge(
              isLabelVisible: state.unreadTotal + state.inbox.length > 0,
              label: Text('${state.unreadTotal + state.inbox.length}'),
              child: const Icon(Icons.people_outline),
            ),
            onPressed: () => FriendsScreen.open(context),
          ),
          PopupMenuButton<String>(
            tooltip: '더 보기',
            onSelected: (v) => _menu(context, state, v, plan),
            itemBuilder: (_) => [
              if (plan == null || !plan.isFinished)
                PopupMenuItem(value: 'partner', child: Text(plan?.partnerName != null ? '파트너와 운동 (${plan!.partnerName})' : '파트너와 운동')),
              if (plan == null || !plan.isFinished) const PopupMenuItem(value: 'copy', child: Text('지난 내 루틴 그대로 가져오기')),
              const PopupMenuItem(value: 'import', child: Text('친구 루틴 불러오기 (공유 코드)')),
              if (plan != null && !plan.isFinished) const PopupMenuItem(value: 'regen', child: Text('오늘 루틴 다시 생성')),
              const PopupMenuItem(value: 'calendar', child: Text('달력 전체 보기')),
            ],
          ),
          const ProfileButton(),
        ],
      ),
      body: Column(
        children: [
          // 루틴이 있으면 이번 주 달력·문구는 목록 맨 위에 붙여 같이 스크롤(내리면 사라져 루틴이 길게 보인다).
          // 운동 중엔 아예 숨긴다(달력은 ⋮ 메뉴·홈에서).
          if (!scrolls) const WeekStrip(),
          const InboxBanner(),
          const GymUpdateBanner(),
          if (!scrolls) ThemedQuoteBanner(date: now, plan: plan),
          Expanded(
            child: plan == null
                ? _Empty(user: user)
                : state.needsGymPick(plan)
                    ? PlanComposition(plan: plan, date: plan.date, pickNow: true)
                    : DayPlanView(plan: plan, top: [
                        if (!working) const WeekStrip(),
                        if (!working) ThemedQuoteBanner(date: now, plan: plan),
                      ]),
          ),
        ],
      ),
    );
  }
}

Future<void> _menu(BuildContext context, AppState state, String v, DayPlan? plan) async {
  final now = state.today;
  switch (v) {
    case 'partner':
      await showPartnerPicker(context, now);
    case 'copy':
      await copyPastRoutineDialog(context, now);
    case 'import':
      await importRoutineDialog(context, now);
    case 'calendar':
      await WeekStrip.openCalendar(context);
    case 'regen':
      if (plan == null) return;
      if (state.isStarted(plan)) {
        if (await confirmRebuildIfStarted(context, plan)) await state.regenerateDay(now);
        return;
      }
      if (!context.mounted) return;
      final partner = plan.partnerName;
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(partner == null ? '오늘 루틴을 다시 만들까요?' : '$partner 님과 함께 할 루틴을 다시 만들까요?'),
          content: Text(partner == null
              ? '현재 보유 기구와 최근 이력을 반영해 새로 뽑습니다. 체크한 세트는 사라집니다.'
              : '같은 장소에서 $partner 님의 기록·컨디션·선호까지 반영해 새로 뽑고, $partner 님 앱에도 보내요. 체크한 세트는 사라집니다.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('취소')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('다시 생성')),
          ],
        ),
      );
      if (ok != true || !context.mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      if (partner != null) messenger.showSnackBar(SnackBar(content: Text('$partner 님과 함께 할 루틴을 다시 만드는 중…')));
      await state.regenerateDay(now);
      if (partner != null) {
        messenger.hideCurrentSnackBar();
        messenger.showSnackBar(SnackBar(content: Text(state.lastRegenMessage ?? '다시 만들었어요.')));
      }
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.user});
  final UserProfile user;

  @override
  Widget build(BuildContext context) {
    final state = context.read<AppState>();
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final hasGym = state.activeGym != null && state.activeGym!.equipment.isNotEmpty;
    // 작은 화면·큰 글자에서도 잘리지 않게 스크롤.
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.event_note, size: 72, color: cs.primary),
            const SizedBox(height: 12),
            Text('${user.name}님, 오늘 계획이 없어요', style: text.titleLarge),
            const SizedBox(height: 8),
            Text(
              hasGym
                  ? '${splitLabelOf(user)} · 하루 ${user.sessionMinutes}분 기준으로 이번 주 루틴을 바로 만들 수 있어요.'
                  : '먼저 헬스장 탭에서 보유 기구를 등록하면 더 정확한 루틴이 나옵니다. (등록 없이 만들면 맨몸 운동만 나와요)',
              textAlign: TextAlign.center,
              style: text.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: () async {
                final today = state.today;
                await state.generatePlans(
                  from: today,
                  to: today.add(const Duration(days: 6)),
                  restDays: state.manualRestDays,
                );
              },
              icon: const Icon(Icons.auto_awesome),
              label: const Text('오늘부터 1주일 루틴 생성'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => copyPastRoutineDialog(context, state.today),
              icon: const Icon(Icons.history),
              label: const Text('지난 내 루틴 그대로 가져오기'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => importRoutineDialog(context, state.today),
              icon: const Icon(Icons.download_outlined),
              label: const Text('친구 루틴 불러오기'),
            ),
            const SizedBox(height: 8),
            Text('휴식일을 먼저 정하고 싶다면 위 ‘달력’에서 날짜를 길게 눌러 휴식으로 표시하세요.',
                textAlign: TextAlign.center, style: text.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}
