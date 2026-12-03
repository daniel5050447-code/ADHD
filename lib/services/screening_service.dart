import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/screening.dart';
import 'storage_service.dart';

/// 검사 결과와 맞춤 설정을 저장·조회한다.
/// - 검사 기록: 최상위 `screening_results` (초안 8번, 다시 검사하면 쌓임)
/// - 최신 결과·맞춤 설정: `users/{uid}`의 `screening`, `preferences` (백엔드도 여기서 읽음)
class ScreeningService {
  static final _db = FirebaseFirestore.instance;

  static DocumentReference<Map<String, dynamic>> _user(String uid) => _db.collection('users').doc(uid);

  static Future<bool> hasResult(String uid) async {
    final snap = await _user(uid).get();
    return snap.data()?['screening'] != null;
  }

  static Future<ScreeningResult?> latest(String uid) async {
    final data = (await _user(uid).get()).data()?['screening'] as Map<String, dynamic>?;
    if (data == null) return null;
    return ScreeningResult.fromMap(data, completedAt: (data['completed_at'] as Timestamp?)?.toDate());
  }

  static Future<void> save(String uid, ScreeningResult result) async {
    await _db.collection('screening_results').add({
      'uid': uid,
      ...result.toMap(),
      'created_at': FieldValue.serverTimestamp(),
    });
    await _user(uid).set({
      'screening': {...result.toMap(), 'completed_at': FieldValue.serverTimestamp()},
      // 검사 결과로 맞춤 설정을 새로 정한다(사용자는 설정 화면에서 언제든 바꿀 수 있음).
      'preferences': result.recommendedPrefs.toMap(),
    }, SetOptions(merge: true));
    // 자동 배치가 예전에 고른 분 단위 대신 새 추천 단위를 쓰도록 지운다.
    await StorageService.remove('auto_schedule_last_minute_interval');
  }

  static Future<UserPrefs> loadPrefs(String uid) async =>
      UserPrefs.fromMap((await _user(uid).get()).data()?['preferences'] as Map<String, dynamic>?);

  static Stream<UserPrefs> watchPrefs(String uid) => _user(uid)
      .snapshots()
      .map((s) => UserPrefs.fromMap(s.data()?['preferences'] as Map<String, dynamic>?));

  static Future<void> savePrefs(String uid, UserPrefs prefs) =>
      _user(uid).set({'preferences': prefs.toMap()}, SetOptions(merge: true));
}

/// 화면들이 같은 규칙으로 로그인 아이디를 얻도록 (빈 값이면 guest — 다른 화면과 동일).
Future<String> currentUserId() async {
  final id = await StorageService.getString('user_login_id');
  return (id?.isNotEmpty == true) ? id! : 'guest';
}
