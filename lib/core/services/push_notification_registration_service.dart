import 'dart:ui';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'package:sitepulse_engineer/core/services/location_request_response_service.dart';
import 'package:sitepulse_engineer/core/services/notification_service.dart';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  await PushNotificationRegistrationService.initializeFirebase();

  // With while-in-use permission Android cannot reliably acquire a new GPS
  // fix from this background isolate. The visible FCM notification lets the
  // engineer open the app, and NotificationRouter handles the request then.
  final type = (message.data['type'] ?? '').toString().trim().toUpperCase();
  if (type == 'LOCATION_REQUEST') return;

  // Android already displays a message carrying an FCM notification payload
  // while the app is in the background. Creating a local notification too
  // would show the engineer the same alert twice. Keep the local fallback for
  // data-only messages, which Android does not display automatically.
  if (message.notification != null) return;

  await PushNotificationRegistrationService.handleRemoteMessage(message);
}

class PushNotificationRegistrationService {
  PushNotificationRegistrationService._();

  static bool _firebaseReady = false;

  static Future<void> initializeFirebase() async {
    if (_firebaseReady) return;
    try {
      await Firebase.initializeApp();
      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
      _firebaseReady = true;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Firebase initialization skipped: $e');
      }
    }
  }

  static Future<void> handleRemoteMessage(RemoteMessage message) async {
    final type = (message.data['type'] ?? '').toString().trim().toUpperCase();
    if (type == 'LOCATION_REQUEST') {
      final requestId = (message.data['request_id'] ?? message.data['requestId'] ?? '').toString().trim();
      if (requestId.isEmpty) return;
      await LocationRequestResponseService.handleLocationRequest(requestId);
      return;
    }

    if (type == 'DEVICE_RESET' || type == 'FORCE_LOGOUT') {
      // Do not show reset notification to user
      return;
    }

    // For other notification types (assignments, reminders, etc.)
    try {
      await NotificationService.instance.showIncomingNotification(message);
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Error showing incoming notification: $e');
      }
    }
  }
}
