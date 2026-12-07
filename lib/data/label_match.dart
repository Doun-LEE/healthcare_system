import 'brands.dart';

/// 기구 이름표 사진에서 읽은 글자 → 브랜드 모델 후보(점수 높은 순).
class LabelMatch {
  const LabelMatch(this.brand, this.model, this.score);
  final EquipmentBrand brand;
  final BrandModel model;
  final double score;
}

final _split = RegExp(r'[\s()/·,\-\[\]]+');

/// 모델 이름의 낱말(2글자 이상). 'LPS-114' 같은 코드는 붙여서도 본다.
List<String> _words(String name) {
  final out = <String>{};
  for (final w in name.split(_split)) {
    final f = searchFold(w);
    if (f.length >= 2) out.add(f);
  }
  for (final m in RegExp(r'[A-Za-z]+[\s\-]?\d+[A-Za-z]?').allMatches(name)) {
    out.add(searchFold(m.group(0)!));
  }
  return out.toList();
}

/// [text]: 글자 인식 결과. 브랜드 이름이 보이면 그 브랜드 모델만, 아니면 전체에서 찾는다.
List<LabelMatch> matchLabel(String text, {int limit = 6}) {
  final hay = searchFold(text.replaceAll('\n', ' '));
  if (hay.length < 3) return const [];
  bool brandSeen(EquipmentBrand b) => [b.name, b.badgeName, ...b.aliases].map(searchFold).where((a) => a.length >= 2).any(hay.contains);
  final seen = equipmentBrands.where(brandSeen).toList();
  final pool = seen.isEmpty ? equipmentBrands : seen;
  final out = <LabelMatch>[];
  for (final b in pool) {
    for (final m in b.models) {
      final ws = _words(m.name);
      if (ws.isEmpty) continue;
      // 이름표는 한글이나 영문 한쪽만 있는 경우가 많아, 한글 낱말·영문 낱말을 따로 맞춰 더 잘 맞는 쪽을 쓴다.
      double ratio(Iterable<String> part) {
        var hit = 0.0, total = 0.0;
        for (final w in part) {
          final weight = w.length.clamp(2, 8).toDouble();
          total += weight;
          if (hay.contains(w)) hit += weight;
        }
        return total == 0 ? 0 : hit / total;
      }
      final ko = RegExp('[가-힣]');
      final r = [ratio(ws.where(ko.hasMatch)), ratio(ws.where((w) => !ko.hasMatch(w)))].reduce((a, b) => a > b ? a : b);
      if (r == 0) continue;
      // 브랜드도 안 보이고 낱말도 조금만 맞으면 버린다.
      if (seen.isEmpty && r < 0.5) continue;
      out.add(LabelMatch(b, m, r + (seen.contains(b) ? 0.5 : 0)));
    }
  }
  out.sort((a, b) => b.score.compareTo(a.score));
  return out.take(limit).toList();
}
