import "package:sitepulse_engineer/features/attendance/data/services/attendance_service.dart";
import "package:dio/dio.dart";
import "package:flutter/foundation.dart";
import "package:sitepulse_engineer/core/services/offline_punch_queue.dart";

class OfflinePunchSyncService {
  OfflinePunchSyncService(
      {OfflinePunchQueue? queue, AttendanceService? attendanceService})
      : queue = queue ?? OfflinePunchQueue(),
        attendanceService = attendanceService ?? AttendanceService();

  final OfflinePunchQueue queue;
  final AttendanceService attendanceService;

  static bool _isSyncing = false;
  static bool _syncRequested = false;
  static final ValueNotifier<bool> needsReview = ValueNotifier(false);

  Future<int> sync({required String token}) async {
    if (_isSyncing) {
      _syncRequested = true;
      return 0;
    }
    _isSyncing = true;
    _syncRequested = false;
    int synced = 0;
    try {
      while (true) {
        final items = await queue.list();
        if (items.isEmpty) {
          if (_syncRequested) {
            _syncRequested = false;
            continue;
          }
          needsReview.value = false;
          break;
        }
        final p = items.first;
        try {
          if (p.type == OfflinePunchType.inPunch) {
            await attendanceService.punchIn(
              lat: p.lat,
              lng: p.lng,
              accuracyM: p.accuracyM,
              exceptionReason: p.exceptionReason,
              projectId: p.projectId,
              clientPunchId: p.clientPunchId,
              clientPunchTimeIso: p.clientPunchTimeIso,
              isOffline: true,
            );
          } else {
            await attendanceService.punchOut(
              lat: p.lat,
              lng: p.lng,
              accuracyM: p.accuracyM,
              exceptionReason: p.exceptionReason,
              remarks: p.remarks ?? "",
              clientPunchId: p.clientPunchId,
              clientPunchTimeIso: p.clientPunchTimeIso,
              isOffline: true,
            );
          }
          await queue.remove(clientPunchId: p.clientPunchId, type: p.type);
          synced += 1;
        } catch (e) {
          if (e is DioException) {
            print("OFFLINE PUNCH SYNC ERROR: ${e.response?.statusCode} - ${e.response?.data}");
            
            final statusCode = e.response?.statusCode;
            // 4xx errors (except 401, 408, 429) are permanent data/validation rejections
            if (statusCode != null && statusCode >= 400 && statusCode < 500 && 
                statusCode != 401 && statusCode != 408 && statusCode != 429) {
              // Preserve this punch and all later punches in chronological order.
              // A later punch-out must not be applied to a different shift.
              print("Offline punch needs administrator review: ${p.clientPunchId}");
              needsReview.value = true;
              break;
            }
          }
          
          // For network errors (response == null) or 5xx server errors, 
          // stop sync and try later.
          print("Halting punch sync due to transient error: $e");
          break;
        }
      }
      return synced;
    } finally {
      _isSyncing = false;
    }
  }
}
