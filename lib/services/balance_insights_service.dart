import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'secure_storage_helper.dart';

class BalancePoint {
  const BalancePoint(this.time, this.amount);
  final DateTime time;
  final double amount;
}

/// Locally stored online balance snapshots, separated by account and room.
class BalanceInsightsService {
  BalanceInsightsService({
    Future<String?> Function()? readAccount,
    Future<void> Function(double)? sendAlert,
    DateTime Function()? clock,
  }) : _readAccount = readAccount ?? SecureStorageHelper().getUsername,
       _sendAlert = sendAlert,
       _clock = clock ?? DateTime.now;
  static final instance = BalanceInsightsService();
  final Future<String?> Function() _readAccount;
  final Future<void> Function(double)? _sendAlert;
  final DateTime Function() _clock;
  final _notifications = FlutterLocalNotificationsPlugin();
  Future<void> _queue = Future.value();
  bool _initialized = false;

  Future<String?> account() async {
    final user = (await _readAccount())?.trim();
    return user == null || user.isEmpty
        ? null
        : sha256.convert(utf8.encode(user)).toString();
  }

  String roomKey(String area, String building, String room, String type) =>
      sha256
          .convert(utf8.encode(jsonEncode([area, building, room, type])))
          .toString();

  double? parseAmount(String raw) {
    final text = raw
        .trim()
        .replaceAll(RegExp(r'^[¥￥]'), '')
        .replaceAll(RegExp(r'元$'), '')
        .trim();
    if (!RegExp(r'^-?\d+(\.\d{1,2})?$').hasMatch(text)) return null;
    final result = double.tryParse(text);
    return result != null && result.isFinite ? result : null;
  }

  Future<void> _initialize() async {
    if (_initialized) return;
    await _notifications.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
    );
    _initialized = true;
  }

  Future<bool> requestPermission() async {
    await _initialize();
    final android = _notifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android != null) {
      final requested = await android.requestNotificationsPermission();
      return requested ?? await android.areNotificationsEnabled() ?? false;
    }
    final ios = _notifications
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    if (ios != null) {
      return await ios.requestPermissions(
            alert: true,
            badge: true,
            sound: true,
          ) ??
          false;
    }
    return false;
  }

  Future<void> recordCard(
    String raw, {
    Future<String?>? accountSnapshot,
  }) => _record(
    'card',
    raw,
    accountSnapshot: accountSnapshot ?? account(),
    alert: true,
  );

  Future<void> recordElectricity(
    String room,
    String raw, {
    Future<String?>? accountSnapshot,
  }) => _record(
    'electricity_$room',
    raw,
    accountSnapshot: accountSnapshot ?? account(),
  );

  Future<void> _record(
    String kind,
    String raw, {
    required Future<String?> accountSnapshot,
    bool alert = false,
  }) {
    final next = _queue.then((_) async {
      final amount = parseAmount(raw);
      if (amount == null) return;
      final user = await accountSnapshot;
      if (user == null || user != await account()) return;
      final prefs = await SharedPreferences.getInstance();
      final key = 'balance_history_${user}_$kind';
      final items = _validItems(prefs, key);
      final now = _clock();
      // Replace any same-day snapshot, even if older data was not ordered.
      items.removeWhere((item) {
        final previous = _decodePoint(item)?.time.toLocal();
        return previous != null &&
            previous.year == now.year &&
            previous.month == now.month &&
            previous.day == now.day;
      });
      items.add(jsonEncode({'time': now.toIso8601String(), 'amount': amount}));
      if (items.length > 365) items.removeRange(0, items.length - 365);
      if (user != await account()) return;
      await prefs.setStringList(key, items);
      if (!alert || user != await account()) return;
      final enabled = prefs.getBool('balance_alert_${user}_enabled') ?? false;
      final threshold =
          prefs.getDouble('balance_alert_${user}_threshold') ?? 20;
      final sentKey = 'balance_alert_${user}_sent';
      if (!enabled || amount > threshold) {
        await prefs.setBool(sentKey, false);
      } else if (!(prefs.getBool(sentKey) ?? false)) {
        if (_sendAlert != null) {
          await _sendAlert(amount);
          await prefs.setBool(sentKey, true);
          return;
        }
        await _initialize();
        final android = _notifications
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();
        if (android != null &&
            await android.areNotificationsEnabled() != true) {
          return;
        }
        final ios = _notifications
            .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin
            >();
        if (ios != null) {
          final permissions = await ios.checkPermissions();
          if (permissions == null ||
              !permissions.isEnabled ||
              !permissions.isAlertEnabled) {
            return;
          }
        }
        if (user != await account()) return;
        await _notifications.show(
          id: 31001,
          title: '校园卡余额不足',
          body: '当前余额 ¥${amount.toStringAsFixed(2)}，已达到预警额度。',
          notificationDetails: const NotificationDetails(
            android: AndroidNotificationDetails(
              'campus_card_balance',
              '校园卡余额预警',
              channelDescription: '校园卡余额不足提醒',
              importance: Importance.high,
              priority: Priority.high,
            ),
            iOS: DarwinNotificationDetails(),
          ),
        );
        await prefs.setBool(sentKey, true);
      }
    });
    _queue = next.catchError((Object _) {});
    return next;
  }

  List<String> _validItems(SharedPreferences preferences, String key) {
    try {
      return [
        for (final item in preferences.getStringList(key) ?? <String>[])
          if (_decodePoint(item) != null) item,
      ];
    } on TypeError {
      return [];
    }
  }

  BalancePoint? _decodePoint(String raw) {
    try {
      final value = jsonDecode(raw) as Map<String, dynamic>;
      final time = DateTime.parse(value['time'] as String);
      final amount = (value['amount'] as num).toDouble();
      if (!amount.isFinite) return null;
      return BalancePoint(time, amount);
    } catch (_) {
      return null;
    }
  }

  Future<List<BalancePoint>> history(String user, String kind) async {
    final prefs = await SharedPreferences.getInstance();
    final result = [
      for (final item in _validItems(prefs, 'balance_history_${user}_$kind'))
        _decodePoint(item)!,
    ]..sort((a, b) => a.time.compareTo(b.time));
    return result;
  }
}
