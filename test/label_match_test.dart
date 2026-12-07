import 'package:fit_routine/data/label_match.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('이름표 글자로 브랜드 모델 찾기', () {
    final a = matchLabel('HAMMER STRENGTH\nISO-LATERAL BENCH PRESS');
    expect(a, isNotEmpty);
    expect(a.first.brand.key, 'hammer');
    expect(a.first.model.name, contains('(Iso-Lateral Bench Press)'));
    final b = matchLabel('뉴텍 온힘 친업 딥 어시스트');
    expect(b.first.model.name, contains('온힘 친업'));
    expect(matchLabel('안녕하세요'), isEmpty);
  });
}
