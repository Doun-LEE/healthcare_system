/// 주소·이름 → 지도 위치(카카오 로컬 API). 관리자가 공식 헬스장을 올릴 때만 쓴다.
/// 키는 저장소에 두지 않고 CI 비밀값(KAKAO_REST_KEY)으로 빌드할 때 넣는다. 없으면 이 기능은 숨는다.
library;

import 'dart:convert';

import 'package:http/http.dart' as http;

const _key = String.fromEnvironment('KAKAO_REST_KEY');

bool get kakaoGeocodeReady => _key.isNotEmpty;

class GeoHit {
  GeoHit(this.lat, this.lng, this.label);
  final double lat;
  final double lng;

  /// 찾은 곳 이름·주소(맞는지 확인용).
  final String label;
}

/// '오산로 195 명신빌딩 2층 보스턴피트니스' → '오산로 195'(도로명+번호까지). 못 자르면 그대로.
String roadPart(String address) {
  final m = RegExp(r'^(.*?(?:로|길|대로)\s*\d+(?:-\d+)?)').firstMatch(address.trim());
  return (m?.group(1) ?? address).trim();
}

Future<Map<String, dynamic>?> _get(String path, String query) async {
  final uri = Uri.https('dapi.kakao.com', path, {'query': query, 'size': '1'});
  final r = await http.get(uri, headers: {'Authorization': 'KakaoAK $_key'}).timeout(const Duration(seconds: 10));
  if (r.statusCode != 200) return null;
  final j = jsonDecode(r.body);
  final docs = j is Map ? j['documents'] : null;
  if (docs is List && docs.isNotEmpty && docs.first is Map) return (docs.first as Map).cast<String, dynamic>();
  return null;
}

/// 주소로 먼저(지역+도로명 번호), 못 찾으면 지역+헬스장 이름으로 장소 검색.
Future<GeoHit?> kakaoGeocode({required String region, required String address, required String name}) async {
  if (!kakaoGeocodeReady) return null;
  final tries = <(String, String)>[
    if (address.trim().isNotEmpty) ('/v2/local/search/address.json', '${region.trim()} ${roadPart(address)}'.trim()),
    if (address.trim().isNotEmpty) ('/v2/local/search/address.json', roadPart(address)),
    if (name.trim().isNotEmpty) ('/v2/local/search/keyword.json', '${region.trim()} ${name.trim()}'.trim()),
  ];
  for (final (path, q) in tries) {
    try {
      final d = await _get(path, q);
      if (d == null) continue;
      final lng = double.tryParse('${d['x']}'), lat = double.tryParse('${d['y']}');
      if (lat == null || lng == null) continue;
      final label = '${d['place_name'] ?? ''} ${d['road_address_name'] ?? d['address_name'] ?? ''}'.trim();
      return GeoHit(lat, lng, label);
    } catch (_) {}
  }
  return null;
}
