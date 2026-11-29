import 'package:fit_routine/services/kakao_geocode.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('주소에서 도로명+번호만', () {
    expect(roadPart('오산로 195 명신빌딩 2층 보스턴피트니스'), '오산로 195');
    expect(roadPart('테헤란로 123-4 3층'), '테헤란로 123-4');
    expect(roadPart('역삼동 123'), '역삼동 123');
    expect(kakaoGeocodeReady, isFalse); // 테스트엔 키 없음
  });
}
