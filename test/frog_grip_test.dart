import 'package:fit_routine/data/catalog.dart';
import 'package:fit_routine/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('랫풀다운·시티드 로우에는 프로그 그립 5종, 다른 운동엔 없음', () {
    expect(frogGripsFor('lat_pulldown').length, 5);
    expect(frogGripsFor('close_grip_pulldown').first.$2, 'close_grip_pulldown');
    expect(frogGripsFor('lat_pulldown').last.$2, 'lat_pulldown');
    expect(frogGripsFor('seated_row').last.$2, 'wide_seated_row');
    expect(frogGripsFor('tri_pushdown'), isEmpty);
  });

  test('고른 손잡이는 저장되고 기록에도 남는다', () {
    final pe = PlannedExercise(
      exerciseId: 'close_grip_pulldown',
      equipmentType: EquipmentType.values.first,
      restSeconds: 90,
      sets: [SetEntry(targetReps: 10, targetWeight: 50)],
    )..grip = '프로그 그립 · 짧은 평평';
    expect(PlannedExercise.fromJson(pe.toJson()).grip, '프로그 그립 · 짧은 평평');
    expect(pe.copyWith(note: 'x').grip, '프로그 그립 · 짧은 평평');
    final p = ExerciseProgress(exerciseId: 'x', workingWeight: 50)..lastGrip = '프로그 그립 · 와이드';
    expect(ExerciseProgress.fromJson(p.toJson()).lastGrip, '프로그 그립 · 와이드');
  });
}
