import 'package:fit_routine/core/store.dart';
import 'package:fit_routine/models/models.dart';
import 'package:fit_routine/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('지난 날 기록 입력: 루틴을 만들고 세트를 체크해 끝내면 그 날 운동으로 기록', () async {
    final store = MemoryStore();
    await store.save(AppData(
      currentUserId: 'u',
      profiles: [UserProfile(id: 'u', name: '나', onboarded: true, splitDays: 3, workoutHour: 19)],
      gyms: [Gym(id: 'g', name: 'A', equipment: [for (final t in EquipmentType.values) GymEquipment(id: t.name, type: t)])],
    ));
    final s = AppState(store);
    await s.load();
    final d = s.today.subtract(const Duration(days: 5));
    final plan = (await s.regenerateDay(d))!;
    expect(plan.isRest, isFalse);
    expect(plan.exercises, isNotEmpty);
    final pe = plan.exercises.firstWhere((e) => !e.warmup);
    final realToday = s.today;
    await s.toggleSet(plan, pe, 0);
    expect(s.today, realToday, reason: '지난 날 세트를 체크해도 오늘은 오늘');
    await s.finishDay(plan);
    final p = s.planOn(d)!;
    expect(p.isFinished, isTrue);
    expect(dateOnly(p.finishedAt!), dateOnly(d));
    expect(p.startedAt, isNull);
    expect(s.progress[pe.exerciseId]?.lastPerformed?.isBefore(s.today), isTrue);
  });
}
