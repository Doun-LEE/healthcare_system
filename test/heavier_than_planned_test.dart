import 'package:fit_routine/engine/progression.dart';
import 'package:fit_routine/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('처방(20kg×13)보다 훨씬 무겁게 적은 횟수로 들면 실패가 아니라 기준을 올린다', () {
    final pe = PlannedExercise(
      exerciseId: 'bb_squat',
      equipmentType: EquipmentType.values.first,
      restSeconds: 150,
      sets: [
        SetEntry(targetReps: 13, targetWeight: 20, doneReps: 8, doneWeight: 100, completed: true),
        SetEntry(targetReps: 13, targetWeight: 20, doneReps: 6, doneWeight: 120, completed: true),
        SetEntry(targetReps: 13, targetWeight: 20, doneReps: 5, doneWeight: 140, completed: true),
      ],
    );
    final cur = ExerciseProgress(exerciseId: 'bb_squat', workingWeight: 32.5, targetReps: 8);
    final r = Progression.apply(pe, cur, DateTime(2026, 11, 30));
    expect(r.progress.workingWeight, greaterThanOrEqualTo(120));
    expect(r.progress.lastSetsAt(8), greaterThan(120));
  });
}
