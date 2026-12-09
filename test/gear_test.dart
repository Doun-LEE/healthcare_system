import 'package:fit_routine/core/store.dart';
import 'package:fit_routine/data/catalog.dart';
import 'package:fit_routine/engine/gear.dart';
import 'package:fit_routine/models/models.dart';
import 'package:fit_routine/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

Future<AppState> _app() async {
  final store = MemoryStore();
  await store.save(AppData(
    currentUserId: 'u',
    profiles: [UserProfile(id: 'u', name: 'a', onboarded: true, splitDays: 3)],
    gyms: [Gym(id: 'g', name: 'A', equipment: [for (final t in EquipmentType.values) GymEquipment(id: t.name, type: t)])],
  ));
  final s = AppState(store);
  await s.load();
  return s;
}

void main() {
  test('장비 %: 걸리는 운동만, 주의 부위 보호하면 더', () {
    final dl = exerciseById('deadlift')!;
    final curl = exerciseById('db_curl')!;
    expect(gearPct(dl, {Gear.belt, Gear.straps}, {}), 10);
    expect(gearPct(curl, {Gear.belt, Gear.straps}, {}), 0);
    expect(gearPct(dl, {Gear.belt}, {InjuryArea.lowerBack}), 5 + gearCautionEase);
    expect(gearPct(dl, {Gear.straps}, {InjuryArea.lowerBack}), 5);
    expect(gearPct(exerciseById('assisted_pullup')!, {Gear.straps}, {}), 0);
  });

  test('장비를 켜면 오늘 걸리는 운동 무게가 오르고, 끄면 돌아온다', () async {
    final s = await _app();
    await s.changeDayFocus(s.today, [MuscleGroup.back], shiftFollowing: false);
    final p = s.planOn(s.today)!;
    final pe = p.exercises.firstWhere((e) => !e.warmup && gearPct(exerciseById(e.exerciseId)!, {Gear.straps}, {}) > 0);
    final before = pe.topSet.targetWeight;
    await s.updateProfile((u) => u.gear.add(Gear.straps));
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final now = s.planOn(s.today)!.exercises.firstWhere((e) => e.exerciseId == pe.exerciseId);
    expect(now.gearPct, 5);
    expect(now.topSet.targetWeight, greaterThan(before));
    await s.updateProfile((u) => u.gear.remove(Gear.straps));
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final back = s.planOn(s.today)!.exercises.firstWhere((e) => e.exerciseId == pe.exerciseId);
    expect(back.gearPct, 0);
    expect((back.topSet.targetWeight - before).abs(), lessThanOrEqualTo(5));
  });

  test('장비로 올린 무게는 진행 기준에 안 쌓인다', () async {
    final s = await _app();
    await s.updateProfile((u) => u.gear.addAll({Gear.straps, Gear.belt}));
    await Future<void>.delayed(const Duration(milliseconds: 500));
    await s.changeDayFocus(s.today, [MuscleGroup.back], shiftFollowing: false);
    final p = s.planOn(s.today)!;
    final pe = p.exercises.firstWhere((e) => !e.warmup && e.gearPct >= 5);
    final top = pe.topSet.targetWeight;
    for (var i = 0; i < pe.sets.length; i++) {
      await s.toggleSet(p, pe, i);
    }
    await s.finishDay(p);
    final w = s.progress[pe.exerciseId]!.workingWeight;
    expect(w, lessThan(top + 5));
    expect(w, lessThan(top * 1.06));
  });
}
