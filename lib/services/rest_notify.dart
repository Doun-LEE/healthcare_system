import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// 휴식 타이머 알림(안드로이드 앱만). 앱을 나가 있는 동안 알림창에 남은 시간을 보여 주고,
/// 끝나는 시각에 '휴식 끝' 알림을 울린다. 앱으로 돌아오면 둘 다 치운다(앱 안에서는 화면 막대·띵 소리로).
class RestNotify {
  RestNotify._();

  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;
  static bool _asked = false;
  static const _countdownId = 7101;
  static const _doneId = 7102;

  static bool get supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  static Future<bool> _init() async {
    if (!supported) return false;
    if (_ready) return true;
    tzdata.initializeTimeZones();
    await _plugin.initialize(settings: const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')));
    _ready = true;
    return true;
  }

  /// 타이머를 처음 켤 때 한 번: 알림 권한(안드로이드 13+).
  static Future<void> askPermission() async {
    if (_asked) return;
    _asked = true;
    try {
      if (!await _init()) return;
      await _android?.requestNotificationsPermission();
    } catch (e) {
      debugPrint('rest notify permission: $e');
    }
  }

  /// 앱을 나갈 때: 남은 시간 알림 + 끝나는 시각 알림 예약.
  static Future<void> away(DateTime endsAt) async {
    try {
      if (!await _init()) return;
      final left = endsAt.difference(DateTime.now());
      if (left.inSeconds < 1) return;
      await _plugin.show(
        id: _countdownId,
        title: '휴식 중',
        body: '끝나면 알려 드릴게요',
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            'rest_timer',
            '휴식 타이머',
            channelDescription: '세트 사이 휴식 남은 시간',
            importance: Importance.low,
            priority: Priority.low,
            ongoing: true,
            onlyAlertOnce: true,
            silent: true,
            showWhen: true,
            when: endsAt.millisecondsSinceEpoch,
            usesChronometer: true,
            chronometerCountDown: true,
            timeoutAfter: max(1000, left.inMilliseconds),
            category: AndroidNotificationCategory.stopwatch,
          ),
        ),
      );
      final exact = await _android?.canScheduleExactNotifications() ?? false;
      await _plugin.zonedSchedule(
        id: _doneId,
        title: '휴식 끝!',
        body: '다음 세트 시작하세요 💪',
        scheduledDate: tz.TZDateTime.from(endsAt.toUtc(), tz.UTC),
        androidScheduleMode: exact ? AndroidScheduleMode.exactAllowWhileIdle : AndroidScheduleMode.inexactAllowWhileIdle,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'rest_done',
            '휴식 끝 알림',
            channelDescription: '휴식이 끝나면 울리는 알림',
            importance: Importance.high,
            priority: Priority.high,
            category: AndroidNotificationCategory.alarm,
            timeoutAfter: 120000,
          ),
        ),
      );
    } catch (e) {
      debugPrint('rest notify: $e');
    }
  }

  /// 앱으로 돌아왔거나 타이머를 껐을 때.
  static Future<void> clear({bool keepDone = false}) async {
    if (!_ready) return;
    try {
      await _plugin.cancel(id: _countdownId);
      if (!keepDone) await _plugin.cancel(id: _doneId);
    } catch (e) {
      debugPrint('rest notify clear: $e');
    }
  }
}
