import 'dart:async';
import 'package:flutter/material.dart';
import 'package:sitepulse_engineer/core/router/app_routes.dart';
import 'package:sitepulse_engineer/core/router/navigation_service.dart';
import 'package:sitepulse_engineer/core/services/location_request_response_service.dart';
import 'package:sitepulse_engineer/core/services/persistent_background_tracking_service.dart';
import 'package:sitepulse_engineer/core/services/shift_action_service.dart';
import 'package:sitepulse_engineer/core/storage/session_store.dart';

class NotificationRouter {
  static Future<void> handleNotificationClick(Map<String, dynamic> data) async {
    debugPrint('[NotificationRouter] Handling payload: $data');

    // Wait until NavigatorState is mounted and ready
    int attempts = 0;
    while (NavigationService.navigatorKey.currentState == null && attempts < 30) {
      await Future.delayed(const Duration(milliseconds: 100));
      attempts++;
    }

    if (NavigationService.navigatorKey.currentState == null) {
      debugPrint('[NotificationRouter] NavigatorState is not mounted after waiting.');
      return;
    }

    // Ensure session is loaded
    if (SessionStore.current == null) {
      await SessionStore.load();
    }

    final bool isLoggedIn = SessionStore.current != null;

    if (!isLoggedIn) {
      debugPrint('[NotificationRouter] User not logged in, routing to Login');
      NavigationService.navigateToAndClear(AppRoutes.login);
      return;
    }

    final String? type = data['type']?.toString().toUpperCase();
    debugPrint('[NotificationRouter] Routing for type: $type');

    switch (type) {
      case 'DEVICE_RESET':
      case 'FORCE_LOGOUT':
        await SessionStore.clear();
        NavigationService.navigateToAndClear(AppRoutes.login);
        break;

      case 'LOCATION_REQUEST':
        final requestId = (data['request_id'] ?? data['requestId'] ?? '').toString();
        await LocationRequestResponseService.handleLocationRequest(requestId);
        break;

      case 'TRACKING_INTERRUPTED':
        // The server sends this only for an active shift.  Opening the alert
        // should immediately reconcile that shift and restart the visible
        // Android foreground service when it is not running.
        await PersistentBackgroundTrackingService.reconcileWithServer();
        NavigationService.navigateToTab(0);
        break;

      case 'ASSIGNMENT':
      case 'ATTENDANCE':
      case 'SHIFT_REMINDER':
      case 'OVERDUE_PUNCH_OUT':
        NavigationService.navigateToTab(0);
        break;

      case 'SHIFT_PUNCH_OUT':
        ShiftActionService.requestPunchOut();
        NavigationService.navigateToTab(0);
        break;

      case 'DOCUMENT':
      case 'DOCUMENT_VERIFICATION':
        NavigationService.navigateToTab(3);
        break;

      case 'LEAVE':
        NavigationService.navigateTo(AppRoutes.leave);
        break;

      case 'RESIGNATION':
        NavigationService.navigateTo(AppRoutes.resignation);
        break;

      case 'SUPPORT_TICKET':
        NavigationService.navigateTo(AppRoutes.contactSupport);
        break;

      case 'SUBMISSION':
      case 'WORK_SUBMISSION':
      case 'TIMESHEET':
        NavigationService.navigateToTab(2);
        break;

      case 'REFERRAL_UPDATE':
      case 'REFERRAL_CANDIDATE':
      case 'REFERRAL_PROJECT':
      case 'REFERRAL_JOB':
      case 'REFERRAL_REWARD':
        int tabIndex = 0;
        if (data['tabIndex'] != null) {
          tabIndex = int.tryParse(data['tabIndex'].toString()) ?? 0;
          if (tabIndex > 2) tabIndex = (type == 'REFERRAL_REWARD') ? 2 : 0;
        } else if (type == 'REFERRAL_PROJECT') {
          tabIndex = 1;
        } else if (type == 'REFERRAL_REWARD') {
          tabIndex = 2;
        } else {
          tabIndex = 0;
        }
        NavigationService.navigateTo(
          AppRoutes.referrals,
          arguments: {'tabIndex': tabIndex},
        );
        break;

      case 'CIRCULAR':
      case 'ANNOUNCEMENT':
      case 'NOTICE':
      case 'URGENT':
      case 'URGENT_ALERT':
      case 'SAFETY':
      case 'SAFETY_ALERT':
      case 'PROJECT_UPDATE':
      case 'GENERAL':
        NavigationService.navigateTo(
          AppRoutes.notificationDetail,
          arguments: data,
        );
        break;

      default:
        // If the notification has message content or campaign ID, open the detail page
        if ((data['body'] != null && data['body'].toString().trim().isNotEmpty) ||
            data['campaign_id'] != null) {
          NavigationService.navigateTo(
            AppRoutes.notificationDetail,
            arguments: data,
          );
        } else {
          NavigationService.navigateToTab(0);
        }
        break;
    }
  }
}
