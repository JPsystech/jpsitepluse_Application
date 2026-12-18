import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse_engineer/core/services/offline_punch_queue.dart';
import 'package:sitepulse_engineer/core/services/offline_punch_sync_service.dart';
import 'package:sitepulse_engineer/features/attendance/data/models/punch_response_model.dart';
import 'package:sitepulse_engineer/features/attendance/data/services/attendance_service.dart';

class MemoryQueue extends OfflinePunchQueue {
  MemoryQueue(this.items);
  final List<OfflinePunch> items;
  @override
  Future<List<OfflinePunch>> list() async => List.of(items);
  @override
  Future<void> remove({required String clientPunchId, required OfflinePunchType type}) async {
    items.removeWhere((item) => item.clientPunchId == clientPunchId && item.type == type);
  }
}

class FakeAttendance extends AttendanceService {
  bool reject = false;
  final calls = <String>[];
  @override
  Future<PunchInResponseModel> punchIn({required double lat, required double lng, double? accuracyM, String? exceptionReason, String? projectId, String? clientPunchId, String? clientPunchTimeIso, bool? isOffline, int? batteryPercent, bool isCharging = false}) async {
    calls.add('in:$clientPunchId:$clientPunchTimeIso:$isOffline');
    if (reject) {
      throw DioException(requestOptions: RequestOptions(path: '/punch-in'), response: Response(requestOptions: RequestOptions(path: '/punch-in'), statusCode: 409), type: DioExceptionType.badResponse);
    }
    return PunchInResponseModel.fromJson({});
  }
  @override
  Future<PunchOutResponseModel> punchOut({required double lat, required double lng, double? accuracyM, String? exceptionReason, required String remarks, String? clientPunchId, String? clientPunchTimeIso, bool? isOffline, int? batteryPercent, bool isCharging = false}) async {
    calls.add('out:$clientPunchId:$clientPunchTimeIso:$isOffline');
    return PunchOutResponseModel.fromJson({});
  }
}

void main() {
  OfflinePunch punch(String id, OfflinePunchType type, String time) => OfflinePunch(clientPunchId: id, type: type, clientPunchTimeIso: time, lat: 1, lng: 2, accuracyM: 3, remarks: 'work');

  test('syncs queued punches in order using their original timestamps', () async {
    final queue = MemoryQueue([punch('a', OfflinePunchType.inPunch, '2026-12-17T03:46:55Z'), punch('b', OfflinePunchType.outPunch, '2026-12-17T13:20:33Z')]);
    final attendance = FakeAttendance();
    final count = await OfflinePunchSyncService(queue: queue, attendanceService: attendance).sync(token: 'token');
    expect(count, 2);
    expect(attendance.calls, ['in:a:2026-12-17T03:46:55Z:true', 'out:b:2026-12-17T13:20:33Z:true']);
    expect(queue.items, isEmpty);
  });

  test('retains rejected punch and does not send a later punch-out', () async {
    final queue = MemoryQueue([punch('a', OfflinePunchType.inPunch, '2026-12-17T03:46:55Z'), punch('b', OfflinePunchType.outPunch, '2026-12-17T13:20:33Z')]);
    final attendance = FakeAttendance()..reject = true;
    final count = await OfflinePunchSyncService(queue: queue, attendanceService: attendance).sync(token: 'token');
    expect(count, 0);
    expect(attendance.calls.length, 1);
    expect(queue.items.length, 2);
  });
}
