import 'package:fit_routine/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('주로 쓰는 기구: 가장 많이 쓴 기구, 기록 없으면 마지막 기구, 저장해도 유지', () {
    final p = ExerciseProgress(exerciseId: 'x', workingWeight: 50, targetReps: 10, lastMachine: '케이블');
    expect(p.favoriteMachine, '케이블');
    p.machineUses.addAll({'엠토쳐 와이드 풀다운 리어': 5, '케이블': 1});
    expect(p.favoriteMachine, '엠토쳐 와이드 풀다운 리어');
    final back = ExerciseProgress.fromJson(p.toJson());
    expect(back.favoriteMachine, '엠토쳐 와이드 풀다운 리어');
  });
}
