import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'storage_service.dart';

/// 할 일 알림과 집중 타이머 종료 알림을 예약합니다.
/// 지원하지 않는 플랫폼(웹 등)이나 초기화 실패 시에는 아무 일도 하지 않습니다.
class NotificationService {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  static const _timerId = 1;
  static const _morningBaseId = 900000; // 아침 요약: 오늘·내일·모레 3개
  static const _taskIdBase = 1000000; // 시각이 정해진 할 일
  static const _morningHour = 9;
  static const _lookAheadDays = 14;

  static List<QueryDocumentSnapshot<Map<String, dynamic>>> _lastDocs = [];
  static Timer? _syncDebounce;
  // 알림을 끄거나 로그아웃하면 값이 바뀐다. 진행 중이던 동기화는 이걸 보고 멈춘다.
  static int _generation = 0;
  static Future<void>? _inFlight;
  static String? _activeUser;

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'jibjung_reminders',
      '할 일 알림',
      channelDescription: '할 일 시각, 아침 요약, 집중 타이머 종료 알림',
      importance: Importance.high,
      priority: Priority.high,
    ),
    iOS: DarwinNotificationDetails(),
    macOS: DarwinNotificationDetails(),
  );

  static Future<void> init() async {
    if (kIsWeb || defaultTargetPlatform == TargetPlatform.linux) return;
    try {
      tzdata.initializeTimeZones();
      try {
        final info = await FlutterTimezone.getLocalTimezone();
        tz.setLocalLocation(tz.getLocation(info.identifier));
      } catch (_) {
        tz.setLocalLocation(tz.getLocation('Asia/Seoul'));
      }
      _ready = await _plugin.initialize(
            settings: const InitializationSettings(
              android: AndroidInitializationSettings('@mipmap/ic_launcher'),
              iOS: DarwinInitializationSettings(),
              macOS: DarwinInitializationSettings(),
              windows: WindowsInitializationSettings(
                appName: '집중합시다',
                appUserModelId: 'com.example.jibjunghapsida',
                guid: '5ba381fc-e7fb-4a12-9635-8f4258dac461',
              ),
            ),
          ) ??
          false;
    } catch (e) {
      debugPrint('[Notification] 초기화 실패: $e');
      _ready = false;
    }
  }

  static Future<bool> isEnabled() async =>
      await StorageService.getBool('notifications_enabled') ?? true;

  static Future<void> requestPermission() async {
    if (!_ready) return;
    try {
      await _plugin
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
      await _plugin
          .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin>()
          ?.requestPermissions(alert: true, badge: true, sound: true);
    } catch (e) {
      debugPrint('[Notification] 권한 요청 실패: $e');
    }
  }

  static Future<void> setEnabled(bool enabled) async {
    await StorageService.saveBool('notifications_enabled', enabled);
    if (!_ready) return;
    if (enabled) {
      await requestPermission();
      await _syncNow();
    } else {
      await _stopAndCancelAll();
    }
  }

  /// 로그아웃 시: 그 계정의 할 일 기록과 예약된 알림을 모두 지운다.
  static Future<void> clearForLogout() async {
    _activeUser = null;
    _lastDocs = [];
    if (!_ready) return;
    await _stopAndCancelAll();
  }

  static Future<void> _stopAndCancelAll() async {
    _syncDebounce?.cancel();
    _generation++;
    // 이미 진행 중인 동기화가 끝나기를 기다린 뒤 지워야, 그 동기화가 뒤늦게 건 알림까지 지워진다.
    try {
      await _inFlight;
    } catch (_) {}
    try {
      await _plugin.cancelAll();
    } catch (e) {
      debugPrint('[Notification] 알림 전체 취소 실패: $e');
    }
  }

  /// 로그인한 화면이 뜰 때 부른다. 이 사용자의 할 일 변경만 알림에 반영된다.
  static void startFor(String userId) => _activeUser = userId;

  /// 할 일 목록이 바뀔 때마다 부른다. 연달아 바뀌면 마지막 것만 반영한다.
  static void syncTasks(
      String userId, List<QueryDocumentSnapshot<Map<String, dynamic>>> docs) {
    // 로그아웃 직후 화면이 닫히기 전에 도착한 이전 계정의 변경은 무시한다.
    if (userId != _activeUser) return;
    _lastDocs = docs;
    _syncDebounce?.cancel();
    _syncDebounce = Timer(const Duration(seconds: 2), _syncNow);
  }

  static Future<void> _syncNow() {
    final run = _sync(_generation);
    _inFlight = run;
    return run;
  }

  static Future<void> _sync(int generation) async {
    if (!_ready) return;
    bool stale() => generation != _generation;
    try {
      // 이전에 예약한 할 일·아침 알림만 지우고 다시 건다(진행 중인 타이머 알림은 그대로).
      for (final p in await _plugin.pendingNotificationRequests()) {
        if (p.id >= _morningBaseId) await _plugin.cancel(id: p.id);
      }
      if (stale() || !await isEnabled()) return;

      final now = tz.TZDateTime.now(tz.local);
      final today = DateTime(now.year, now.month, now.day);
      final countsByDay = <DateTime, int>{};

      for (final doc in _lastDocs) {
        final d = doc.data();
        if (d['is_completed'] == true) continue;
        final dateTs = (d['date'] as Timestamp?) ?? (d['created_at'] as Timestamp?);
        if (dateTs == null) continue;
        final date = dateTs.toDate();
        final day = DateTime(date.year, date.month, date.day);
        if (d['parent_id'] == null) {
          countsByDay[day] = (countsByDay[day] ?? 0) + 1;
        }

        final at = _parseTime(day, d['time'] as String?);
        if (at == null) continue;
        final when = tz.TZDateTime.from(at, tz.local);
        if (!when.isAfter(now) || when.difference(now).inDays > _lookAheadDays) continue;
        if (stale()) return;
        await _schedule(
          id: _taskIdBase + (doc.id.hashCode & 0x3FFFFFF),
          when: when,
          title: '할 일 시간이에요',
          body: "'${d['title'] ?? '할 일'}' 시작해볼까요?",
        );
      }

      // Windows는 반복 알림을 지원하지 않아서, 매일 반복 대신 앞으로 3일치 아침 알림을 걸어둔다.
      // 할 일이 바뀔 때마다 다시 계산하므로 개수도 항상 최신이다.
      for (var i = 0; i < 3; i++) {
        final day = today.add(Duration(days: i));
        final count = countsByDay[day] ?? 0;
        if (count == 0) continue;
        final when = tz.TZDateTime.from(
            DateTime(day.year, day.month, day.day, _morningHour), tz.local);
        if (!when.isAfter(now)) continue;
        if (stale()) return;
        await _schedule(
          id: _morningBaseId + i,
          when: when,
          title: '좋은 아침이에요 ☀️',
          body: '오늘 할 일 $count개가 기다리고 있어요. 하나씩 해봐요!',
        );
      }
    } catch (e) {
      debugPrint('[Notification] 할 일 알림 동기화 실패: $e');
    }
  }

  static DateTime? _parseTime(DateTime day, String? time) {
    if (time == null) return null;
    final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(time.trim());
    if (m == null) return null;
    final h = int.parse(m.group(1)!), min = int.parse(m.group(2)!);
    if (h > 23 || min > 59) return null;
    return DateTime(day.year, day.month, day.day, h, min);
  }

  static Future<void> _schedule({
    required int id,
    required tz.TZDateTime when,
    required String title,
    required String body,
  }) =>
      _plugin.zonedSchedule(
        id: id,
        scheduledDate: when,
        notificationDetails: _details,
        // 정확한 시각 알림은 안드로이드에서 별도 권한이 필요해서, 몇 분 늦을 수 있는 방식을 쓴다.
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        title: title,
        body: body,
      );

  static Future<void> scheduleTimerEnd(DateTime endAt, String taskTitle) async {
    if (!_ready || !await isEnabled()) return;
    try {
      await _plugin.cancel(id: _timerId);
      final when = tz.TZDateTime.from(endAt, tz.local);
      if (!when.isAfter(tz.TZDateTime.now(tz.local))) return;
      await _schedule(
        id: _timerId,
        when: when,
        title: '집중 시간 끝! 🎉',
        body: "'$taskTitle' 잘 해냈어요. 완료 체크하러 가볼까요?",
      );
    } catch (e) {
      debugPrint('[Notification] 타이머 알림 예약 실패: $e');
    }
  }

  static Future<void> cancelTimerEnd() async {
    if (!_ready) return;
    try {
      await _plugin.cancel(id: _timerId);
    } catch (_) {}
  }
}
