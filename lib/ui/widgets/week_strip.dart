import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../engine/stats.dart';
import '../../models/models.dart';
import '../../state/app_state.dart';
import '../calendar_screen.dart';
import '../day_page.dart';

/// 오늘 화면 맨 위 이번 주 달력. 날짜를 누르면 그 날, '달력'은 한 달 전체.
class WeekStrip extends StatelessWidget {
  const WeekStrip({super.key});

  static Future<void> openCalendar(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CalendarScreen()));

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final today = state.today;
    final (wFrom, wTo) = Stats.rangeFor('week', today);
    final week = Stats.summarize(state.myPlans, from: wFrom, to: wTo);
    final planned = [for (var i = 0; i < 7; i++) state.planOn(wFrom.add(Duration(days: i)))].where((p) => p != null && !p.isOff).length;
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          const SizedBox(width: 4),
          // 좁은 폰·큰 글자에선 줄여서 한 줄에(달력 버튼을 밀어내지 않게).
          Expanded(
            child: Text.rich(
              TextSpan(children: [
                TextSpan(text: '이번 주 ${week.sessions}/$planned회', style: TextStyle(color: cs.onSurfaceVariant)),
                if (state.currentStreakWeeks > 1) TextSpan(text: ' · 연속 ${state.currentStreakWeeks}주', style: TextStyle(color: cs.primary)),
              ]),
              style: text.labelLarge,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          TextButton.icon(
            style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
            onPressed: () => openCalendar(context),
            icon: const Icon(Icons.calendar_month_outlined, size: 18),
            label: const Text('달력'),
          ),
        ]),
        Row(children: [
          for (var i = 0; i < 7; i++)
            Expanded(
              child: _Day(
                date: wFrom.add(Duration(days: i)),
                plan: state.planOn(wFrom.add(Duration(days: i))),
                isToday: dateOnly(wFrom.add(Duration(days: i))) == today,
              ),
            ),
        ]),
      ]),
    );
  }
}

class _Day extends StatelessWidget {
  const _Day({required this.date, required this.plan, required this.isToday});
  final DateTime date;
  final DayPlan? plan;
  final bool isToday;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    const wd = ['일', '월', '화', '수', '목', '금', '토'];
    final p = plan;
    final done = p != null && p.isFinished;
    final rest = p != null && p.isOff;
    final work = p != null && !p.isOff;
    final bg = isToday ? cs.primary : done ? cs.primaryContainer : Colors.transparent;
    final fg = isToday ? cs.onPrimary : done ? cs.onPrimaryContainer : cs.onSurface;
    return Semantics(
      button: true,
      label: '${date.month}월 ${date.day}일${done ? ' 완료' : rest ? ' 휴식' : work ? ' 운동' : ''}',
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: isToday ? null : () => DayPage.open(context, date),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Column(children: [
            Text(wd[date.weekday % 7], style: text.labelSmall?.copyWith(color: cs.onSurfaceVariant)),
            const SizedBox(height: 3),
            Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
              child: done && !isToday
                  ? Icon(Icons.check, size: 18, color: fg)
                  : Text('${date.day}', style: text.titleSmall?.copyWith(color: fg, fontWeight: isToday ? FontWeight.w800 : FontWeight.w500)),
            ),
            const SizedBox(height: 3),
            // 운동 있는 날 점, 휴식은 빈 점
            Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: work && !done ? cs.primary : Colors.transparent,
                border: rest ? Border.all(color: cs.outline) : null,
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
