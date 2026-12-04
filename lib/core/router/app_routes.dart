import "package:flutter/material.dart";

import "package:sitepulse_engineer/features/auth/presentation/screens/login_screen.dart";
import "package:sitepulse_engineer/features/documents/presentation/screens/document_upload_screen.dart";
import "package:sitepulse_engineer/features/leave/presentation/screens/leave_screen.dart";
import "package:sitepulse_engineer/features/shell/presentation/screens/app_shell.dart";
import "package:sitepulse_engineer/features/splash/presentation/screens/splash_screen.dart";
import "package:sitepulse_engineer/features/terms/presentation/screens/terms_screen.dart";
import "package:sitepulse_engineer/features/auth/presentation/screens/mpin_setup_screen.dart";
import "package:sitepulse_engineer/features/auth/presentation/screens/change_mpin_screen.dart";
import "package:sitepulse_engineer/features/auth/presentation/screens/mpin_otp_request_screen.dart";
import "package:sitepulse_engineer/features/auth/presentation/screens/mpin_otp_screen.dart";
import "package:sitepulse_engineer/features/notifications/data/models/engineer_notification_model.dart";
import "package:sitepulse_engineer/features/notifications/presentation/screens/notification_detail_screen.dart";
import "package:sitepulse_engineer/features/notifications/presentation/screens/notifications_screen.dart";
import "package:sitepulse_engineer/features/referrals/data/models/job_opening_model.dart";
import "package:sitepulse_engineer/features/referrals/presentation/screens/referrals_home_screen.dart";
import "package:sitepulse_engineer/features/referrals/presentation/screens/refer_candidate_screen.dart";
import "package:sitepulse_engineer/features/referrals/presentation/screens/submit_project_lead_screen.dart";
import "package:sitepulse_engineer/features/onboarding/presentation/screens/complete_profile_screen.dart";
import "package:sitepulse_engineer/features/signed_attendance/presentation/screens/signed_attendance_sheets_screen.dart";
import "package:sitepulse_engineer/features/resignation/presentation/screens/resignation_screen.dart";
import "package:sitepulse_engineer/features/contact_support/presentation/screens/contact_support_screen.dart";

class AppRoutes {
  static const String splash = "/splash";
  static const String login = "/login";
  static const String terms = "/terms";
  static const String app = "/app";
  static const String documents = "/documents";
  static const String leave = "/leave";
  static const String completeProfile = "/complete-profile";
  static const String notifications = "/notifications";
  static const String notificationDetail = "/notifications/detail";
  static const String mpinSetup = "/mpin-setup";
  static const String changeMpin = "/change-mpin";
  static const String mpinOtpRequest = "/mpin-otp-request";
  static const String mpinOtpVerify = "/mpin-otp-verify";
  static const String referrals = "/referrals";
  static const String referCandidate = "/referrals/candidate";
  static const String submitProjectLead = "/referrals/project-lead";
  static const String signedAttendanceSheets = "/signed-attendance-sheets";
  static const String resignation = "/resignation";
  static const String contactSupport = "/contact-support";

  static Route<dynamic> onGenerateRoute(RouteSettings settings) {
    switch (settings.name) {
      case splash:
        return MaterialPageRoute(builder: (_) => const SplashScreen());
      case login:
        return MaterialPageRoute(builder: (_) => const LoginScreen());
      case terms:
        return MaterialPageRoute(builder: (_) => const TermsScreen());
      case notifications:
        return MaterialPageRoute(builder: (_) => const NotificationsScreen());
      case notificationDetail:
        EngineerNotificationModel? model;
        Map<String, dynamic>? raw;
        if (settings.arguments is EngineerNotificationModel) {
          model = settings.arguments as EngineerNotificationModel;
        } else if (settings.arguments is Map<String, dynamic>) {
          raw = settings.arguments as Map<String, dynamic>;
        } else if (settings.arguments is Map) {
          raw = Map<String, dynamic>.from(settings.arguments as Map);
        }
        return MaterialPageRoute(
          builder: (_) => NotificationDetailScreen(
            notification: model,
            rawPayload: raw,
          ),
        );
      case referrals:
        int initialTab = 0;
        if (settings.arguments is int) {
          initialTab = settings.arguments as int;
        } else if (settings.arguments is Map) {
          final args = settings.arguments as Map;
          initialTab = args['tabIndex'] as int? ?? 0;
        }
        return MaterialPageRoute(
          builder: (_) => ReferralsHomeScreen(initialTabIndex: initialTab),
        );
      case referCandidate:
        JobOpeningModel? preselectedJob;
        if (settings.arguments is JobOpeningModel) {
          preselectedJob = settings.arguments as JobOpeningModel;
        }
        return MaterialPageRoute(
          builder: (_) =>
              ReferCandidateScreen(preselectedJob: preselectedJob),
        );
      case submitProjectLead:
        return MaterialPageRoute(
          builder: (_) => const SubmitProjectLeadScreen(),
        );
      case signedAttendanceSheets:
        return MaterialPageRoute(builder: (_) => const SignedAttendanceSheetsScreen());
      case resignation:
        return MaterialPageRoute(builder: (_) => const ResignationScreen());
      case contactSupport:
        return MaterialPageRoute(builder: (_) => const ContactSupportScreen());
      case app:
        int initialTab = 0;
        if (settings.arguments is int) {
          initialTab = settings.arguments as int;
        } else if (settings.arguments is Map) {
          final args = settings.arguments as Map;
          initialTab = args['tabIndex'] as int? ?? 0;
        }
        return MaterialPageRoute(
          builder: (_) => AppShell(initialTab: initialTab),
        );
      case documents:
        return MaterialPageRoute(builder: (_) => const DocumentUploadScreen());
      case leave:
        return MaterialPageRoute(builder: (_) => const LeaveScreen());
      case completeProfile:
        return MaterialPageRoute(builder: (_) => const CompleteProfileScreen());
      case changeMpin:
        return MaterialPageRoute(builder: (_) => const ChangeMpinScreen());
      case mpinOtpRequest:
        return MaterialPageRoute(builder: (_) => const MpinOtpRequestScreen());
      case mpinOtpVerify:
        if (settings.arguments is Map) {
          final args = settings.arguments as Map;
          return MaterialPageRoute(
            builder: (_) => MpinOtpScreen(
              vendorCode: args['vendorCode'] as String,
              empCode: args['empCode'] as String,
            ),
          );
        }
        return MaterialPageRoute(builder: (_) => const LoginScreen());
      case mpinSetup:
        if (settings.arguments is bool) {
          final bool isServerMpinSet = settings.arguments as bool;
          return MaterialPageRoute(builder: (_) => MpinSetupScreen(isServerMpinSet: isServerMpinSet));
        } else if (settings.arguments is Map) {
          final args = settings.arguments as Map;
          final bool isServerMpinSet = args['isServerMpinSet'] as bool? ?? false;
          final bool isResetMode = args['isResetMode'] as bool? ?? false;
          final String? resetToken = args['resetToken'] as String?;
          return MaterialPageRoute(builder: (_) => MpinSetupScreen(isServerMpinSet: isServerMpinSet, isResetMode: isResetMode, resetToken: resetToken));
        } else {
          return MaterialPageRoute(builder: (_) => const MpinSetupScreen());
        }

      default:
        // Fallback: redirect to login screen instead of showing an error
        return MaterialPageRoute(builder: (_) => const LoginScreen());
    }
  }
}
