import 'package:fit_routine/core/store.dart';
import 'package:fit_routine/data/catalog.dart';
import 'package:fit_routine/engine/session_generator.dart';
import 'package:fit_routine/models/models.dart';
import 'package:fit_routine/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

PlannedExercise _gen(String id, EquipmentType t, ExerciseProgress p, [String? machine]) => SessionGenerator(SessionRequest(
      groups: [exerciseById(id)!.group],
      available: {t},
      progress: {id: p},
      profile: UserProfile(id: 'u', name: 'a'),
      minutesBudget: 60,
      machines: {
        t: [?machine],
      },
    )).planExercise(exerciseById(id)!);

void main() {
  test('페이스 풀: 케이블 기구는 한 목록, 랫풀다운은 안 나오고 손잡이를 고른다', () async {
    final store = MemoryStore();
    await store.save(AppData(
      currentUserId: 'u',
      profiles: [UserProfile(id: 'u', name: 'a', onboarded: true, splitDays: 3)],
      gyms: [
        Gym(id: 'g', name: 'A', equipment: [
          GymEquipment(id: '1', type: EquipmentType.cableMachine, customName: '뉴텍 케이블 크로스오버'),
          GymEquipment(id: '2', type: EquipmentType.multiStation),
          GymEquipment(id: '3', type: EquipmentType.latPulldown, customName: '뉴텍 온힘 랫풀다운'),
          GymEquipment(id: '4', type: EquipmentType.resistanceBand),
        ])
      ],
    ));
    final s = AppState(store);
    await s.load();
    await s.changeDayFocus(s.today, [MuscleGroup.back], shiftFollowing: false);
    final p = s.planOn(s.today)!;
    p.exercises.removeWhere((e) => e.exerciseId == 'face_pull');
    var pe = (await s.addExercise(p, exerciseById('face_pull')!))!;
    expect(pe.equipmentType, EquipmentType.cableMachine);
    final names = [for (final g in s.gearChoices(p, pe)) g.$2];
    expect(names, containsAll(['뉴텍 케이블 크로스오버', '멀티 스테이션(홈짐·케이블 정글)']));
    expect(names, isNot(contains('뉴텍 온힘 랫풀다운')));
    expect(names.toSet().length, names.length);
    expect(s.toolChoices(p, pe), isEmpty);
    expect(gripOptions['face_pull'], contains('로프'));

    final i = p.exercises.indexOf(pe);
    await s.setGrip(p, pe, 'face_pull', '일자 바');
    expect(p.exercises[i].grip, '일자 바');
    await s.setGear(p, p.exercises[i], EquipmentType.resistanceBand, EquipmentType.resistanceBand.label);
    pe = p.exercises[i];
    expect(pe.equipmentType, EquipmentType.resistanceBand);
    expect(gripFor('face_pull', pe.equipmentType), isNull);

    await s.setGear(p, pe, EquipmentType.cableMachine, '멀티 스테이션(홈짐·케이블 정글)');
    expect(p.exercises[i].equipmentType, EquipmentType.cableMachine);
    expect(s.equipmentLabelFor(p, EquipmentType.cableMachine, pe: p.exercises[i]), '멀티 스테이션(홈짐·케이블 정글)');
  });

  test('바벨 랙은 브랜드와 상관없이 하나, 스미스는 기구별', () {
    expect(EquipmentType.squatRack.weightKey('뉴텍 파워 랙'), EquipmentType.barbell.weightKey('아무 바벨'));
    expect(EquipmentType.smithMachine.weightKey('뉴텍 스미스'), '뉴텍 스미스');
    final p = ExerciseProgress(exerciseId: 'bb_squat', workingWeight: 100, targetReps: 8, machineWeights: {'뉴텍 스미스': 60}, lastMachine: '뉴텍 스미스');
    expect(_gen('bb_squat', EquipmentType.smithMachine, p, '뉴텍 스미스').topSet.targetWeight, 60);
  });

  test('정체기로 10% 낮춘 무게를 지난 세트 기록이 되돌리지 않는다', () {
    final sets = [for (var i = 0; i < 3; i++) const SetRecord(reps: 8, weight: 100, target: 8)];
    final low = ExerciseProgress(exerciseId: 'bb_squat', workingWeight: 90, targetReps: 8, lastSets: sets);
    expect(_gen('bb_squat', EquipmentType.squatRack, low).topSet.targetWeight, 90);
    // 옛 기준이 터무니없이 낮으면 실제로 든 세트로
    final stuck = ExerciseProgress(exerciseId: 'bb_squat', workingWeight: 32.5, targetReps: 8, lastSets: sets);
    expect(_gen('bb_squat', EquipmentType.squatRack, stuck).topSet.targetWeight, 100);
  });
}
