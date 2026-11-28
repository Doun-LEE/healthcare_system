/// 관리자가 인증한 공식 헬스장: 지역·주소·지도 위치와 확인된 기구 목록.
/// 누구나 '공식 헬스장 찾기'에서 골라 내 헬스장으로 추가하면 그 기구로 바로 루틴을 짠다.
library;

import 'dart:math';

import 'models.dart';

class OfficialGym {
  OfficialGym({
    required this.id,
    required this.name,
    this.region = '',
    this.address = '',
    this.lat,
    this.lng,
    List<GymEquipment>? equipment,
    this.verifiedAt,
    this.updatedAt,
  }) : equipment = equipment ?? [];

  final String id;
  String name;

  /// 시·구·동 (예: 서울 강남구 역삼동)
  String region;
  String address;
  double? lat;
  double? lng;
  final List<GymEquipment> equipment;

  /// 관리자가 기구 목록을 확인한 날.
  DateTime? verifiedAt;

  /// 공식 데이터가 마지막으로 바뀐 시각(내 헬스장이 이보다 옛날이면 업데이트 알림).
  DateTime? updatedAt;

  bool get hasLocation => lat != null && lng != null;

  String get equipSignature => equipmentSignature(equipment);

  /// 두 지점 사이 거리(km).
  static double distanceKm(double lat1, double lng1, double lat2, double lng2) {
    const r = 6371.0;
    double rad(double d) => d * pi / 180;
    final dLat = rad(lat2 - lat1), dLng = rad(lng2 - lng1);
    final a = sin(dLat / 2) * sin(dLat / 2) + cos(rad(lat1)) * cos(rad(lat2)) * sin(dLng / 2) * sin(dLng / 2);
    return 2 * r * asin(sqrt(a));
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'region': region,
        'address': address,
        if (lat != null) 'lat': lat,
        if (lng != null) 'lng': lng,
        'equipment': [
          for (final e in equipment) e.toJson()..remove('hasPhoto'),
        ],
        if (verifiedAt != null) 'verifiedAt': verifiedAt!.toIso8601String(),
        if (updatedAt != null) 'updatedAt': updatedAt!.toIso8601String(),
      };

  factory OfficialGym.fromJson(Map<String, dynamic> j) => OfficialGym(
        id: j['id'] as String,
        name: (j['name'] as String?) ?? '헬스장',
        region: (j['region'] as String?) ?? '',
        address: (j['address'] as String?) ?? '',
        lat: (j['lat'] as num?)?.toDouble(),
        lng: (j['lng'] as num?)?.toDouble(),
        equipment: [
          for (final e in (j['equipment'] as List?) ?? const [])
            if (e is Map)
              () {
                try {
                  return GymEquipment.fromJson(e.cast<String, dynamic>());
                } catch (_) {
                  return null;
                }
              }(),
        ].whereType<GymEquipment>().toList(),
        verifiedAt: j['verifiedAt'] == null ? null : DateTime.tryParse(j['verifiedAt'] as String),
        updatedAt: j['updatedAt'] == null ? null : DateTime.tryParse(j['updatedAt'] as String),
      );
}
