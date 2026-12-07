import 'package:fit_routine/data/catalog.dart';
import 'package:fit_routine/engine/progression.dart';
import 'package:fit_routine/engine/set_advice.dart';
import 'package:fit_routine/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

PlannedExercise _pe(double w, int reps, {int done = 10}) => PlannedExercise(
      exerciseId: 'assisted_pullup',
      equipmentType: EquipmentType.assistedPullUp,
      restSeconds: 90,
      sets: [for (var i = 0; i < 3; i++) SetEntry(targetReps: reps, targetWeight: w, doneReps: done, completed: true)],
    );

void main() {
  final ex = exerciseById('assisted_pullup')!;

  test('어시스트 풀업: 성공하면 보조를 줄이고, 못 채우면 늘린다', () {
    final p = ExerciseProgress(exerciseId: ex.id, workingWeight: 40, targetReps: 10);
    Progression.apply(_pe(40, 10), p, DateTime(2026, 12, 7));
    expect(p.workingWeight, lessThan(40));

    final q = ExerciseProgress(exerciseId: ex.id, workingWeight: 40, targetReps: 10);
    Progression.apply(_pe(40, 10, done: 5), q, DateTime(2026, 12, 7));
    Progression.apply(_pe(40, 10, done: 5), q, DateTime(2026, 12, 9));
    expect(q.workingWeight, greaterThan(40));
  });

  test('어시스트: 횟수 여유면 보조 줄이기, 모자라면 늘리기, 가볍게 하는 날은 보조 ↑', () {
    final done = SetEntry(targetReps: 10, targetWeight: 40, doneReps: 13, completed: true);
    final a = adviseNextSet(ex, done, SetEntry(targetReps: 10, targetWeight: 40), step: 5)!;
    expect(a.weight, lessThan(40));
    final hard = SetEntry(targetReps: 10, targetWeight: 40, doneReps: 6, completed: true);
    final b = adviseNextSet(ex, hard, SetEntry(targetReps: 10, targetWeight: 40), step: 5)!;
    expect(b.weight, greaterThan(40));
    expect(ex.scaleLoad(40, 0.8), greaterThan(40));
    expect(exerciseById('bb_bench')!.scaleLoad(40, 0.8), lessThan(40));
  });
}
