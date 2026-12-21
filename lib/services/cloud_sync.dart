/// Firebase 계정 + Firestore 동기화.
///
/// 구조: 로컬 저장소가 항상 1차(오프라인 동작). 계정에 로그인돼 있으면
/// 저장할 때마다 Firestore `users/{uid}/data/app` 문서에 전체 데이터를 올리고,
/// 앱 시작/로그인 시 클라우드가 더 최신이면 내려받는다.
library;

import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:google_sign_in/google_sign_in.dart';

import '../core/store.dart';
import '../models/models.dart';
import 'chat.dart';
import 'partner.dart';

class CloudException implements Exception {
  CloudException(this.message);
  final String message;
  @override
  String toString() => message;
}

class CloudSync {
  CloudSync._();

  static CloudSync? _instance;
  static bool get isConfigured => _instance != null;
  static CloudSync get instance => _instance!;

  /// 초기화 실패 이유(화면에 표시해 원인 파악용). 성공이면 null.
  static String? initError;

  /// [options]가 null이면 아무것도 하지 않는다(기기 전용 모드).
  static Future<void> init(FirebaseOptions? options) async {
    if (options == null) {
      initError = '이 플랫폼용 Firebase 설정이 없습니다.';
      return;
    }
    try {
      await Firebase.initializeApp(options: options);
      _instance = CloudSync._();
      initError = null;
    } catch (e) {
      _instance = null;
      initError = e.toString();
    }
  }

  FirebaseAuth get _auth => FirebaseAuth.instance;
  FirebaseFirestore get _db => FirebaseFirestore.instance;

  User? get user => _auth.currentUser;
  String? get email => user?.email;
  String? get displayName => user?.displayName;
  bool get signedIn => user != null;
  Stream<User?> get authChanges => _auth.authStateChanges();

  DocumentReference<Map<String, dynamic>> _doc(String uid) =>
      _db.doc('users/$uid/data/app');

  Future<void> signIn(String email, String password) async {
    try {
      await _auth.signInWithEmailAndPassword(email: email.trim(), password: password);
    } on FirebaseAuthException catch (e) {
      throw CloudException(_message(e));
    }
  }

  Future<void> signUp(String email, String password) async {
    try {
      await _auth.createUserWithEmailAndPassword(email: email.trim(), password: password);
    } on FirebaseAuthException catch (e) {
      throw CloudException(_message(e));
    }
  }

  /// 구글(Gmail) 계정으로 로그인.
  /// - 웹: Firebase 팝업.
  /// - 안드로이드: google_sign_in → Firebase 자격증명. Firebase 콘솔에 안드로이드 앱(패키지
  ///   com.doun.fit_routine + 서명 SHA-1)이 등록되고 google-services.json 이 있어야 동작한다.
  Future<void> signInWithGoogle() async {
    try {
      if (kIsWeb) {
        final provider = GoogleAuthProvider()..addScope('email');
        await _auth.signInWithPopup(provider);
        return;
      }
      final gsi = GoogleSignIn.instance;
      await gsi.initialize();
      final account = await gsi.authenticate(scopeHint: const ['email']);
      final idToken = account.authentication.idToken;
      if (idToken == null) throw CloudException('구글 로그인 토큰을 받지 못했습니다.');
      await _auth.signInWithCredential(GoogleAuthProvider.credential(idToken: idToken));
    } on FirebaseAuthException catch (e) {
      throw CloudException(_message(e));
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) throw CloudException('로그인을 취소했습니다.');
      throw CloudException('구글 로그인 실패: ${e.description ?? e.code.name}');
    }
  }

  Future<void> resetPassword(String email) async {
    try {
      await _auth.sendPasswordResetEmail(email: email.trim());
    } on FirebaseAuthException catch (e) {
      throw CloudException(_message(e));
    }
  }

  Future<void> signOut() async {
    await _auth.signOut();
    if (!kIsWeb) {
      try {
        await GoogleSignIn.instance.signOut();
      } catch (_) {}
    }
  }

  /// 클라우드 데이터. 없으면 null.
  Future<(AppData, DateTime)?> pull() async {
    final u = user;
    if (u == null) return null;
    final snap = await _doc(u.uid).get();
    final data = snap.data();
    if (data == null) return null;
    final json = data['json'] as String?;
    if (json == null || json.isEmpty) return null;
    final ts = data['updatedAt'];
    final updatedAt = ts is Timestamp ? ts.toDate() : DateTime.fromMillisecondsSinceEpoch(0);
    return (AppData.fromJson(jsonDecode(json) as Map<String, dynamic>), updatedAt);
  }

  Future<void> push(AppData data) async {
    final u = user;
    if (u == null) return;
    // Firestore 문서 한도(1MB): 넘을 때만 올리는 사본에서 오래된 완료 기록부터 뺀다(이 기기 데이터는 그대로).
    var json = jsonEncode(data.toJson());
    if (json.length > 900000) {
      final copy = AppData.fromJson(jsonDecode(json) as Map<String, dynamic>);
      final old = copy.plans.where((p) => p.isFinished).toList()..sort((a, b) => a.date.compareTo(b.date));
      for (final p in old) {
        copy.plans.remove(p);
        if (copy.plans.length % 20 == 0 && jsonEncode(copy.toJson()).length <= 900000) break;
      }
      json = jsonEncode(copy.toJson());
    }
    await _doc(u.uid).set({
      'json': json,
      'updatedAt': FieldValue.serverTimestamp(),
      'email': u.email,
    });
  }

  // ───────── 백업(세이브 슬롯) ─────────
  // 목록은 users/{uid}/data/backups, 내용은 users/{uid}/data/bk_<id>. (기존 규칙 그대로 본인만 접근)

  DocumentReference<Map<String, dynamic>> _backupIndex(String uid) => _db.doc('users/$uid/data/backups');

  Future<List<BackupInfo>> listBackups() async {
    final u = user;
    if (u == null) return const [];
    final snap = await _backupIndex(u.uid).get().timeout(const Duration(seconds: 12));
    final items = (snap.data()?['items'] as List?) ?? const [];
    return [for (final i in items) BackupInfo.fromJson((i as Map).cast<String, dynamic>())]
      ..sort((a, b) => b.at.compareTo(a.at));
  }

  /// 지금 데이터를 백업 슬롯에 저장. 자동 저장은 [keepAuto]개, 직접 저장은 [keepManual]개까지 남긴다.
  Future<BackupInfo?> saveBackup(AppData data,
      {required String label, bool auto = false, int keepAuto = 10, int keepManual = 10}) async {
    final u = user;
    if (u == null) return null;
    final now = DateTime.now();
    final info = BackupInfo(
      id: '${now.millisecondsSinceEpoch}',
      label: label,
      at: now,
      auto: auto,
      workouts: data.plans.where((p) => p.isFinished).length,
      gyms: data.gyms.length,
    );
    final list = [info, ...await listBackups()];
    final drop = [
      ...list.where((b) => b.auto).skip(keepAuto),
      ...list.where((b) => !b.auto).skip(keepManual),
    ];
    final batch = _db.batch();
    batch.set(_db.doc('users/${u.uid}/data/bk_${info.id}'), {
      'json': jsonEncode(data.toJson()),
      'at': FieldValue.serverTimestamp(),
    });
    for (final b in drop) {
      batch.delete(_db.doc('users/${u.uid}/data/bk_${b.id}'));
    }
    batch.set(_backupIndex(u.uid), {
      'items': [for (final b in list) if (!drop.contains(b)) b.toJson()],
    });
    await batch.commit().timeout(const Duration(seconds: 20));
    return info;
  }

  Future<AppData?> loadBackup(String id) async {
    final u = user;
    if (u == null) return null;
    final snap = await _db.doc('users/${u.uid}/data/bk_$id').get().timeout(const Duration(seconds: 20));
    final json = snap.data()?['json'] as String?;
    if (json == null) return null;
    return AppData.fromJson(jsonDecode(json) as Map<String, dynamic>);
  }

  Future<void> deleteBackup(String id) async {
    final u = user;
    if (u == null) return;
    final list = await listBackups();
    final batch = _db.batch();
    batch.delete(_db.doc('users/${u.uid}/data/bk_$id'));
    batch.set(_backupIndex(u.uid), {'items': [for (final b in list) if (b.id != id) b.toJson()]});
    await batch.commit();
  }

  // ───────── 파트너 ─────────

  static String emailKey(String email) =>
      base64Url.encode(utf8.encode(email.trim().toLowerCase())).replaceAll('=', '');

  /// 공개 프로필을 올리고, 공개 ID(닉네임#1234)와 이메일을 검색표에 등록한다.
  /// 검색표에는 uid·이름·ID만 저장하고 이메일 문자열은 상대에게 노출되지 않는다.
  Future<void> publishPublic(Map<String, dynamic> publicProfile) async {
    final u = user;
    if (u == null) return;
    final handle = publicProfile['handle'] as String? ?? '';
    final batch = _db.batch();
    batch.set(_db.doc('users/${u.uid}/public/profile'), {...publicProfile, 'updatedAt': FieldValue.serverTimestamp()});
    final entry = {'uid': u.uid, 'name': publicProfile['name'], 'handle': handle};
    if (handle.isNotEmpty) {
      batch.set(_db.doc('handles/${normalizeHandle(handle)}'), entry);
    }
    if (u.email != null) {
      batch.set(_db.doc('emails/${emailKey(u.email!)}'), entry);
    }
    await batch.commit();
  }

  /// 공개 ID(닉네임#1234) 또는 이메일로 파트너 찾기. 없으면 null.
  Future<PartnerLink?> lookup(String query) async {
    final q = query.trim();
    if (q.isEmpty) return null;
    final doc = q.contains('@') ? 'emails/${emailKey(q)}' : 'handles/${normalizeHandle(q)}';
    final snap = await _db.doc(doc).get();
    final d = snap.data();
    if (d == null) return null;
    return PartnerLink(uid: d['uid'] as String, name: (d['name'] as String?) ?? '', handle: (d['handle'] as String?) ?? '');
  }

  static final Map<String, (DateTime, Future<PartnerProfile?>)> _partnerCache = {};

  /// 친구 띠처럼 여러 번 그려지는 곳용: 10분 동안은 한 번 받은 공개 프로필을 다시 쓴다.
  Future<PartnerProfile?> fetchPartnerCached(String uid) {
    final hit = _partnerCache[uid];
    if (hit != null && DateTime.now().difference(hit.$1).inMinutes < 10) return hit.$2;
    final f = fetchPartner(uid).catchError((Object _) => null);
    _partnerCache[uid] = (DateTime.now(), f);
    return f;
  }

  Future<PartnerProfile?> fetchPartner(String uid) async {
    // 느린 연결에서 무한정 기다리지 않게 제한(넘으면 TimeoutException).
    final snap = await _db.doc('users/$uid/public/profile').get().timeout(const Duration(seconds: 12));
    final d = snap.data();
    if (d == null) return null;
    return PartnerProfile.fromJson(d);
  }

  /// 친구 공개 프로필을 실시간으로(친구가 운동 중 세트를 체크하면 바로 바뀐다).
  Stream<PartnerProfile?> partnerStream(String uid) => _db
      .doc('users/$uid/public/profile')
      .snapshots()
      .map((s) => s.data() == null ? null : PartnerProfile.fromJson(s.data()!));

  Future<void> _sendInbox(String toUid, Map<String, dynamic> data, String fromName) async {
    final u = user;
    if (u == null) return;
    await _db.collection('users/$toUid/inbox').add({
      ...data,
      'fromUid': u.uid,
      'fromName': fromName,
      'fromHandle': makeHandle(fromName, u.uid),
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> sendJointRoutine({
    required String toUid,
    required DateTime date,
    required String code,
    required String title,
    required String fromName,
  }) =>
      _sendInbox(toUid, {'type': 'joint', 'date': dateKey(date), 'code': code, 'title': title}, fromName);

  Future<void> sendJointAccepted(String toUid, DateTime date, String fromName) =>
      _sendInbox(toUid, {'type': 'jointAccepted', 'date': dateKey(date)}, fromName);

  /// 파트너 루틴에서 운동 바꾸기 제안. 받는 사람 앱에 바로 수락/거절 창이 뜬다.
  /// (예전 버전 앱은 'joint'로 보고 루틴을 그대로 맞추므로 code에 바뀐 루틴 전체를 담는다.)
  Future<void> sendSwapProposal({
    required String toUid,
    required DateTime date,
    required String code,
    required String title,
    required String fromName,
    required String fromEx,
    required String toEx,
  }) =>
      _sendInbox(toUid, {'type': 'joint', 'op': 'swap', 'date': dateKey(date), 'code': code, 'title': title, 'fromEx': fromEx, 'toEx': toEx}, fromName);

  Future<void> sendSwapAnswer(String toUid, DateTime date, String fromName, {required bool accept, required String fromEx, required String toEx}) =>
      _sendInbox(toUid, {'type': 'jointAccepted', 'op': accept ? 'swapYes' : 'swapNo', 'date': dateKey(date), 'fromEx': fromEx, 'toEx': toEx}, fromName);

  /// 파트너 운동일에 컨디션을 입력했다고 알림(상대 앱이 컨디션·무게 표시를 바로 새로 읽는다).
  Future<void> sendConditionPing({required String toUid, required DateTime date, required String code, required String fromName}) =>
      _sendInbox(toUid, {'type': 'joint', 'op': 'cond', 'date': dateKey(date), 'code': code, 'title': '컨디션'}, fromName);

  /// 받은편지함 실시간 감시(문서 수가 바뀔 때마다). 파트너 제안을 바로 띄우는 데 쓴다.
  Stream<int> inboxStream() {
    final u = user;
    if (u == null) return const Stream.empty();
    return _db.collection('users/${u.uid}/inbox').snapshots().map((s) => s.docs.length);
  }

  Future<void> sendPartnerRequest(String toUid, String fromName) =>
      _sendInbox(toUid, {'type': 'partnerRequest'}, fromName);

  Future<void> sendPartnerAnswer(String toUid, String fromName, {required bool accept}) =>
      _sendInbox(toUid, {'type': accept ? 'partnerAccept' : 'partnerDecline'}, fromName);

  // ───────── 파트너 채팅 ─────────

  Stream<List<ChatMessage>> chatStream(String pairId) => _db
      .collection('chats/$pairId/messages')
      .orderBy('at', descending: true)
      .limit(150)
      .snapshots()
      .map((s) => [for (final d in s.docs) ChatMessage.fromJson(d.id, d.data())]);

  /// 친구 목록용: 최근 메시지 몇 개만(안 읽은 수·마지막 메시지 미리보기).
  Stream<List<ChatMessage>> chatLatestStream(String pairId, {int limit = 30}) => _db
      .collection('chats/$pairId/messages')
      .orderBy('at', descending: true)
      .limit(limit)
      .snapshots()
      .map((s) => [for (final d in s.docs) ChatMessage.fromJson(d.id, d.data())]);

  Future<void> sendChat(String pairId, {String text = '', String emoji = '', int burst = 0, String? fromName, String? code}) async {
    final u = user;
    if (u == null) throw StateError('로그인이 필요해요.');
    await _db.collection('chats/$pairId/messages').add({
      'fromUid': u.uid,
      'fromName': fromName ?? (u.displayName ?? ''),
      'text': text,
      'emoji': emoji,
      'burst': burst,
      'code': ?code,
      'at': FieldValue.serverTimestamp(),
    });
  }

  /// 이 채팅방에서 최근에 오간 루틴 공유 메시지(최신순).
  Future<List<ChatMessage>> recentRoutineMessages(String pairId, {int scan = 80}) async {
    final snap = await _db
        .collection('chats/$pairId/messages')
        .orderBy('at', descending: true)
        .limit(scan)
        .get()
        .timeout(const Duration(seconds: 12));
    return [
      for (final d in snap.docs)
        if (d.data()['code'] is String) ChatMessage.fromJson(d.id, d.data()),
    ];
  }

  // ───────── 공식 헬스장(관리자 인증) ─────────

  Future<List<Map<String, dynamic>>> listOfficialGyms() async {
    final snap = await _db.collection('officialGyms').get().timeout(const Duration(seconds: 15));
    return [for (final d in snap.docs) d.data()];
  }

  Future<void> saveOfficialGym(Map<String, dynamic> data) =>
      _db.doc('officialGyms/${data['id']}').set(data).timeout(const Duration(seconds: 20));

  Future<void> deleteOfficialGym(String id) => _db.doc('officialGyms/$id').delete().timeout(const Duration(seconds: 15));

  // ───────── 공유 헬스장(관리자가 대표 데이터를 지정) ─────────

  /// 이름 키 → {owner, ownerName, gymId, name}
  Future<Map<String, Map<String, dynamic>>> listSharedGyms() async {
    final snap = await _db.collection('sharedGyms').get().timeout(const Duration(seconds: 15));
    return {for (final d in snap.docs) d.id: d.data()};
  }

  Future<void> setSharedGym(String key, Map<String, dynamic> data) =>
      _db.doc('sharedGyms/$key').set({...data, 'updatedAt': FieldValue.serverTimestamp()});

  Future<Map<String, dynamic>?> getSharedGym(String key) async {
    final d = await _db.doc('sharedGyms/$key').get().timeout(const Duration(seconds: 10));
    return d.data();
  }

  Future<List<InboxItem>> readInbox() async {
    final u = user;
    if (u == null) return const [];
    final snap = await _db.collection('users/${u.uid}/inbox').get();
    final out = <InboxItem>[];
    for (final doc in snap.docs) {
      final d = doc.data();
      try {
        final type = InboxType.values.firstWhere((t) => t.name == d['type'], orElse: () => InboxType.joint);
        out.add(InboxItem(
          id: doc.id,
          type: type,
          fromUid: d['fromUid'] as String,
          fromName: (d['fromName'] as String?) ?? '파트너',
          fromHandle: (d['fromHandle'] as String?) ?? '',
          date: d['date'] == null ? null : parseDateKey(d['date'] as String),
          code: d['code'] as String?,
          title: (d['title'] as String?) ?? '',
          op: d['op'] as String?,
          fromEx: d['fromEx'] as String?,
          toEx: d['toEx'] as String?,
        ));
      } catch (_) {}
    }
    out.sort((a, b) => (a.date ?? DateTime(2000)).compareTo(b.date ?? DateTime(2000)));
    return out;
  }

  Future<void> deleteInbox(String id) async {
    final u = user;
    if (u == null) return;
    await _db.doc('users/${u.uid}/inbox/$id').delete();
  }

  static String _message(FirebaseAuthException e) => switch (e.code) {
        'invalid-email' => '이메일 형식이 올바르지 않습니다.',
        'user-not-found' || 'wrong-password' || 'invalid-credential' => '이메일 또는 비밀번호가 틀렸습니다.',
        'email-already-in-use' => '이미 가입된 이메일입니다. 로그인하세요.',
        'weak-password' => '비밀번호는 6자 이상이어야 합니다.',
        'too-many-requests' => '시도가 너무 많습니다. 잠시 후 다시 하세요.',
        'network-request-failed' => '네트워크 연결을 확인하세요.',
        _ => '오류: ${e.message ?? e.code}',
      };
}

/// 저장 요청을 1초 모았다가 한 번만 올리는 디바운서.
class Debouncer {
  Debouncer(this.delay);
  final Duration delay;
  Timer? _t;
  void call(void Function() f) {
    _t?.cancel();
    _t = Timer(delay, f);
  }

  void cancel() => _t?.cancel();
}


/// 백업 슬롯 하나의 요약.
class BackupInfo {
  BackupInfo({required this.id, required this.label, required this.at, this.auto = false, this.workouts = 0, this.gyms = 0});

  final String id;
  final String label;
  final DateTime at;
  final bool auto;

  /// 저장 당시 완료한 운동일 수 / 헬스장 수.
  final int workouts;
  final int gyms;

  Map<String, dynamic> toJson() =>
      {'id': id, 'label': label, 'at': at.toIso8601String(), 'auto': auto, 'workouts': workouts, 'gyms': gyms};

  factory BackupInfo.fromJson(Map<String, dynamic> j) => BackupInfo(
        id: j['id'] as String,
        label: (j['label'] as String?) ?? '',
        at: DateTime.tryParse(j['at'] as String? ?? '') ?? DateTime.fromMillisecondsSinceEpoch(0),
        auto: (j['auto'] as bool?) ?? false,
        workouts: (j['workouts'] as num?)?.toInt() ?? 0,
        gyms: (j['gyms'] as num?)?.toInt() ?? 0,
      );

  @override
  bool operator ==(Object other) => other is BackupInfo && other.id == id;
  @override
  int get hashCode => id.hashCode;
}
