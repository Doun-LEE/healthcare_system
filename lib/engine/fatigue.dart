import 'dart:math';

import '../data/catalog.dart';
import '../models/models.dart';

/// 오늘 먼저 한 운동 때문에 지친 정도(%)로, 아직 시작 안 한 운동의 무게를 덜어 준다.
/// 루틴 순서가 아니라 실제로 세트를 체크한 운동만 센다(순서를 바꿔 해도 맞게).
class Fatigue {
  static const _keys = ['삼두', '이두', '전면 어깨', '측면 어깨', '후면 어깨', '승모', '등 하부', '둔근', '햄스트링', '대퇴사두'];

  /// 이 운동이 쓰는 근육(강조 부위 + 복합 운동이면 같이 쓰는 근육).
  static Set<String> muscles(Exercise e) {
    final s = {for (final k in _keys) if (e.emphasis.any((m) => m.contains(k))) k};
    if (e.compound) {
      switch (e.group) {
        case MuscleGroup.chest:
          s.addAll(['삼두', '전면 어깨']);
        case MuscleGroup.shoulder:
          s.addAll(['삼두', '전면 어깨']);
        case MuscleGroup.back:
          s.addAll(['이두', '후면 어깨']);
        case MuscleGroup.legs:
          s.addAll(['둔근', '대퇴사두']);
        default:
          break;
      }
    }
    return s;
  }

  /// [target]을 하기 전에 [done](운동, 끝낸 세트 수)을 했으면 몇 % 덜지. 최대 15%.
  /// 같은 부위: 복합 5%·고립 3%, 겹치는 근육(가슴 프레스 → 숄더 프레스의 삼두·전면 어깨 등): 3%. 3세트 미만이면 비례.
  static int percent(Exercise target, Iterable<(Exercise, int)> done) {
    if (target.group == MuscleGroup.abs || target.group == MuscleGroup.cardio) return 0;
    if (target.loadType == LoadType.cardio || target.loadType == LoadType.bodyweight) return 0;
    final mine = muscles(target);
    var total = 0.0;
    for (final (d, n) in done) {
      if (d.id == target.id || n <= 0) continue;
      if (d.group == MuscleGroup.abs || d.group == MuscleGroup.cardio || d.loadType == LoadType.cardio) continue;
      final w = min(1.0, n / 3);
      if (d.group == target.group) {
        total += (d.compound ? 5 : 3) * w;
      } else if (muscles(d).intersection(mine).isNotEmpty) {
        total += 3 * w;
      }
    }
    return min(15, total.round());
  }
}
