import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Wraps [FlutterLocalNotificationsPlugin] for foreground/in-app OS alerts.
class LocalNotificationsService {
  static final LocalNotificationsService _instance =
      LocalNotificationsService._();
  factory LocalNotificationsService() => _instance;
  LocalNotificationsService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;
  bool _initializing = false;
  String? _pendingPayload;
  void Function(String payload)? _onNotificationTap;

  set onNotificationTap(void Function(String payload)? cb) {
    _onNotificationTap = cb;
    final pending = _pendingPayload;
    if (cb != null && pending != null && pending.isNotEmpty) {
      _pendingPayload = null;
      cb(pending);
    }
  }

  static const _channelId = 'aris_alerts';
  static const _channelName = 'ARIS Notifications';
  static const _channelDesc =
      'Updates on AR/DTR submissions, payroll, cutoff reminders, and attendance.';

  Future<void> ensureInitialized() async {
    if (_initialized || _initializing || kIsWeb) return;
    _initializing = true;
    try {
      const androidSettings = AndroidInitializationSettings(
        '@mipmap/launcher_icon',
      );
      const darwinSettings = DarwinInitializationSettings(
        requestAlertPermission: true,
        requestBadgePermission: true,
        requestSoundPermission: true,
      );
      const initSettings = InitializationSettings(
        android: androidSettings,
        iOS: darwinSettings,
      );

      await _plugin.initialize(
        settings: initSettings,
        onDidReceiveNotificationResponse: (details) {
          final payload = details.payload;
          if (payload != null && payload.isNotEmpty) {
            if (_onNotificationTap != null) {
              _onNotificationTap!(payload);
            } else {
              _pendingPayload = payload;
            }
          }
        },
      );

      final launchDetails = await _plugin.getNotificationAppLaunchDetails();
      final launchPayload = launchDetails?.notificationResponse?.payload;
      if (launchDetails?.didNotificationLaunchApp == true &&
          launchPayload != null &&
          launchPayload.isNotEmpty) {
        if (_onNotificationTap != null) {
          _onNotificationTap!(launchPayload);
        } else {
          _pendingPayload = launchPayload;
        }
      }

      final androidPlugin = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      await androidPlugin?.createNotificationChannel(
        const AndroidNotificationChannel(
          _channelId,
          _channelName,
          description: _channelDesc,
          importance: Importance.high,
        ),
      );
      await androidPlugin?.requestNotificationsPermission();

      _initialized = true;
    } catch (e) {
      debugPrint('[LocalNotificationsService] init failed: $e');
    } finally {
      _initializing = false;
    }
  }

  Future<void> show({
    required String id,
    required String title,
    required String body,
    String? payload,
    bool playSound = true,
  }) async {
    if (kIsWeb) return;
    await ensureInitialized();
    if (!_initialized) return;

    try {
      final androidDetails = AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: _channelDesc,
        importance: Importance.high,
        priority: Priority.high,
        playSound: playSound,
      );
      final darwinDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: playSound,
      );
      final details = NotificationDetails(
        android: androidDetails,
        iOS: darwinDetails,
      );

      await _plugin.show(
        id: id.hashCode & 0x7fffffff,
        title: title,
        body: body,
        notificationDetails: details,
        payload: payload,
      );
    } catch (e) {
      debugPrint('[LocalNotificationsService] show failed: $e');
    }
  }
}
