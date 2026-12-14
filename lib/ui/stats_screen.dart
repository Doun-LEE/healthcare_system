import 'dart:math';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../engine/muscle_stats.dart';
import '../engine/stats.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import 'day_page.dart';
import 'widgets/deload.dart';
import 'widgets/muscle_heat.dart';
import 'widgets/seg_label.dart';
import 'widgets/profile_button.dart';

/// 기록 탭: 완료한 세션으로 부위별 밸런스, 주간 빈도, 주요 운동 무게 추이.
class StatsScreen extends StatefulWidget {
  const StatsScreen({super.key});

  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  String _period = 'month';

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final (from, to) = Stats.rangeFor(_period, DateTime.now());
    final s = Stats.summarize(state.myPlans, from: from, to: to);
    final ms = MuscleStats.compute(state.myPlans, from: from, to: to);
    final days = s.days;
    final (pf, pt, prevLabel) = _previous(_period, from, to);
    final prev = Stats.summarize(state.myPlans, from: pf, to: pt);
    final daySets = _setsByDay(state.myPlans, from, to);
    final hasAny = state.myPlans.any((p) => p.isFinished && !p.isRest);
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('기록 · 밸런스'),
        actions: const [ProfileButton()],
        // 기간 고르기는 제목 아래 한 줄(앱바 오른쪽에 두면 좁은 폰에서 글자가 깨짐).
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(48),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: SegmentedButton<String>(
              expandedInsets: EdgeInsets.zero,
              segments: const [
                ButtonSegment(value: 'week', label: SegLabel('이번 주')),
                ButtonSegment(value: 'month', label: SegLabel('이번 달')),
                ButtonSegment(value: 'year', label: SegLabel('올해')),
              ],
              selected: {_period},
              showSelectedIcon: false,
              style: const ButtonStyle(visualDensity: VisualDensity.compact),
              onSelectionChanged: (v) => setState(() => _period = v.first),
            ),
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          if (s.sessions == 0)
            Card(
              margin: const EdgeInsets.only(bottom: 12),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Row(children: [
                  Icon(Icons.insights, size: 40, color: cs.primary),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(hasAny ? '이 기간엔 끝낸 운동이 없어요' : '아직 완료한 세션이 없어요', style: text.titleMedium),
                      const SizedBox(height: 2),
                      Text(hasAny ? '기간을 바꿔 보거나, 운동을 끝내고 「운동 완료」를 누르면 쌓여요.' : '운동을 끝내고 「운동 완료」를 누르면 여기에 밸런스와 무게 추이가 쌓입니다.',
                          style: text.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                    ]),
                  ),
                ]),
              ),
            ),
          if (s.sessions > 0) ...[
            // 요약: 숫자 4개 + 지난 같은 기간 대비
            Card(
              margin: const EdgeInsets.only(bottom: 12),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 14, 8, 12),
                child: Column(children: [
                  Row(children: [
                    _Tile(label: '세션', value: '${s.sessions}회', now: s.sessions.toDouble(), before: prev.sessions.toDouble()),
                    _Tile(label: '세트', value: '${s.totalSets}', now: s.totalSets.toDouble(), before: prev.totalSets.toDouble()),
                    _Tile(label: '총 볼륨', value: _vol(s.totalTonnage), now: s.totalTonnage, before: prev.totalTonnage),
                    _Tile(label: '평균 강도', value: s.avgRpe == null ? '-' : s.avgRpe!.toStringAsFixed(1)),
                  ]),
                  const SizedBox(height: 6),
                  Text('▲▼는 $prevLabel 같은 기간과 비교', style: text.labelSmall?.copyWith(color: cs.onSurfaceVariant)),
                ]),
              ),
            ),

            // 운동한 날(진할수록 세트 많음)
            _Card(
              title: '운동한 날',
              subtitle: '${s.sessions}일 운동 · 진할수록 세트가 많은 날이에요. 누르면 그날 기록.',
              child: _ActivityGrid(from: from, to: to, sets: daySets),
            ),

            // 무게 추이: 많이 오른 순
            if (s.trends.isNotEmpty)
              _Card(
                title: '주요 운동 무게 추이',
                subtitle: '${s.trends.where((t) => t.delta > 0).length}개 운동 무게가 올랐어요. 많이 오른 순.',
                child: _Trends(trends: s.trends),
              ),

            // 부위별 밸런스
            _Card(
              title: '부위별 비율 (완료 세트 기준, ${from.month}/${from.day}~${to.month}/${to.day})',
              subtitle: s.sessions < 3
                  ? '세션이 3회 이상 쌓이면 부족한 부위를 알려드려요.'
                  : s.underTrained.isEmpty
                      ? '골고루 하고 있어요.'
                      : '${s.underTrained.map((g) => g.label).join('·')} 이(가) 다른 부위보다 적어요. 다음 루틴에 보강됩니다.',
              subtitleWarn: s.underTrained.isNotEmpty,
              child: _BalanceBars(summary: s),
            ),

            // 주간 세션(주가 여러 개일 때만)
            if (s.weeks.length > 1)
              _Card(
                title: '주간 세션 수',
                subtitle: '막대는 그 주에 끝낸 운동 횟수, 위 숫자는 세트예요. 주가 많으면 옆으로 밀어 보세요.',
                child: _WeekBars(weeks: s.weeks),
              ),
            if (s.cardioMinutes > 0)
              _Card(
                title: '유산소',
                subtitle: '$days일 동안 총 ${s.cardioMinutes}분 · 주 평균 ${(s.cardioMinutes / (days / 7)).round()}분',
                child: const SizedBox.shrink(),
              ),
          ],

          if (hasAny) ...[
            _Card(
              title: '정체기 · 디로드',
              subtitle: '기록이 멈춘 운동과, 쉬어 갈 때인지 알려 줘요.',
              child: const PlateauSection(),
            ),
            // 근육별 회복 상태(지금 기준)
            _Card(
              title: '근육별 회복 상태',
              subtitle: '지금 기준. 피로한 근육부터 보여줘요.',
              child: MuscleRecoveryList(items: MuscleRecovery.compute(state.myPlans, user: state.currentUser)),
            ),
          ],

          if (s.sessions > 0) ...[
            // 근육별 열지도(해부도)
            _Card(
              title: '근육별 자극 · 해부도',
              subtitle: '근육 22개를 따로 세어 진할수록 많이 한 곳이에요.',
              child: MuscleHeatSection(stats: ms),
            ),
            if (!ms.watch.isEmpty)
              _Card(
                title: '워치·러닝 앱 기록',
                subtitle: '기록 사진으로 읽어 들인 ${ms.watch.sessions}개 유산소 기록의 합계예요.',
                child: WatchSummaryCard(watch: ms.watch),
              ),
          ],
        ],
      ),
    );
  }
}

String _vol(double t) => t >= 1000 ? '${(t / 1000).toStringAsFixed(1)}t' : '${t.round()}kg';

/// 같은 길이의 지난 기간(이번 주 → 지난주 같은 요일까지, 이번 달 → 지난달 같은 날까지, 올해 → 작년 같은 날까지).
(DateTime, DateTime, String) _previous(String period, DateTime from, DateTime to) {
  switch (period) {
    case 'week':
      return (from.subtract(const Duration(days: 7)), to.subtract(const Duration(days: 7)), '지난주');
    case 'month':
      final pf = DateTime(from.year, from.month - 1, 1);
      final lastDay = DateTime(from.year, from.month, 0).day;
      return (pf, DateTime(pf.year, pf.month, min(to.day, lastDay)), '지난달');
    default:
      final pf = DateTime(from.year - 1, 1, 1);
      return (pf, DateTime(to.year - 1, to.month, min(to.day, DateTime(to.year - 1, to.month + 1, 0).day)), '작년');
  }
}

/// 날짜별 완료 세트 수(워밍업 빼고).
Map<String, int> _setsByDay(List<DayPlan> plans, DateTime from, DateTime to) {
  final out = <String, int>{};
  for (final p in plans) {
    if (!p.isFinished || p.isRest || p.date.isBefore(from) || p.date.isAfter(to)) continue;
    var n = 0;
    for (final e in p.exercises) {
      if (e.warmup) continue;
      n += e.sets.where((x) => x.completed).length;
    }
    out[dateKey(p.date)] = (out[dateKey(p.date)] ?? 0) + max(1, n);
  }
  return out;
}

/// 운동한 날 격자(주마다 한 줄, 일~토). 세트 많을수록 진하게.
class _ActivityGrid extends StatelessWidget {
  const _ActivityGrid({required this.from, required this.to, required this.sets});
  final DateTime from, to;
  final Map<String, int> sets;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final start = from.subtract(Duration(days: from.weekday % 7)); // 그 주 일요일
    final weeks = (to.difference(start).inDays ~/ 7) + 1;
    final maxSets = sets.values.fold<int>(1, max);
    const wd = ['일', '월', '화', '수', '목', '금', '토'];
    final big = weeks <= 6; // 주·달: 칸을 크게(날짜 숫자 표시)
    return LayoutBuilder(builder: (c, bc) {
      const gap = 3.0;
      final labelW = big ? 0.0 : 14.0;
      final cell = big
          ? min(40.0, (bc.maxWidth - gap * 6) / 7)
          : min(14.0, (bc.maxWidth - labelW - gap * (weeks - 1)) / weeks);
      Widget box(DateTime d) {
        final inRange = !d.isBefore(from) && !d.isAfter(to);
        final n = sets[dateKey(d)] ?? 0;
        final color = !inRange
            ? Colors.transparent
            : n == 0
                ? cs.surfaceContainerHighest.withValues(alpha: 0.6)
                : Color.lerp(cs.primary.withValues(alpha: 0.35), cs.primary, n / maxSets)!;
        final child = Container(
          width: cell,
          height: cell,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(big ? 8 : 3)),
          child: big && inRange
              ? Text('${d.day}', style: text.labelSmall?.copyWith(color: n > 0 ? cs.onPrimary : cs.onSurfaceVariant, fontWeight: FontWeight.w700))
              : null,
        );
        if (!inRange || n == 0) return child;
        return Tooltip(
          message: '${d.month}/${d.day} · $n세트',
          child: InkWell(onTap: () => DayPage.open(context, d), borderRadius: BorderRadius.circular(8), child: child),
        );
      }

      if (big) {
        // 달력처럼: 위에 요일, 주마다 한 줄
        return Column(children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            for (final w in wd) SizedBox(width: cell, child: Text(w, textAlign: TextAlign.center, style: text.labelSmall?.copyWith(color: cs.onSurfaceVariant))),
          ]),
          const SizedBox(height: 4),
          for (var w = 0; w < weeks; w++)
            Padding(
              padding: const EdgeInsets.only(bottom: gap),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                for (var i = 0; i < 7; i++) box(start.add(Duration(days: w * 7 + i))),
              ]),
            ),
        ]);
      }
      // 올해: 가로로 주, 세로로 요일(깃허브 잔디처럼)
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        reverse: true,
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Column(children: [
            for (var i = 0; i < 7; i++)
              SizedBox(
                height: cell + gap,
                width: labelW,
                child: i.isOdd ? Text(wd[i], style: text.labelSmall?.copyWith(fontSize: 9, color: cs.onSurfaceVariant)) : null,
              ),
          ]),
          for (var w = 0; w < weeks; w++)
            Padding(
              padding: EdgeInsets.only(right: w == weeks - 1 ? 0 : gap),
              child: Column(children: [
                for (var i = 0; i < 7; i++)
                  Padding(padding: const EdgeInsets.only(bottom: gap), child: box(start.add(Duration(days: w * 7 + i)))),
              ]),
            ),
        ]),
      );
    });
  }
}

/// 무게 추이 목록: 많이 오른 순 5개, 나머지는 펼쳐서.
class _Trends extends StatefulWidget {
  const _Trends({required this.trends});
  final List<LiftTrend> trends;

  @override
  State<_Trends> createState() => _TrendsState();
}

class _TrendsState extends State<_Trends> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final list = [...widget.trends]..sort((a, b) => (b.delta / max(1, b.first)).compareTo(a.delta / max(1, a.first)));
    final shown = _all ? list : list.take(5).toList();
    return Column(children: [
      for (final t in shown) _TrendRow(trend: t),
      if (list.length > 5)
        TextButton(
          onPressed: () => setState(() => _all = !_all),
          child: Text(_all ? '접기' : '${list.length - 5}개 더 보기'),
        ),
    ]);
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.label, required this.value, this.now, this.before});
  final String label, value;
  final double? now, before;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    String diff = ' ';
    Color dc = cs.onSurfaceVariant;
    if (now != null && before != null) {
      if (before! > 0) {
        final pct = ((now! - before!) / before! * 100).round();
        diff = pct == 0 ? '−' : '${pct > 0 ? '▲' : '▼'}${pct.abs()}%';
        dc = pct > 0 ? cs.primary : pct < 0 ? cs.error : cs.onSurfaceVariant;
      } else if (now! > 0) {
        diff = '새로';
        dc = cs.primary;
      }
    }
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: Column(children: [
          Text(value, style: text.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
          Text(label, style: text.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
          Text(diff, style: text.labelSmall?.copyWith(color: dc, fontWeight: FontWeight.w700)),
        ]),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.title, required this.subtitle, required this.child, this.subtitleWarn = false});
  final String title, subtitle;
  final Widget child;
  final bool subtitleWarn;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: text.titleMedium),
            const SizedBox(height: 2),
            Row(children: [
              if (subtitleWarn) ...[
                Icon(Icons.warning_amber_rounded, size: 16, color: cs.tertiary),
                const SizedBox(width: 4),
              ],
              Expanded(
                child: Text(subtitle,
                    style: text.bodySmall?.copyWith(color: subtitleWarn ? cs.tertiary : cs.onSurfaceVariant)),
              ),
            ]),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

/// 부위별 가로 막대 (단일 색, 부족한 부위는 보조색 + 아이콘으로 구분).
class _BalanceBars extends StatelessWidget {
  const _BalanceBars({required this.summary});
  final StatsSummary summary;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final groups = summary.groups.where((g) => g.group != MuscleGroup.cardio).toList();
    final maxSets = groups.fold<int>(0, (a, g) => max(a, g.sets));
    final under = summary.underTrained;
    final pct = summary.sharePct;
    return Column(
      children: [
        for (final g in groups)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                SizedBox(
                  width: 44,
                  child: Text(g.group.label, style: text.bodyMedium),
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (c, bc) {
                      final w = maxSets == 0 ? 0.0 : bc.maxWidth * g.sets / maxSets;
                      return Stack(
                        children: [
                          Container(height: 18, decoration: BoxDecoration(color: cs.surfaceContainerHighest, borderRadius: BorderRadius.circular(4))),
                          Container(
                            height: 18,
                            width: max(w, g.sets > 0 ? 6 : 0),
                            decoration: BoxDecoration(
                              color: under.contains(g.group) ? cs.tertiary : cs.primary,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 100,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (under.contains(g.group)) Icon(Icons.arrow_downward, size: 14, color: cs.tertiary),
                      Text('${pct[g.group]!.round()}%', style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                      const SizedBox(width: 4),
                      Text('${g.sets}세트', style: text.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                    ],
                  ),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: Text(
                '총 ${summary.totalSets}세트 · 가장 많이: ${summary.mostTrained?.label ?? '-'} · 6부위 균등이면 각 17%',
                style: text.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// 주간 세션 수 세로 막대 (단일 색).
class _WeekBars extends StatelessWidget {
  const _WeekBars({required this.weeks});
  final List<WeekCount> weeks;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    // 기록이 시작되기 전의 빈 주는 뺀다(올해로 보면 1월부터 빈 막대만 수십 개 나오던 것) — 첫 운동 한 주 앞부터.
    final first = weeks.indexWhere((w) => w.sessions > 0);
    final shown = first <= 0 ? weeks : weeks.sublist(first - 1);
    final maxS = shown.fold<int>(0, (a, w) => max(a, w.sessions));
    const minCol = 40.0; // 한 주 칸의 최소 너비 — 이보다 좁아지면 글자가 세로로 꺾인다
    final faint = text.labelSmall?.copyWith(color: cs.onSurfaceVariant);

    Widget one(String s, TextStyle? st) => Text(s, style: st, maxLines: 1, softWrap: false, overflow: TextOverflow.visible);

    Widget col(WeekCount w, {required bool monthMark}) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (w.sessions > 0) one('${w.sets}', faint),
              const SizedBox(height: 2),
              Container(
                height: w.sessions == 0 || maxS == 0 ? 3 : max(8, 72.0 * w.sessions / maxS),
                decoration: BoxDecoration(
                  color: w.sessions == 0 ? cs.surfaceContainerHighest : cs.primary,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(5), bottom: Radius.circular(1)),
                ),
              ),
              const SizedBox(height: 5),
              one(w.sessions > 0 ? '${w.sessions}회' : '·',
                  text.labelMedium?.copyWith(fontWeight: FontWeight.w700, color: w.sessions > 0 ? cs.onSurface : cs.outlineVariant)),
              // 날짜는 그 달의 첫 주만 '12/1'처럼 달까지, 나머지는 날만 — 좁은 칸에서도 한 줄.
              one(monthMark ? '${w.weekStart.month}/${w.weekStart.day}' : '${w.weekStart.day}',
                  faint?.copyWith(fontWeight: monthMark ? FontWeight.w700 : null)),
            ],
          ),
        );

    bool mark(int i) => i == 0 || shown[i].weekStart.month != shown[i - 1].weekStart.month;

    return SizedBox(
      height: 150,
      child: LayoutBuilder(builder: (context, box) {
        if (shown.length * minCol <= box.maxWidth) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [for (var i = 0; i < shown.length; i++) Expanded(child: col(shown[i], monthMark: mark(i)))],
          );
        }
        // 주가 많으면 칸 너비를 지키고 옆으로 민다 — 처음엔 가장 최근 주가 보인다.
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          reverse: true,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [for (var i = 0; i < shown.length; i++) SizedBox(width: minCol, child: col(shown[i], monthMark: mark(i)))],
          ),
        );
      }),
    );
  }
}

/// 운동 하나의 무게 추이: 이름 · 시작→현재 · 스파크라인.
class _TrendRow extends StatelessWidget {
  const _TrendRow({required this.trend});
  final LiftTrend trend;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final d = trend.delta;
    final up = d > 0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            flex: 5,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(trend.exercise.name, style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis),
                Text(
                  '${_fmt(trend.first)} → ${_fmt(trend.last)}kg  (${up ? '+' : ''}${_fmt(d)})',
                  style: text.bodySmall?.copyWith(color: up ? cs.primary : (d < 0 ? cs.error : cs.onSurfaceVariant)),
                ),
              ],
            ),
          ),
          Expanded(
            flex: 4,
            child: SizedBox(
              height: 36,
              child: CustomPaint(painter: _Spark(trend.points.map((p) => p.weight).toList(), cs.primary, cs.surfaceContainerHighest)),
            ),
          ),
        ],
      ),
    );
  }

  String _fmt(double w) => w == w.roundToDouble() ? w.toInt().toString() : w.toStringAsFixed(1);
}

class _Spark extends CustomPainter {
  _Spark(this.values, this.color, this.grid);
  final List<double> values;
  final Color color, grid;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    final lo = values.reduce(min), hi = values.reduce(max);
    final span = (hi - lo) == 0 ? 1.0 : (hi - lo);
    final pts = <Offset>[];
    for (var i = 0; i < values.length; i++) {
      final x = 4 + (size.width - 8) * i / (values.length - 1);
      final y = size.height - 4 - (size.height - 8) * (values[i] - lo) / span;
      pts.add(Offset(x, y));
    }
    canvas.drawLine(Offset(0, size.height - 1), Offset(size.width, size.height - 1), Paint()..color = grid..strokeWidth = 1);
    final p = Paint()
      ..color = color
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round;
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (final o in pts.skip(1)) {
      path.lineTo(o.dx, o.dy);
    }
    canvas.drawPath(path, p);
    canvas.drawCircle(pts.last, 4, Paint()..color = color);
    canvas.drawCircle(pts.last, 4, Paint()..color = Colors.white..style = PaintingStyle.stroke..strokeWidth = 1.5);
  }

  @override
  bool shouldRepaint(covariant _Spark old) => old.values != values || old.color != color;
}
