/// 주/월 단위 플래너 (요구사항 6, 10).
///
/// 입력: 기간, 사용자가 달력에서 찍은 휴식일, 분할 수, 과거 계획(부위별 마지막 훈련일).
/// 출력: 날짜별 [DayPlan] (운동일/휴식일).
///
/// 규칙:
/// - 휴식일로 체크된 날은 반드시 휴식.
/// - 운동일은 분할 사이클을 순서대로 배정하되, 그날의 주요 부위가 아직 회복
///   시간([RestRule.recoveryHours]) 안이면 사이클에서 회복된 다음 날을 앞당긴다.
/// - 연속 운동일이 분할 수에 비례한 한도를 넘으면 강도 계수를 낮추고(0.85),
///   그보다 더 길어지면 자동 휴식을 넣는다 (3분할: 3일 뒤 볼륨↓, 4일 뒤 휴식).
/// - 휴식일이 너무 많아 어떤 부위가 8일 이상 자극되지 않으면 그 부위를 다음 운동일에 끼워넣는다.
///   (너무 쉬지도 않게)
library;

import 'dart:math';

import '../data/catalog.dart';
import '../models/models.dart';
import '../data/body_model.dart';
import 'muscle_stats.dart';
import 'recovery.dart';
import 'session_generator.dart';
import 'splits.dart';

class PlannerInput {
  PlannerInput({
    required this.profile,
    required this.from,
    required this.to,
    required this.restDays,
    required this.available,
    required this.progress,
    required this.history,
    required this.newId,
    this.equipmentMax = const {},
    this.equipmentStep = const {},
    this.now,
    this.fixed = const {},
    this.dayAvailable = const {},
    this.dayGym = const {},
    this.dayPinned = const {},
    this.machines = const {},
    this.machineLastUsed = const {},
  });

  /// 기구 종류 → 실제 기구 이름들(같은 종류가 여러 대일 때 기구별 무게용).
  final Map<EquipmentType, List<String>> machines;

  /// 기구 이름 → 마지막으로 쓴 날. 같은 종류가 여러 대면 오래 안 쓴 기구로 돌아가며.
  final Map<String, DateTime> machineLastUsed;

  final UserProfile profile;
  final DateTime from;
  final DateTime to;

  /// 사용자가 달력에서 휴식으로 체크한 날짜 키('yyyy-MM-dd').
  final Set<String> restDays;
  final Set<EquipmentType> available;
  final Map<String, ExerciseProgress> progress;

  /// 기간 이전의 기존 계획(부위별 마지막 훈련일 계산용).
  final List<DayPlan> history;
  final String Function() newId;
  final Map<EquipmentType, double> equipmentMax;
  final Map<EquipmentType, double> equipmentStep;
  final DateTime? now;

  /// 기간 안에서 그대로 두어야 하는 날(dateKey → 계획). 파트너 운동일 등.
  /// 플래너는 이 날을 건드리지 않고, 그 부위를 훈련한 것으로 보고 다음 날을 고른다.
  final Map<String, DayPlan> fixed;

  /// 날짜별로 다른 헬스장에 가는 날: 그 날 쓸 기구(dateKey → 기구)와 헬스장 id.
  final Map<String, Set<EquipmentType>> dayAvailable;
  final Map<String, String> dayGym;

  /// 날짜별로 고정(📌)한 운동 — 다시 짜도 남긴다.
  final Map<String, List<PlannedExercise>> dayPinned;
}

class Planner {
  Planner(this.input);
  final PlannerInput input;

  static const int _maxIdleDaysPerGroup = 8;

  /// 그 날이 분할의 몇 번째 날인지. 유산소만 한 날·전신(파트너 등)처럼 알 수 없으면 null.
  static int? cycleIndexOf(DayPlan p, List<SplitDay> cycle) {
    final t = (p.title ?? '').split(' + ').first.split(' · ').first.trim();
    // 예전 '전신 A'·'전신 B' 제목도 '전신' 날로 본다.
    final byTitle = cycle.indexWhere((d) => d.title == t || (d.title == '전신' && t.startsWith('전신')));
    if (byTitle >= 0) return byTitle;
    bool major(MuscleGroup g) => g != MuscleGroup.abs && g != MuscleGroup.cardio;
    final focus = p.focus.where(major).toSet();
    if (focus.isEmpty || focus.length >= 4) return null;
    int? best;
    var bestScore = 0;
    for (var i = 0; i < cycle.length; i++) {
      final day = cycle[i].groups.where(major).toSet();
      if (day.isEmpty || !focus.contains(cycle[i].groups.first)) continue;
      final score = day.intersection(focus).length * 2 - focus.difference(day).length - day.difference(focus).length;
      if (score > bestScore) {
        bestScore = score;
        best = i;
      }
    }
    return best;
  }

  /// 분할 수에 비례한 연속 운동일 한도. 3분할이면 3일 뒤 볼륨↓, 4일 뒤 자동 휴식.
  /// 6분할은 6일 연속(6 on / 1 off)까지 허용.
  static int deloadAfter(int splitDays) => splitDays.clamp(2, 4);
  static int forcedRestAfter(int splitDays) => (splitDays + 1).clamp(3, 6);

  List<DayPlan> build() {
    final cycle = splitCycleOf(input.profile);
    final split = cycle.length.clamp(1, 6);
    final deloadStreak = deloadAfter(split);
    final restStreak = forcedRestAfter(split);
    final plans = <DayPlan>[];

    // 부위별 마지막 훈련일(기록 기준).
    final lastTrained = <MuscleGroup, DateTime>{};
    for (final h in input.history) {
      if (h.isRest || h.skipped || h.date.isAfter(input.to)) continue;
      for (final g in h.focus) {
        final prev = lastTrained[g];
        if (prev == null || h.date.isAfter(prev)) lastTrained[g] = h.date;
      }
    }

    // 데이터 기반 첨삭: 근육(22개)별 마지막 자극 시각과 최근 4주 부족 근육.
    final auto = input.profile.autoAdjust;
    final lastMuscle = <Muscle, DateTime>{};
    void noteMuscles(DayPlan p) {
      final at = p.endedAt ?? p.finishedAt ?? p.date.add(const Duration(hours: 20));
      for (final pe in p.exercises) {
        if (pe.warmup) continue;
        if (p.isFinished && !pe.sets.any((s) => s.completed)) continue;
        final ex = exerciseById(pe.exerciseId);
        if (ex == null) continue;
        for (final m in musclesFor(ex).primary) {
          if (lastMuscle[m] == null || at.isAfter(lastMuscle[m]!)) lastMuscle[m] = at;
        }
      }
    }
    final boost = <Muscle>{};
    if (auto) {
      for (final h in input.history) {
        if (h.isRest || h.skipped || h.date.isAfter(input.to)) continue;
        noteMuscles(h);
      }
      final recent = MuscleStats.compute(input.history, from: input.from.subtract(const Duration(days: 28)), to: input.from.subtract(const Duration(days: 1)));
      if (recent.sessions >= 3) {
        final byGroup = recent.byGroup;
        for (final m in Muscle.values) {
          // 그 부위는 하는데 이 근육만 빠지는 경우(주당 유효 2세트 미만)
          if ((byGroup[m.group] ?? 0) > 0 && recent.weekly(m) < 2) boost.add(m);
        }
      }
    }
    Map<Muscle, double> recoveryAt(DateTime date) {
      if (!auto) return const {};
      final at = date.add(const Duration(hours: 18));
      return {
        for (final e in lastMuscle.entries)
          e.key: (at.difference(e.value).inMinutes / 60 / recoveryHoursFor(e.key.group, input.profile)).clamp(0.0, 1.0),
      };
    }

    // 사이클 위치: 이력에서 분할의 어느 날인지 알 수 있는 가장 최근 운동일을 찾아 이어간다.
    // (유산소만 한 날·파트너 전신 날·'+ 하체'처럼 덧붙은 제목 때문에 처음(가슴)으로 돌아가지 않게)
    var cycleIdx = 0;
    final past = input.history.where((h) => !h.isRest && !h.skipped && h.date.isBefore(input.from)).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    int? found;
    for (final h in past) {
      found = cycleIndexOf(h, cycle);
      if (found != null) break;
    }
    if (found != null) {
      cycleIdx = (found + 1) % cycle.length;
    } else if (past.isNotEmpty) {
      // 알 수 없으면 주인공 부위를 가장 오래 쉰 날부터.
      DateTime? lastOf(MuscleGroup g) => lastTrained[g];
      var oldest = 0;
      for (var k = 1; k < cycle.length; k++) {
        final a = lastOf(cycle[k].groups.first), b = lastOf(cycle[oldest].groups.first);
        if (a == null || (b != null && a.isBefore(b))) oldest = k;
      }
      cycleIdx = oldest;
    }

    var streak = _streakBefore(input.from);

    // 전날·전전날 운동(이력 포함) — 연일 같은 운동 피하기용.
    final idsByDay = <String, Set<String>>{
      for (final h in input.history) dateKey(h.date): {for (final e in h.exercises) if (!e.warmup) e.exerciseId},
    };
    // 직전 운동일 2회의 운동(쉬는 날은 건너뛴다 → "운동한 날끼리" 같은 운동이 연달아 오지 않게).
    Set<String> recentIds(DateTime d) {
      final out = <String>{};
      var found = 0;
      for (var k = 1; k <= 14 && found < 2; k++) {
        final ids = idsByDay[dateKey(d.subtract(Duration(days: k)))];
        if (ids == null || ids.isEmpty) continue;
        out.addAll(ids);
        found++;
      }
      return out;
    }
    // 바로 직전 운동일 하나의 운동.
    Set<String> lastDayIds(DateTime d) {
      for (var k = 1; k <= 14; k++) {
        final ids = idsByDay[dateKey(d.subtract(Duration(days: k)))];
        if (ids != null && ids.isNotEmpty) return ids;
      }
      return const {};
    }
    final totalDays = input.to.difference(input.from).inDays + 1;

    for (var i = 0; i < totalDays; i++) {
      final date = dateOnly(input.from.add(Duration(days: i)));
      final key = dateKey(date);

      final fixedDay = input.fixed[key];
      if (fixedDay != null) {
        plans.add(fixedDay);
        idsByDay[key] = {for (final e in fixedDay.exercises) if (!e.warmup) e.exerciseId};
        if (fixedDay.isRest) {
          streak = 0;
        } else if (fixedDay.skipped) {
          // 쉬기로 한 운동일: 그 부위는 안 한 것으로 본다.
          // '루틴 그대로' 모드면 그 날 순서는 지나간 것으로 보고 다음 날은 원래 계획대로 이어간다.
          streak = 0;
          if (input.profile.restMode == 'keep') {
            final i = cycleIndexOf(fixedDay, cycle);
            if (i != null) cycleIdx = (i + 1) % cycle.length;
          }
        } else {
          for (final g in fixedDay.focus) {
            lastTrained[g] = date;
          }
          if (auto) noteMuscles(fixedDay);
          // 고정된 날이 분할의 어느 날과 같으면 사이클을 그 다음으로 넘긴다.
          final i = cycleIndexOf(fixedDay, cycle);
          if (i != null) cycleIdx = (i + 1) % cycle.length;
          streak++;
        }
        continue;
      }
      if (input.restDays.contains(key)) {
        plans.add(_rest(date, '휴식 (직접 설정)'));
        streak = 0;
        continue;
      }
      if (streak >= restStreak) {
        plans.add(_rest(date, '휴식 (연속 $streak일 운동 → 자동 휴식)'));
        streak = 0;
        continue;
      }

      // 회복이 끝난 분할 날을 고른다. 전부 회복 중이면 원래 순서대로.
      // 회복된 날이 여럿이면 먼저 풀린 근육(회복 끝난 지 오래된 날)을 우선한다.
      // 분할 순서와 하루 넘게 차이 날 때만 앞당겨서, 평소엔 순서가 흔들리지 않게.
      var chosen = cycleIdx;
      DateTime? chosenReady;
      // 순서대로 올 날이 이미 회복됐으면 그대로(다른 부위가 더 오래 쉬었다고 앞당기지 않는다:
      // 가슴 → 등 → 하체 순서에서 등이 회복됐는데 하체가 먼저 오는 일이 없게).
      final inOrderReady = _recovered(cycle[cycleIdx].groups, lastTrained, date);
      for (var k = inOrderReady ? cycle.length : 0; k < cycle.length; k++) {
        final idx = (cycleIdx + k) % cycle.length;
        if (!_recovered(cycle[idx].groups, lastTrained, date)) continue;
        final ready = _readyAt(cycle[idx].groups, lastTrained);
        // 순서상 처음 회복된 날이 기본, 그보다 하루 넘게 먼저 풀린 날이 있으면 그 날.
        if (chosenReady == null || ready.isBefore(chosenReady.subtract(const Duration(hours: 24)))) {
          chosen = idx;
          chosenReady = ready;
        }
      }
      final day = cycle[chosen];
      final groups = List<MuscleGroup>.from(day.groups);

      // 너무 오래 쉰 부위를 끼워넣는다 (너무 쉬지도 않게).
      final idle = _idleGroups(lastTrained, date, groups);
      groups.addAll(idle);

      final intensity = streak >= deloadStreak ? 0.85 : 1.0;
      final exercises = SessionGenerator(SessionRequest(
        groups: groups,
        available: input.dayAvailable[key] ?? input.available,
        avoidIds: recentIds(date),
        lastDayIds: lastDayIds(date),
        pinned: input.dayPinned[key] ?? const [],
        progress: input.progress,
        profile: input.profile,
        minutesBudget: (input.profile.sessionMinutes * input.profile.volumeBias).round(),
        intensityFactor: intensity,
        now: date,
        equipmentMax: input.equipmentMax,
        equipmentStep: input.equipmentStep,
        machines: input.machines,
        machineLastUsed: input.machineLastUsed,
        seed: date.millisecondsSinceEpoch ~/ 86400000,
        recovery: recoveryAt(date),
        boost: boost,
        yesterdayGroups: {
          for (final e in lastTrained.entries)
            if (date.difference(e.value).inDays == 1) e.key,
        },
      )).generate();

      idsByDay[key] = {for (final e in exercises) if (!e.warmup) e.exerciseId};
      if (auto) {
        final at = date.add(const Duration(hours: 20));
        for (final e in exercises) {
          if (e.warmup) continue;
          final ex = exerciseById(e.exerciseId);
          if (ex == null) continue;
          for (final m in musclesFor(ex).primary) {
            lastMuscle[m] = at;
          }
        }
      }
      plans.add(DayPlan(
        id: input.newId(),
        userId: input.profile.id,
        date: date,
        gymId: input.dayGym[key],
        kind: DayKind.workout,
        focus: groups,
        exercises: exercises,
        estimatedMinutes: SessionGenerator.estimateMinutes(exercises),
        intensityFactor: intensity,
        title: idle.isEmpty
            ? day.title
            : '${day.title} + ${idle.map((g) => g.label).join('·')}',
      ));

      for (final g in groups) {
        lastTrained[g] = date;
      }
      // 회복 때문에 순서를 건너뛰었어도 사이클은 선택한 날의 다음으로 진행.
      cycleIdx = (chosen + 1) % cycle.length;
      streak++;
    }
    return plans;
  }

  int _streakBefore(DateTime from) {
    var streak = 0;
    var d = from.subtract(const Duration(days: 1));
    while (true) {
      final p = input.history.where((h) => dateKey(h.date) == dateKey(d)).toList();
      if (p.isEmpty || p.first.isRest || p.first.skipped) break;
      streak++;
      d = d.subtract(const Duration(days: 1));
      if (streak > 10) break;
    }
    return streak;
  }

  /// 보조로 따라붙는 부위: 팔, 그리고 주인공이 아닌 어깨('어깨 나눠 하기'의 등 날 후면 어깨,
  /// 밀기 날 어깨). 가슴 날에 어깨를 했다고 다음 날 등 날이 밀리면 안 된다.
  static bool _helper(MuscleGroup g, int i) => i > 0 && (g == MuscleGroup.arms || g == MuscleGroup.shoulder);

  /// 그날의 주요 부위가 모두 회복됐는가.
  ///
  /// 복근·유산소는 매일 해도 되고, 팔은 밀기/당기기 날에 보조로 따라붙으므로
  /// 그날의 첫 부위(주인공)일 때만 회복을 따진다. 그렇지 않으면 PPL에서
  /// 밀기 다음 날 당기기가 "팔이 아직 회복 중"이라며 밀려버린다.
  bool _recovered(
      List<MuscleGroup> groups, Map<MuscleGroup, DateTime> last, DateTime date) {
    for (var i = 0; i < groups.length; i++) {
      final g = groups[i];
      if (g == MuscleGroup.abs || g == MuscleGroup.cardio) continue;
      if (_helper(g, i)) continue;
      final l = last[g];
      if (l == null) continue;
      final hours = date.difference(l).inMinutes / 60;
      if (hours < recoveryHoursFor(g, input.profile)) return false;
    }
    return true;
  }

  /// 그 날 부위가 모두 회복되는 시각(이력 없는 부위는 아주 예전에 회복된 걸로).
  DateTime _readyAt(List<MuscleGroup> groups, Map<MuscleGroup, DateTime> last) {
    var at = DateTime(2000);
    for (var i = 0; i < groups.length; i++) {
      final g = groups[i];
      if (g == MuscleGroup.abs || g == MuscleGroup.cardio) continue;
      if (_helper(g, i)) continue;
      final l = last[g];
      if (l == null) continue;
      final r = l.add(Duration(minutes: (recoveryHoursFor(g, input.profile) * 60).round()));
      if (r.isAfter(at)) at = r;
    }
    return at;
  }

  List<MuscleGroup> _idleGroups(
      Map<MuscleGroup, DateTime> last, DateTime date, List<MuscleGroup> already) {
    final out = <MuscleGroup>[];
    for (final g in MuscleGroup.values) {
      if (g == MuscleGroup.cardio || already.contains(g)) continue;
      final l = last[g];
      if (l == null) continue; // 이력이 없으면 사이클이 알아서 돌아온다
      if (date.difference(l).inDays >= _maxIdleDaysPerGroup) out.add(g);
      if (out.isNotEmpty) break; // 하루에 하나만 끼워넣어 과부하 방지
    }
    return out;
  }

  DayPlan _rest(DateTime date, String title) => DayPlan(
        id: input.newId(),
        userId: input.profile.id,
        date: date,
        kind: DayKind.rest,
        focus: const [],
        title: title,
      );

  /// 미리보기용: 기간 내 운동일/휴식일 수와 부위별 횟수.
  static Map<String, int> summarize(List<DayPlan> plans) {
    final m = <String, int>{'운동일': 0, '휴식일': 0};
    for (final p in plans) {
      if (p.isRest) {
        m['휴식일'] = m['휴식일']! + 1;
      } else {
        m['운동일'] = m['운동일']! + 1;
        for (final g in p.focus) {
          m[g.label] = (m[g.label] ?? 0) + 1;
        }
      }
    }
    return m;
  }

  static int maxStreak(List<DayPlan> plans) {
    var best = 0, cur = 0;
    for (final p in plans) {
      cur = p.isRest ? 0 : cur + 1;
      best = max(best, cur);
    }
    return best;
  }
}
