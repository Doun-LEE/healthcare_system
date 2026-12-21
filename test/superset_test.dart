import 'package:fit_routine/core/store.dart';
import 'package:fit_routine/engine/session_generator.dart';
import 'package:fit_routine/engine/progression.dart';
import 'package:fit_routine/models/models.dart';
import 'package:fit_routine/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

Future<AppState> _state() async {
  final store = MemoryStore();
  await store.save(AppData(
    currentUserId: 'u',
    profiles: [UserProfile(id: 'u', name: 'a', onboarded: true, splitDays: 3)],
    gyms: [Gym(id: 'g', name: 'A', equipment: [for (final t in EquipmentType.values) GymEquipment(id: t.name, type: t)])],
  ));
  final s = AppState(store);
  await s.load();
  await s.changeDayFocus(s.today, [MuscleGroup.chest, MuscleGroup.arms], shiftFollowing: false);
  return s;
}

void main() {
  test('슈퍼세트로 묶으면 둘이 같은 묶음, 예상 시간이 줄고, 풀거나 떨어뜨리면 표시가 사라진다', () async {
    final s = await _state();
    final p = s.planOn(s.today)!;
    final mains = p.exercises.where((e) => !e.warmup).toList();
    final a = mains[0], b = mains[1];
    final before = SessionGenerator.estimateMinutes(p.exercises);

    await s.linkSuperset(p, a);
    expect(a.superset, isNotNull);
    expect(b.superset, a.superset);
    expect(s.supersetOf(p, a), [a, b]);
    expect(SessionGenerator.estimateMinutes(p.exercises), lessThan(before));

    // 저장했다 불러와도 유지
    expect(PlannedExercise.fromJson(a.toJson()).superset, a.superset);

    // 순서를 바꿔 떨어지면 혼자 남은 표시는 지워진다
    await s.moveExercise(p, b, 1);
    expect(a.superset, isNull);
    expect(b.superset, isNull);

    await s.moveExercise(p, b, -1);
    await s.linkSuperset(p, a);
    await s.unlinkSuperset(p, b);
    expect(a.superset, isNull);
  });

  test('직접 바꾼 운동 순서는 앱을 다시 열거나 구역 순서 설정을 바꿔도 그대로', () async {
    final s = await _state();
    final p = s.planOn(s.today)!;
    final last = p.exercises.last;
    while (p.exercises.first != last) {
      await s.moveExercise(p, last, -1);
    }
    final ids = [for (final e in p.exercises) e.exerciseId];
    expect(p.ordered, isTrue);
    await s.catchUpMissed();
    await s.updateProfile((u) => u.sectionOrder = ['lower', 'upper', 'abs', 'cardio']);
    expect([for (final e in s.planOn(s.today)!.exercises) e.exerciseId], ids);
    expect(DayPlan.fromJson(p.toJson()).ordered, isTrue);
  });

  test('워밍업으로 바꾸기: 본 운동이 워밍업 구역으로 가고 가볍게 처방된다', () async {
    final s = await _state();
    final p = s.planOn(s.today)!;
    final m = p.exercises.where((e) => !e.warmup && e.sets.any((x) => x.targetWeight > 0)).first;
    final heavy = m.topSet.targetWeight;
    await s.makeWarmup(p, m);
    final w = p.exercises.firstWhere((e) => e.exerciseId == m.exerciseId);
    expect(w.warmup, isTrue);
    expect(w.topSet.targetWeight, lessThan(heavy));
    final i = p.exercises.indexOf(w);
    expect(p.exercises.skip(i + 1).any((e) => e.warmup), isFalse, reason: '워밍업 구역 맨 뒤');
    expect(p.exercises.take(i).every((e) => e.warmup), isTrue, reason: '본 운동보다 앞');
  });

  test('워밍업 끄기: 워밍업 운동이 본 운동으로 바뀐다(본 운동 무게로 다시 처방)', () async {
    final s = await _state();
    final p = s.planOn(s.today)!;
    var w = p.exercises.where((e) => e.warmup && e.sets.any((x) => x.targetWeight > 0)).firstOrNull;
    if (w == null) return; // 이 날 무게 있는 워밍업이 없으면 확인할 것 없음
    final id = w.exerciseId;
    final light = w.topSet.targetWeight;
    await s.makeMain(p, w);
    final m = p.exercises.firstWhere((e) => e.exerciseId == id);
    expect(m.warmup, isFalse);
    expect(m.topSet.targetWeight, greaterThanOrEqualTo(light));
  });

  test('워밍업끼리도 슈퍼세트로 묶을 수 있다(워밍업-본 운동은 안 됨)', () async {
    final s = await _state();
    final p = s.planOn(s.today)!;
    final xs = p.exercises;
    for (var i = 0; i + 1 < xs.length; i++) {
      final c = s.supersetNextCandidate(p, xs[i]);
      if (xs[i].warmup != xs[i + 1].warmup) expect(c, isNull);
    }
    final w = [for (var i = 0; i + 1 < xs.length; i++) if (xs[i].warmup && xs[i + 1].warmup && s.supersetNextCandidate(p, xs[i]) != null) i];
    if (w.isEmpty) return;
    await s.linkSuperset(p, xs[w.first]);
    expect(xs[w.first].superset, isNotNull);
    expect(xs[w.first + 1].superset, xs[w.first].superset);
  });

  test('드랍세트: 마지막 세트 뒤에 약 75% 무게로 붙고, 세트 추가는 그 앞에, 진행 계산에선 빠진다', () async {
    final s = await _state();
    final p = s.planOn(s.today)!;
    final pe = p.exercises.firstWhere((e) => !e.warmup && e.sets.isNotEmpty && e.topSet.targetWeight >= 20);
    final n = pe.sets.length;
    final w = pe.sets.last.targetWeight;
    await s.addDropSet(p, pe);
    expect(pe.sets.length, n + 1);
    expect(pe.isDrop(n), isTrue);
    expect(pe.sets.last.targetWeight, lessThan(w));
    expect(pe.sets.last.targetWeight, greaterThanOrEqualTo(w * 0.6));
    await s.addSet(p, pe);
    expect(pe.isDrop(n + 1), isTrue);
    expect(pe.isDrop(n), isFalse);
    final j = PlannedExercise.fromJson(pe.toJson());
    expect(j.drops, 1);
    // 본 세트는 다 성공, 드랍세트는 횟수 모자람 → 실패로 보지 않는다.
    for (final x in pe.sets) {
      x.completed = true;
    }
    pe.sets.last.doneReps = 3;
    final r = Progression.apply(pe, ExerciseProgress(exerciseId: pe.exerciseId, workingWeight: w, targetReps: pe.topSet.targetReps), DateTime(2026));
    expect(r.progress.consecutiveFail, 0);
    await s.removeDropSets(p, pe);
    expect(pe.drops, 0);
    expect(pe.sets.length, n + 1);
  });
}
