import 'package:fit_routine/core/store.dart';
import 'package:fit_routine/models/models.dart';
import 'package:fit_routine/models/official_gym.dart';
import 'package:fit_routine/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('공식 헬스장: 저장·복원, 거리', () {
    final o = OfficialGym(
      id: 'og1',
      name: '보스턴 피트니스',
      region: '서울 강남구',
      lat: 37.5,
      lng: 127.03,
      equipment: [GymEquipment(id: 'e1', type: EquipmentType.legPress, customName: '해머 레그프레스', hasPhoto: true, photoBy: 'admin')],
      verifiedAt: DateTime(2026, 11, 29),
      updatedAt: DateTime(2026, 11, 29, 10),
    );
    final b = OfficialGym.fromJson(o.toJson());
    expect(b.name, '보스턴 피트니스');
    expect(b.equipment.single.customName, '해머 레그프레스');
    expect(b.equipment.single.hasPhoto, isFalse); // 사진 유무는 기기마다
    expect(b.equipment.single.photoBy, 'admin'); // 사진은 받아 올 수 있게
    expect(b.updatedAt, DateTime(2026, 11, 29, 10));
    expect(OfficialGym.distanceKm(37.5, 127.0, 37.5, 127.0), 0);
    expect(OfficialGym.distanceKm(37.5665, 126.978, 37.4979, 127.0276), closeTo(8.9, 0.6)); // 시청 ↔ 강남역
  });

  test('공식 헬스장 추가 → 내 헬스장(같은 기구 id), 인증 표시, 고치면 업데이트 알림', () async {
    final store = MemoryStore();
    await store.save(AppData(currentUserId: 'u', profiles: [UserProfile(id: 'u', name: 'a', onboarded: true)], gyms: []));
    final s = AppState(store);
    await s.load();
    final o = OfficialGym(
      id: 'og1',
      name: 'A',
      equipment: [GymEquipment(id: 'e1', type: EquipmentType.legPress), GymEquipment(id: 'e2', type: EquipmentType.latPulldown)],
      updatedAt: DateTime(2026, 11, 1),
    );
    s.officialGyms = [o];
    final g = await s.addOfficialGym(o);
    expect(g.officialId, 'og1');
    expect(g.equipment.map((e) => e.id), ['e1', 'e2']);
    expect(s.activeGym?.id, g.id);
    expect(s.isVerifiedGym(g), isTrue);
    expect(identical(await s.addOfficialGym(o), g), isTrue); // 두 번 눌러도 하나
    // 관리자가 기구를 고침
    final o2 = OfficialGym(id: 'og1', name: 'A', equipment: [GymEquipment(id: 'e1', type: EquipmentType.legPress)], updatedAt: DateTime(2026, 11, 20));
    s.officialGyms = [o2];
    expect(s.isVerifiedGym(g), isFalse);
    expect(s.officialUpdateFor(g), isNotNull);
    await s.applyOfficialUpdate(g);
    expect(g.equipment.map((e) => e.id), ['e1']);
    expect(s.officialUpdateFor(g), isNull);
    expect(s.isVerifiedGym(g), isTrue);
    expect(Gym.fromJson(g.toJson()).officialId, 'og1');
  });
}
