import "dart:convert";
import "package:dio/dio.dart";
import 'package:sitepulse_engineer/core/network/unauthorized_interceptor.dart';
import 'package:sitepulse_engineer/core/services/notification_service.dart';
import 'package:sitepulse_engineer/core/services/persistent_background_tracking_service.dart';

import "package:flutter/foundation.dart";
import "package:shared_preferences/shared_preferences.dart";
import "package:uuid/uuid.dart";

import "package:sitepulse_engineer/shared/models/auth_session.dart";
import "package:sitepulse_engineer/shared/models/engineer.dart";
import "package:sitepulse_engineer/core/network/api_client.dart";
import "package:sitepulse_engineer/core/storage/offline_session_cache.dart";
import "package:sitepulse_engineer/core/storage/safe_secure_storage.dart";

class SessionStore {
  static AuthSession? current;
  static final ValueNotifier<AuthSession?> notifier =
      ValueNotifier<AuthSession?>(null);
  static bool sessionExpired = false;
  static String? expiredReason;

  static const String _key = "sitepulse_engineer_session";

  static bool isExpired(AuthSession session) {
    // A valid refresh session can obtain a new short-lived access token.
    // Older sessions, created before refresh sessions existed, fall back to
    // their access-token expiry.
    final expMs = session.refreshExpiresAtMs ?? session.expiresAtMs;
    return expMs != null && DateTime.now().millisecondsSinceEpoch >= expMs;
  }

  static Future<void> load() async {
    // Authentication tokens may only be read from platform secure storage.
    String? raw = await SafeSecureStorage.read(key: _key);
    final legacyPrefs = await SharedPreferences.getInstance();
    await legacyPrefs.remove(_key);

    if (raw == null || raw.trim().isEmpty) {
      current = null;
      notifier.value = null;
      return;
    }

    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final session = AuthSession.fromJson(decoded);
        if (session.token.trim().isEmpty) {
          await _clearStorage();
          return;
        }
        if (isExpired(session)) {
          await _clearStorage();
          return;
        }
        current = session;
        notifier.value = session;
        try {
          NotificationService.instance.syncToken();
        } catch (_) {}
        return;
      }
    } catch (_) {}

    await _clearStorage();
  }

  static Future<void> set(AuthSession session) async {
    sessionExpired = false;
    expiredReason = null;
    UnauthorizedInterceptor.reset();

    current = session;
    notifier.value = session;

    try {
      final encoded = jsonEncode(session.toJson());
      // Never persist bearer tokens outside platform secure storage.
      final wroteSecure = await SafeSecureStorage.write(key: _key, value: encoded);
      if (wroteSecure) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove(_key);
        // Keep the encrypted offline fallback in sync when a refresh token is
        // rotated, otherwise it would hold a token the server has revoked.
        await OfflineSessionCache.save(session);
      } else {
        await _clearStorage();
        throw StateError("Secure storage is unavailable. Please sign in again.");
      }
    } catch (_) {}

    try {
      NotificationService.instance.syncToken();
    } catch (_) {}
  }

  static Future<void> clear({bool unregisterFcmToken = true}) async {
    try {
      await PersistentBackgroundTrackingService.stopTracking();
    } catch (_) {}
    try {
      await NotificationService.instance.cancelActiveShiftNotification();
    } catch (_) {}
    if (unregisterFcmToken) {
      try {
        await NotificationService.instance.unregisterToken();
      } catch (_) {}
    }
    await _clearStorage();
  }

  /// Explicit logout revokes the current refresh session on the server before
  /// removing the locally protected tokens. A network failure still logs out
  /// locally; the session will naturally expire if the server cannot be reached.
  static Future<void> logout() async {
    final refreshToken = current?.refreshToken.trim() ?? '';
    if (refreshToken.isNotEmpty) {
      try {
        final client = await ApiClient.instance.dio;
        await client.post(
          '/api/v1/engineer/logout',
          data: {'refresh_token': refreshToken},
        );
      } catch (_) {}
    }
    await clear();
  }

  static Future<void> _clearStorage() async {
    current = null;
    notifier.value = null;
    await SafeSecureStorage.delete(key: _key);
    await OfflineSessionCache.clear();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
  }

  static Future<void> expireSession([String? reason]) async {
    sessionExpired = true;
    expiredReason = reason;
    // The bearer token has already been rejected.  Do not make an additional
    // authenticated FCM-unregister request with that same invalid token.
    await clear(unregisterFcmToken: false);
  }

  /// Rotates the device refresh session and replaces the short-lived bearer
  /// token. Returns false when the user must authenticate again.
  static Future<bool> refreshAccessToken() async {
    final session = current;
    if (session == null || session.refreshToken.trim().isEmpty) return false;
    try {
      final client = await ApiClient.instance.dio;
      final response = await client.post(
        '/api/v1/engineer/refresh',
        data: {'refresh_token': session.refreshToken},
      );
      final data = response.data;
      if (response.statusCode != 200 || data is! Map) return false;
      final accessToken = (data['access_token'] as String?)?.trim() ?? '';
      final refreshToken = (data['refresh_token'] as String?)?.trim() ?? '';
      if (accessToken.isEmpty || refreshToken.isEmpty) return false;
      await set(session.copyWith(
        token: accessToken,
        refreshToken: refreshToken,
        expiresAtMs: (data['expires_at_ms'] as num?)?.toInt(),
        refreshExpiresAtMs:
            (data['refresh_expires_at_ms'] as num?)?.toInt(),
      ));
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<Engineer?> syncProfile() async {
    try {
      final session = current;
      if (session == null || session.token.trim().isEmpty) return null;
      final client = await ApiClient.instance.dio;
      final response = await client.get('/api/v1/engineer/me');
      if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
        final updatedEngineer = Engineer.fromJson(response.data as Map<String, dynamic>);
        final updatedSession = session.copyWith(engineer: updatedEngineer);
        await set(updatedSession);
        return updatedEngineer;
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Failed to sync engineer profile: $e');
      }
    }
    return current?.engineer;
  }

  static Future<Engineer?> uploadProfilePhoto(String filePath) async {
    final session = current;
    if (session == null || session.token.trim().isEmpty) {
      throw Exception("Not authenticated");
    }
    final client = await ApiClient.instance.dio;
    final filename = filePath.split(RegExp(r'[/\\]')).last;
    final formData = FormData.fromMap({
      "file": await MultipartFile.fromFile(filePath, filename: filename),
    });
    final response = await client.post(
      "/api/v1/engineer/profile-photo",
      data: formData,
    );
    if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
      final updatedEngineer =
          Engineer.fromJson(response.data as Map<String, dynamic>);
      final updatedSession = session.copyWith(engineer: updatedEngineer);
      await set(updatedSession);
      return updatedEngineer;
    }
    return current?.engineer;
  }

  static Future<Engineer?> removeProfilePhoto() async {
    final session = current;
    if (session == null || session.token.trim().isEmpty) {
      throw Exception("Not authenticated");
    }
    final client = await ApiClient.instance.dio;
    final response = await client.delete("/api/v1/engineer/profile-photo");
    if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
      final updatedEngineer =
          Engineer.fromJson(response.data as Map<String, dynamic>);
      final updatedSession = session.copyWith(engineer: updatedEngineer);
      await set(updatedSession);
      return updatedEngineer;
    }
    return current?.engineer;
  }

  static Future<String> getDeviceId() async {
    const deviceIdKey = "sitepulse_engineer_device_id";
    String? deviceId = await SafeSecureStorage.read(key: deviceIdKey);

    if (deviceId == null || deviceId.trim().isEmpty) {
      try {
        final prefs = await SharedPreferences.getInstance();
        deviceId = prefs.getString(deviceIdKey);
      } catch (_) {}
    }

    if (deviceId == null || deviceId.trim().isEmpty) {
      deviceId = const Uuid().v4();
    }

    await SafeSecureStorage.write(key: deviceIdKey, value: deviceId);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(deviceIdKey, deviceId);
    } catch (_) {}
    return deviceId;
  }
}
