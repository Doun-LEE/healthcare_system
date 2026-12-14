import 'package:fit_routine/core/store.dart';
import 'package:fit_routine/data/catalog.dart';
import 'package:fit_routine/models/models.dart';
import 'package:fit_routine/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('기구를 직접 고르면 그 운동은 앞으로 그 기구(다른 종류여도)로 짠다', () async {
    final gym = Gym(id: 'g', name: 'A', equipment: [
      GymEquipment(id: 'c', type: EquipmentType.cableMachine, customName: '뉴텍 케이블 크로스오버'),
      GymEquipment(id: 'w', type: EquipmentType.latPulldownPlateLoaded, customName: '뉴텍 엠토쳐 와이드 풀다운 리어'),
      GymEquipment(id: 'd', type: EquipmentType.dumbbell),
    ]);
    final store = MemoryStore();
    await store.save(AppData(currentUserId: 'u', profiles: [UserProfile(id: 'u', name: 'a', onboarded: true)], gyms: [gym]));
    final s = AppState(store);
    await s.load();
    await s.changeDayFocus(s.today, [MuscleGroup.back], shiftFollowing: false);
    final p = s.planOn(s.today)!;
    var pe = p.exercises.where((e) => e.exerciseId == 'single_arm_pulldown').firstOrNull;
    if (pe == null) {
      await s.addExercise(p, exerciseById('single_arm_pulldown')!);
      pe = p.exercises.firstWhere((e) => e.exerciseId == 'single_arm_pulldown');
    }
    final opt = s.gearChoices(p, pe).firstWhere((g) => g.$2 == '뉴텍 엠토쳐 와이드 풀다운 리어');
    await s.pickGear(p, pe, opt.$1, opt.$2);
    final now = p.exercises.firstWhere((e) => e.exerciseId == 'single_arm_pulldown');
    expect(now.machine, '뉴텍 엠토쳐 와이드 풀다운 리어');
    expect(now.equipmentType, EquipmentType.latPulldownPlateLoaded);
    expect(s.currentUser!.machinePref['single_arm_pulldown'], '뉴텍 엠토쳐 와이드 풀다운 리어');

    // 새로 넣어도(다른 날) 그 기구로
    final d2 = s.today.add(const Duration(days: 2));
    await s.changeDayFocus(d2, [MuscleGroup.back], shiftFollowing: false);
    final p2 = s.planOn(d2)!;
    p2.exercises.removeWhere((e) => e.exerciseId == 'single_arm_pulldown');
    final added = await s.addExercise(p2, exerciseById('single_arm_pulldown')!);
    expect(added!.machine, '뉴텍 엠토쳐 와이드 풀다운 리어');
    expect(UserProfile.fromJson(s.currentUser!.toJson()).machinePref, s.currentUser!.machinePref);
  });
}
