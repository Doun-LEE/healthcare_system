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

  test('브랜드 글자를 못 읽어도 다른 브랜드(짐80 등)가 먼저 나오지 않고, 헬스장 브랜드가 앞에', () {
    final r = matchLabel('레그 익스텐션', prefer: {'newtech'});
    expect(r.first.brand.key, 'newtech');
    expect(matchLabel('LEG EXTENSION').first.brand.key, isNot('cybex')); // 'extens-ion'의 ion은 브랜드가 아님
  });

  test('브랜드 이름이 한 글자 틀려도(NEWTEGH) 뉴텍으로 본다', () {
    final r = matchLabel('NEWTEGH WELLNESS\n레그 익스텐션');
    expect(r.every((m) => m.brand.key == 'newtech'), isTrue);
    expect(r.first.model.name, contains('레그 익스텐션'));
  });
}
