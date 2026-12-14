import 'dart:math';

import '../data/catalog.dart';
import '../models/models.dart';

/// 개인 회복 시간.
///
/// 부위 기본값(하체 72h, 가슴·등·어깨·팔 48h, 복근·유산소 24h)에
/// 몸 조건(나이·성별·운동 경력·체격)과, 회복됐는지 물어보고 배운 보정을 곱한다.
/// 키만으로는 회복이 달라지지 않아서 체중과 함께 BMI로만 본다.

/// 몸 조건으로 정하는 배수(대략 0.85~1.4).
double bodyRecoveryFactor(MuscleGroup g, UserProfile u) {
  if (g == MuscleGroup.abs || g == MuscleGroup.cardio) return 1.0;
  var f = 1.0;
  final age = u.age;
  // 나이가 들수록 근손상 회복이 느려진다.
  if (age < 25) {
    f *= 0.95;
  } else if (age >= 55) {
    f *= 1.25;
  } else if (age >= 45) {
    f *= 1.15;
  } else if (age >= 35) {
    f *= 1.07;
  }
  // 여성은 같은 상대 강도에서 피로 회복이 조금 빠른 편.
  if (u.sex == Sex.female) f *= 0.92;
  // 경력이 쌓이면 다루는 무게가 커져 큰 부위는 회복이 조금 더 걸린다.
  final big = g == MuscleGroup.legs || g == MuscleGroup.back || g == MuscleGroup.chest;
  if (u.level == TrainingLevel.advanced) f *= big ? 1.1 : 1.05;
  if (u.level == TrainingLevel.intermediate && big) f *= 1.03;
  // 체격: BMI가 아주 높으면 하체·등 부담이 커진다.
  final h = u.heightCm / 100;
  final bmi = h > 0 ? u.weightKg / (h * h) : 22;
  if (bmi >= 30 && (g == MuscleGroup.legs || g == MuscleGroup.back)) f *= 1.05;
  return f;
}

/// 물어보고 배운 보정(1.0 = 그대로). 0.75~1.6.
double learnedRecoveryFactor(MuscleGroup g, UserProfile u) => (u.recoveryAdjust[g.name] ?? 1.0).clamp(0.75, 1.6);

/// 이 사람의 그 부위 회복 시간(시간).
double recoveryHoursFor(MuscleGroup g, UserProfile? u) {
  final base = restRules[g]!.recoveryHours.toDouble();
  if (u == null) return base;
  return base * (bodyRecoveryFactor(g, u) * learnedRecoveryFactor(g, u)).clamp(0.7, 1.9);
}

/// 회복됐는지 물어볼 때의 답.
enum RecoveryFeel {
  sore('아직 뻐근해요', 1.15),
  little('조금 남았어요', 1.07),
  fresh('다 풀렸어요', 0.96);

  const RecoveryFeel(this.label, this.factor);
  final String label;
  final double factor;
}

/// 물어볼 부위: 회복 시간이 막 지난(기본 시간의 한 번 안쪽) 부위 중 아직 안 물어본 것.
class RecoveryCheck {
  RecoveryCheck(this.group, this.lastAt, this.hours);
  final MuscleGroup group;
  final DateTime lastAt;
  final double hours;
  DateTime get dueAt => lastAt.add(Duration(minutes: (hours * 60).round()));
}

/// 끝낸 운동 기록에서 부위별 마지막 '주 부위' 훈련 시각.
Map<MuscleGroup, DateTime> lastTrained(List<DayPlan> plans, {DateTime? now, int days = 14}) {
  final t = now ?? DateTime.now();
  final since = t.subtract(Duration(days: days));
  final out = <MuscleGroup, DateTime>{};
  for (final p in plans) {
    if (!p.isFinished || p.isRest || p.date.isBefore(since)) continue;
    final at = p.endedAt ?? p.finishedAt ?? p.date;
    if (at.isAfter(t)) continue;
    for (final pe in p.exercises) {
      if (pe.warmup || !pe.sets.any((s) => s.completed)) continue;
      final ex = exerciseById(pe.exerciseId);
      if (ex == null) continue;
      final g = ex.group;
      if (out[g] == null || at.isAfter(out[g]!)) out[g] = at;
    }
  }
  return out;
}

RecoveryCheck? pendingRecoveryCheck(List<DayPlan> plans, UserProfile u, {DateTime? now}) {
  final t = now ?? DateTime.now();
  RecoveryCheck? best;
  for (final e in lastTrained(plans, now: t).entries) {
    final g = e.key;
    if (g == MuscleGroup.abs || g == MuscleGroup.cardio) continue;
    final c = RecoveryCheck(g, e.value, recoveryHoursFor(g, u));
    if (t.isBefore(c.dueAt)) continue;
    // 너무 오래 지났으면 기억이 흐려서 묻지 않는다.
    final stale = c.dueAt.add(Duration(hours: max(24, restRules[g]!.recoveryHours)));
    if (t.isAfter(stale)) continue;
    final asked = u.recoveryAsked[g.name];
    if (asked != null && !asked.isBefore(c.dueAt)) continue;
    if (best == null || c.dueAt.isAfter(best.dueAt)) best = c;
  }
  return best;
}
