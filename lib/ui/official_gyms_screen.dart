import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/models.dart';
import '../models/official_gym.dart';
import '../services/kakao_geocode.dart';
import '../state/app_state.dart';

const _seoul = LatLng(37.5665, 126.9780);

/// OpenStreetMap 타일(무료, 출처 표시 필수).
TileLayer osmTiles() => TileLayer(
      urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
      userAgentPackageName: 'com.doun.fit_routine',
    );

Widget osmCredit() => const RichAttributionWidget(
      attributions: [TextSourceAttribution('OpenStreetMap contributors')],
    );

/// 현재 위치(권한 거절·실패면 null).
Future<LatLng?> currentLatLng() async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) return null;
    var p = await Geolocator.checkPermission();
    if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
    if (p == LocationPermission.denied || p == LocationPermission.deniedForever) return null;
    final pos = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.medium))
        .timeout(const Duration(seconds: 15));
    return LatLng(pos.latitude, pos.longitude);
  } catch (_) {
    return null;
  }
}

/// 지도 앱 링크: 네이버·카카오는 이름+주소 검색(정확한 가게가 뜸), 위치만 있으면 좌표로.
Uri naverMapUri(OfficialGym o) => Uri.parse('https://map.naver.com/p/search/${Uri.encodeComponent(_placeQuery(o))}');
Uri kakaoMapUri(OfficialGym o) => o.hasLocation
    ? Uri.parse('https://map.kakao.com/link/map/${Uri.encodeComponent(o.name)},${o.lat},${o.lng}')
    : Uri.parse('https://map.kakao.com/link/search/${Uri.encodeComponent(_placeQuery(o))}');
Uri googleMapUri(OfficialGym o) => Uri.parse(o.hasLocation
    ? 'https://www.google.com/maps/search/?api=1&query=${o.lat},${o.lng}'
    : 'https://www.google.com/maps/search/?api=1&query=${Uri.encodeQueryComponent(_placeQuery(o))}');
String _placeQuery(OfficialGym o) => [o.region, o.name].where((s) => s.isNotEmpty).join(' ');

String _km(double d) => d < 1 ? '${(d * 1000).round()}m' : '${d.toStringAsFixed(d < 10 ? 1 : 0)}km';
String _ymd(DateTime d) => '${d.year}.${d.month}.${d.day}';

/// 공식(관리자 인증) 헬스장 찾기: 목록·지도, 골라서 내 헬스장으로 추가하고 바로 루틴 짜기.
class OfficialGymsScreen extends StatefulWidget {
  const OfficialGymsScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const OfficialGymsScreen()));

  @override
  State<OfficialGymsScreen> createState() => _OfficialGymsScreenState();
}

class _OfficialGymsScreenState extends State<OfficialGymsScreen> {
  var _query = '';
  var _map = false;
  LatLng? _me;
  var _locating = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => context.read<AppState>().loadOfficialGyms(force: true));
  }

  Future<void> _locate() async {
    setState(() => _locating = true);
    final p = await currentLatLng();
    if (!mounted) return;
    setState(() {
      _locating = false;
      _me = p;
    });
    if (p == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('위치를 못 가져왔어요. 위치 권한을 켜 주세요.')));
    }
  }

  double? _dist(OfficialGym o) => _me == null || !o.hasLocation ? null : OfficialGym.distanceKm(_me!.latitude, _me!.longitude, o.lat!, o.lng!);

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final q = _query.toLowerCase().replaceAll(' ', '');
    final list = state.officialGyms
        .where((o) => q.isEmpty || '${o.name}${o.region}${o.address}'.toLowerCase().replaceAll(' ', '').contains(q))
        .toList();
    if (_me != null) {
      list.sort((a, b) => (_dist(a) ?? 1e9).compareTo(_dist(b) ?? 1e9));
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('공식 헬스장 찾기'),
        actions: [
          IconButton(
            tooltip: '내 주변',
            onPressed: _locating ? null : _locate,
            icon: _locating ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.my_location),
          ),
        ],
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Row(children: [
            Expanded(
              child: TextField(
                decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: '헬스장 이름·지역 (예: 역삼, 보스턴)', isDense: true),
                onChanged: (v) => setState(() => _query = v.trim()),
              ),
            ),
            const SizedBox(width: 8),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, icon: Icon(Icons.list)),
                ButtonSegment(value: true, icon: Icon(Icons.map_outlined)),
              ],
              selected: {_map},
              showSelectedIcon: false,
              onSelectionChanged: (s) => setState(() => _map = s.first),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text('✅ 관리자가 직접 확인한 헬스장과 기구 목록이에요. 고르면 그 기구로 바로 루틴을 짜요.',
              style: text.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
        ),
        const SizedBox(height: 6),
        Expanded(
          child: state.officialGyms.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      !state.cloudSignedIn
                          ? '로그인하면 공식 헬스장을 볼 수 있어요.'
                          : state.officialError != null
                              ? '목록을 못 불러왔어요. 잠시 뒤 다시 열어 주세요.'
                              : '아직 등록된 공식 헬스장이 없어요.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : _map
                  ? _OfficialMap(gyms: list, me: _me, onTap: (o) => showOfficialGymSheet(context, o))
                  : ListView(children: [
                      for (final o in list)
                        ListTile(
                          leading: CircleAvatar(backgroundColor: cs.primaryContainer, child: const Text('✅')),
                          title: Text(o.name),
                          subtitle: Text(
                            [if (o.region.isNotEmpty) o.region, '기구 ${o.equipment.length}개', if (_dist(o) != null) _km(_dist(o)!)].join(' · '),
                          ),
                          trailing: state.gyms.any((g) => g.officialId == o.id)
                              ? Chip(label: const Text('내 헬스장'), visualDensity: VisualDensity.compact, backgroundColor: cs.secondaryContainer)
                              : const Icon(Icons.chevron_right),
                          onTap: () => showOfficialGymSheet(context, o),
                        ),
                    ]),
        ),
      ]),
    );
  }
}

class _OfficialMap extends StatelessWidget {
  const _OfficialMap({required this.gyms, required this.me, required this.onTap});
  final List<OfficialGym> gyms;
  final LatLng? me;
  final void Function(OfficialGym) onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final located = gyms.where((o) => o.hasLocation).toList();
    final center = me ?? (located.isEmpty ? _seoul : LatLng(located.first.lat!, located.first.lng!));
    return FlutterMap(
      options: MapOptions(initialCenter: center, initialZoom: me != null ? 13 : 11),
      children: [
        osmTiles(),
        MarkerLayer(markers: [
          if (me != null)
            Marker(point: me!, width: 22, height: 22, child: Icon(Icons.my_location, color: cs.tertiary, size: 22)),
          for (final o in located)
            Marker(
              point: LatLng(o.lat!, o.lng!),
              width: 140,
              height: 56,
              alignment: Alignment.topCenter,
              child: GestureDetector(
                onTap: () => onTap(o),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(color: cs.surface, borderRadius: BorderRadius.circular(8), boxShadow: const [BoxShadow(blurRadius: 3, color: Colors.black26)]),
                    child: Text(o.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
                  ),
                  Icon(Icons.location_on, color: cs.primary, size: 30),
                ]),
              ),
            ),
        ]),
        osmCredit(),
      ],
    );
  }
}

/// 공식 헬스장 상세: 주소·인증일·기구, 내 헬스장으로 추가 / 추가하고 오늘 여기서 운동.
Future<void> showOfficialGymSheet(BuildContext context, OfficialGym o) {
  return showModalBottomSheet(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (c) {
      final state = c.watch<AppState>();
      final cs = Theme.of(c).colorScheme;
      final text = Theme.of(c).textTheme;
      final mine = state.gyms.where((g) => g.officialId == o.id).firstOrNull;
      final today = state.planOn(state.today);
      final canToday = today != null && !today.isRest && !today.skipped && !today.isFinished;
      final byType = <String, int>{};
      for (final e in o.equipment) {
        final k = e.displayName;
        byType[k] = (byType[k] ?? 0) + 1;
      }
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('✅ ${o.name}', style: text.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
            if (o.region.isNotEmpty || o.address.isNotEmpty)
              Text([o.region, o.address].where((s) => s.isNotEmpty).join(' · '), style: text.bodyMedium),
            Text(
              '기구 ${o.equipment.length}개${o.verifiedAt != null ? ' · ${_ymd(o.verifiedAt!)} 관리자 확인' : ''}',
              style: text.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 160),
              child: SingleChildScrollView(
                child: Wrap(spacing: 6, runSpacing: 4, children: [
                  for (final e in byType.entries)
                    Chip(label: Text(e.value > 1 ? '${e.key} ×${e.value}' : e.key), visualDensity: VisualDensity.compact),
                ]),
              ),
            ),
            Wrap(spacing: 4, children: [
              for (final (label, uri) in [('네이버 지도', naverMapUri(o)), ('카카오맵', kakaoMapUri(o)), ('구글 지도', googleMapUri(o))])
                TextButton.icon(
                  icon: const Icon(Icons.map_outlined, size: 18),
                  label: Text(label),
                  onPressed: () => launchUrl(uri, mode: LaunchMode.externalApplication),
                ),
            ]),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 6, children: [
              if (canToday)
                FilledButton.icon(
                  icon: const Icon(Icons.bolt),
                  label: Text(mine == null ? '추가하고 오늘 여기서 운동' : '오늘 여기서 운동'),
                  onPressed: () async {
                    final g = await state.addOfficialGym(o);
                    final p = state.planOn(state.today);
                    if (p != null) await state.pickDayGym(p, g.id);
                    if (c.mounted) Navigator.pop(c);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${o.name} 기구로 오늘 루틴을 짰어요.')));
                    }
                  },
                ),
              if (mine == null)
                OutlinedButton.icon(
                  icon: const Icon(Icons.add),
                  label: const Text('내 헬스장에 추가'),
                  onPressed: () async {
                    await state.addOfficialGym(o);
                    if (c.mounted) Navigator.pop(c);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${o.name}을(를) 내 헬스장에 추가했어요.')));
                    }
                  },
                )
              else
                Text('이미 내 헬스장에 있어요', style: text.bodySmall?.copyWith(color: cs.primary)),
            ]),
          ]),
        ),
      );
    },
  );
}

/// 관리자: 지금 헬스장을 공식 헬스장으로 등록·갱신(이름·지역·주소·지도 위치).
Future<void> publishOfficialDialog(BuildContext context, Gym gym) async {
  final state = context.read<AppState>();
  final o = state.officialOf(gym) ?? state.officialGyms.where((x) => Gym.nameKey(x.name) == Gym.nameKey(gym.name)).firstOrNull;
  final name = TextEditingController(text: o?.name ?? gym.name);
  final region = TextEditingController(text: o?.region ?? '');
  final address = TextEditingController(text: o?.address ?? '');
  LatLng? pin = o != null && o.hasLocation ? LatLng(o.lat!, o.lng!) : null;
  final mapCtrl = MapController();
  var finding = false;
  String? found;
  final ok = await showDialog<String>(
    context: context,
    builder: (c) => StatefulBuilder(builder: (c, setState) {
      final cs = Theme.of(c).colorScheme;
      return AlertDialog(
        title: Text(o == null ? '공식 헬스장으로 등록' : '공식 헬스장 갱신'),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('지금 기구 ${gym.equipment.length}개를 확인된 목록으로 올려요. 이 헬스장을 가진 사람들에게 업데이트 알림이 가요.',
                  style: Theme.of(c).textTheme.bodySmall),
              TextField(controller: name, decoration: const InputDecoration(labelText: '헬스장 이름')),
              TextField(controller: region, decoration: const InputDecoration(labelText: '지역 (예: 서울 강남구 역삼동)')),
              TextField(controller: address, decoration: const InputDecoration(labelText: '주소 (예: 오산로 195 명신빌딩 2층)')),
              if (kakaoGeocodeReady)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    icon: finding
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.travel_explore, size: 18),
                    label: const Text('주소로 지도 위치 찾기 (카카오)'),
                    onPressed: finding
                        ? null
                        : () async {
                            setState(() => finding = true);
                            final hit = await kakaoGeocode(region: region.text, address: address.text, name: name.text);
                            setState(() {
                              finding = false;
                              found = hit == null ? '못 찾았어요. 지도를 눌러 직접 찍어 주세요.' : '찾음: ${hit.label} · 틀리면 지도를 눌러 고쳐요';
                              if (hit != null) pin = LatLng(hit.lat, hit.lng);
                            });
                            if (hit != null) mapCtrl.move(LatLng(hit.lat, hit.lng), 17);
                          },
                  ),
                ),
              if (found != null) Text(found!, style: Theme.of(c).textTheme.bodySmall),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: Text(pin == null ? '헬스장에 있으면 [지금 위치], 아니면 지도를 눌러 찍어요' : '위치 ${pin!.latitude.toStringAsFixed(5)}, ${pin!.longitude.toStringAsFixed(5)}')),
                TextButton.icon(
                  icon: const Icon(Icons.my_location, size: 18),
                  label: const Text('지금 위치'),
                  onPressed: () async {
                    final p = await currentLatLng();
                    if (p == null) return;
                    setState(() => pin = p);
                    mapCtrl.move(p, 16);
                  },
                ),
              ]),
              SizedBox(
                height: 220,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: FlutterMap(
                    mapController: mapCtrl,
                    options: MapOptions(
                      initialCenter: pin ?? _seoul,
                      initialZoom: pin == null ? 11 : 16,
                      onTap: (_, p) => setState(() => pin = p),
                    ),
                    children: [
                      osmTiles(),
                      if (pin != null)
                        MarkerLayer(markers: [
                          Marker(point: pin!, width: 36, height: 36, alignment: Alignment.topCenter, child: Icon(Icons.location_on, color: cs.primary, size: 36)),
                        ]),
                      osmCredit(),
                    ],
                  ),
                ),
              ),
            ]),
          ),
        ),
        actions: [
          if (o != null) TextButton(onPressed: () => Navigator.pop(c, 'remove'), child: Text('공식 해제', style: TextStyle(color: cs.error))),
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('취소')),
          FilledButton(onPressed: () => Navigator.pop(c, 'save'), child: const Text('인증해서 올리기')),
        ],
      );
    }),
  );
  if (!context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  if (ok == 'remove') {
    await state.unpublishOfficialGym(gym);
    messenger.showSnackBar(const SnackBar(content: Text('공식 헬스장에서 내렸어요.')));
  } else if (ok == 'save') {
    // 위치를 안 찍었으면 주소로 한 번 찾아 본다.
    if (pin == null && kakaoGeocodeReady) {
      final hit = await kakaoGeocode(region: region.text, address: address.text, name: name.text);
      if (hit != null) pin = LatLng(hit.lat, hit.lng);
    }
    final err = await state.publishOfficialGym(
      gym,
      name: name.text.trim().isEmpty ? gym.name : name.text.trim(),
      region: region.text.trim(),
      address: address.text.trim(),
      lat: pin?.latitude,
      lng: pin?.longitude,
    );
    messenger.showSnackBar(SnackBar(content: Text(err ?? '✅ 공식 헬스장으로 올렸어요.')));
  }
}

/// 헬스장 화면 위: 공식 인증 표시 / 공식 데이터 업데이트 알림.
class OfficialGymBanner extends StatelessWidget {
  const OfficialGymBanner({super.key, required this.gym});
  final Gym gym;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final o = state.officialOf(gym);
    if (o == null) return const SizedBox.shrink();
    final upd = state.officialUpdateFor(gym);
    if (upd != null) {
      return Card(
        margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        color: cs.tertiaryContainer,
        child: ListTile(
          leading: const Text('✅', style: TextStyle(fontSize: 20)),
          title: const Text('공식 기구 목록이 업데이트됐어요'),
          subtitle: const Text('맞추면 관리자가 확인한 목록으로 바뀌어요(지금 상태는 백업).'),
          trailing: FilledButton.tonal(onPressed: () => state.applyOfficialUpdate(gym), child: const Text('맞추기')),
        ),
      );
    }
    final verified = state.isVerifiedGym(gym);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Row(children: [
        Text(verified ? '✅ 공식 인증 헬스장' : '공식 헬스장에서 가져옴 · 기구를 고쳐서 인증과 달라요',
            style: text.labelLarge?.copyWith(color: verified ? cs.primary : cs.onSurfaceVariant)),
        if (o.region.isNotEmpty) Text('  ·  ${o.region}', style: text.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
      ]),
    );
  }
}
