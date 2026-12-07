import 'package:fit_routine/core/store.dart';
import 'package:fit_routine/data/catalog.dart';
import 'package:fit_routine/models/models.dart';
import 'package:fit_routine/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('기구에 직접 등록한 운동: 저장·불러오기, 운동 목록에 올라가고 루틴 처방도 된다', () async {
    final eq = GymEquipment(id: 'm1', type: EquipmentType.otherMachine, customName: '이상한 프레스', mechanism: LoadMechanism.pin)
      ..move = CustomMove(name: '와이드 프레스', group: MuscleGroup.chest, emphasis: ['가슴 바깥쪽', '삼두'], compound: true);
    final back = GymEquipment.fromJson(eq.toJson());
    expect(back.type, EquipmentType.otherMachine);
    expect(eq.toJson()['type'], 'bodyweight'); // 예전 앱은 맨몸으로 읽어 멈추지 않게
    expect(back.move!.name, '와이드 프레스');
    expect(back.move!.emphasis, contains('삼두'));

    final store = MemoryStore();
    await store.save(AppData(
      currentUserId: 'u',
      profiles: [UserProfile(id: 'u', name: 'a', onboarded: true, splitDays: 3)],
      gyms: [Gym(id: 'g', name: 'A', equipment: [eq, GymEquipment(id: 'd', type: EquipmentType.dumbbell)])],
    ));
    final s = AppState(store);
    await s.load();
    final ex = exerciseById('cx_m1');
    expect(ex, isNotNull);
    expect(ex!.group, MuscleGroup.chest);
    await s.changeDayFocus(s.today, [MuscleGroup.chest], shiftFollowing: false);
    final p = s.planOn(s.today)!;
    final pe = await s.addExercise(p, ex);
    expect(pe!.machine, '이상한 프레스');
    expect(pe.sets.first.targetWeight, greaterThan(0));

    await s.setEquipmentMove('g', 'm1', null);
    expect(exerciseById('cx_m1'), isNull);
  });
}
