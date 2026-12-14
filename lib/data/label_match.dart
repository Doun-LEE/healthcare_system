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

/// 동네 헬스장에서 흔한 순서(점수가 같을 때 앞에 둔다).
const _common = ['newtech', 'drax', 'lexco', 'hammer', 'lifefitness', 'technogym', 'matrix', 'cybex', 'panatta', 'gym80'];

/// 영문 별칭이 글자 인식 결과에 있는지. 짧은 별칭('ion' 등)은 낱말로 따로 있을 때만,
/// 긴 별칭은 한 글자 틀려도(NEWTEGH) 맞은 걸로 본다.
bool _latinSeen(String alias, List<String> words, String hay) {
  final a = searchFold(alias);
  if (a.length < 2) return false;
  if (a.length <= 4) return words.contains(a);
  if (hay.contains(a)) return true;
  if (a.length < 6) return false;
  for (var i = 0; i + a.length <= hay.length; i++) {
    var diff = 0;
    for (var j = 0; j < a.length && diff <= 1; j++) {
      if (hay.codeUnitAt(i + j) != a.codeUnitAt(j)) diff++;
    }
    if (diff <= 1) return true;
  }
  return false;
}

/// [text]: 글자 인식 결과. 브랜드 이름이 보이면 그 브랜드 모델만, 아니면 전체에서 찾는다.
/// [prefer]: 이 헬스장에 이미 있는 기구의 브랜드(점수가 비슷하면 앞에).
List<LabelMatch> matchLabel(String text, {int limit = 6, Set<String> prefer = const {}}) {
  final hay = searchFold(text.replaceAll('\n', ' '));
  if (hay.length < 3) return const [];
  final words = text.toLowerCase().split(RegExp(r'[^a-z0-9가-힣]+')).where((w) => w.isNotEmpty).toList();
  final ko = RegExp('[가-힣]');
  bool brandSeen(EquipmentBrand b) => [b.name, b.badgeName, ...b.aliases].any((a) {
        if (ko.hasMatch(a)) {
          final f = searchFold(a);
          return f.length >= 2 && hay.contains(f);
        }
        return _latinSeen(a, words, hay);
      });
  final seen = equipmentBrands.where(brandSeen).toList();
  final pool = seen.isEmpty ? equipmentBrands : seen;
  final out = <LabelMatch>[];
  // 이름표에서 읽은 낱말(모델이 이 낱말들을 얼마나 덮는지도 본다).
  final labelWords = {for (final w in words) if (w.length >= 2) searchFold(w)};
  for (final b in pool) {
    // 모델 이름 속 브랜드 낱말('뉴텍' 등)은 브랜드 점수로 따로 보니 낱말 비교에선 뺀다.
    final brandWords = {for (final a in [b.name, b.badgeName, ...b.aliases]) ..._words(a)};
    for (final m in b.models) {
      final ws = _words(m.name).where((w) => !brandWords.contains(w)).toList();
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
      final r = [ratio(ws.where(ko.hasMatch)), ratio(ws.where((w) => !ko.hasMatch(w)))].reduce((a, b) => a > b ? a : b);
      if (r == 0) continue;
      // 브랜드도 안 보이고 낱말도 조금만 맞으면 버린다.
      if (seen.isEmpty && r < 0.5) continue;
      final name = searchFold(m.name);
      final cover = labelWords.isEmpty ? 0.0 : labelWords.where(name.contains).length / labelWords.length;
      out.add(LabelMatch(b, m, r + 0.3 * cover + (seen.contains(b) ? 0.5 : 0)));
    }
  }
  int rank(LabelMatch m) {
    final i = _common.indexOf(m.brand.key);
    return (prefer.contains(m.brand.key) ? 0 : 100) + (i < 0 ? 50 : i);
  }
  // 점수가 거의 같으면(브랜드 이름을 못 읽은 경우 등) 이 헬스장 브랜드 → 흔한 브랜드 순.
  out.sort((a, b) {
    final d = b.score - a.score;
    if (d.abs() > 0.05) return d > 0 ? 1 : -1;
    final r = rank(a).compareTo(rank(b));
    return r != 0 ? r : (d > 0 ? 1 : d < 0 ? -1 : 0);
  });
  return out.take(limit).toList();
}
