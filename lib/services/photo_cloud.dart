/// 기구 사진 클라우드(Firestore 'equipmentPhotos' 컬렉션): 내가 찍은 사진을 올려 두고,
/// 친구 헬스장을 가져오거나 동기화하면 친구가 찍은 사진을 받아 이 기기에 저장한다.
/// 문서 id: {찍은 사람 uid}_{기구 id}. 사진은 앱에서 1024px·JPEG로 줄여 찍어서 문서 하나(1MB 제한)에 들어간다.
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import 'cloud_sync.dart';

class PhotoCloud {
  PhotoCloud._();
  static const collection = 'equipmentPhotos';

  /// Firestore 문서에 넣을 수 있는 최대 크기(규칙과 같게).
  static const maxBytes = 700000;

  static String? get uid {
    try {
      return FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {
      return null; // 테스트 등 Firebase 초기화 전
    }
  }

  static bool get ready => CloudSync.isConfigured && uid != null;

  /// 이번 실행에서 못 받은 사진(없거나 권한 없음)은 다시 시도하지 않는다.
  static final _missing = <String>{};

  static DocumentReference<Map<String, dynamic>> _doc(String owner, String equipmentId) =>
      FirebaseFirestore.instance.collection(collection).doc('${owner}_$equipmentId');

  /// 내 사진 올리기. 성공하면 true.
  static Future<bool> upload(String equipmentId, Uint8List bytes) async {
    final me = uid;
    if (!ready || me == null || bytes.length >= maxBytes) return false;
    try {
      await _doc(me, equipmentId).set({
        'owner': me,
        'img': Blob(bytes),
        'at': FieldValue.serverTimestamp(),
      }).timeout(const Duration(seconds: 30));
      _missing.remove('${me}_$equipmentId');
      return true;
    } catch (e) {
      debugPrint('photo upload failed: $e');
      return false;
    }
  }

  static Future<void> remove(String equipmentId) async {
    final me = uid;
    if (!ready || me == null) return;
    try {
      await _doc(me, equipmentId).delete().timeout(const Duration(seconds: 15));
    } catch (_) {}
  }

  /// [owner]가 찍은 사진 받기. 없으면 null.
  static Future<Uint8List?> download(String owner, String equipmentId) async {
    final key = '${owner}_$equipmentId';
    if (!ready || _missing.contains(key)) return null;
    try {
      final snap = await _doc(owner, equipmentId).get().timeout(const Duration(seconds: 30));
      final img = snap.data()?['img'];
      if (img is Blob) return img.bytes;
      _missing.add(key);
      return null;
    } catch (_) {
      _missing.add(key);
      return null;
    }
  }
}
