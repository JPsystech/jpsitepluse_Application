import 'dart:async';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:geolocator/geolocator.dart';
import 'package:battery_plus/battery_plus.dart';
import 'package:sitepulse_engineer/features/attendance/data/models/punch_response_model.dart';
import 'package:sitepulse_engineer/features/attendance/data/repositories/attendance_repository.dart';
import 'package:safe_device/safe_device.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import 'package:sitepulse_engineer/core/services/offline_punch_queue.dart';
import 'package:sitepulse_engineer/core/services/persistent_background_tracking_service.dart';
import 'package:sitepulse_engineer/core/error/error_handler.dart';

part 'attendance_event.dart';
part 'attendance_state.dart';

class AttendanceBloc extends Bloc<AttendanceEvent, AttendanceState> {
  final AttendanceRepository _repository;

  AttendanceBloc({AttendanceRepository? repository})
      : _repository = repository ?? AttendanceRepository(),
        super(AttendanceInitial()) {
    on<PunchInRequested>(_onPunchInRequested);
    on<PunchOutRequested>(_onPunchOutRequested);
  }

  Future<({double lat, double lng, double accuracyM})>
      _resolveLocation() async {
    final enabled = await Geolocator.isLocationServiceEnabled();
    if (!enabled) {
      throw "Location services are disabled";
    }

    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }
    if (perm == LocationPermission.denied) {
      throw "Location permission is required";
    }
    if (perm == LocationPermission.deniedForever) {
      throw "Location permission is denied permanently.";
    }

    Position? pos = await Geolocator.getLastKnownPosition();
    if (pos == null) {
      try {
        pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.medium,
            timeLimit: Duration(seconds: 8),
          ),
        );
      } catch (_) {
        pos = await Geolocator.getLastKnownPosition();
      }
    }

    if (pos == null) {
      if (kDebugMode) {
        return (lat: 23.126218, lng: 72.580209, accuracyM: 20.0);
      }
      throw "Unable to acquire location fix. Please check your GPS and try again.";
    }

    if (pos.isMocked && !kDebugMode) {
      throw "Fake GPS detected. Please disable mock locations to punch in.";
    }

    try {
      if (!kDebugMode) {
        final isDevMode = await SafeDevice.isDevelopmentModeEnable;
        if (isDevMode) {
          throw "Developer Options must be disabled to punch in. Please turn off Developer Options in your phone settings to ensure location integrity.";
        }
      }
    } catch (_) {
      // SafeDevice might throw on unsupported platforms, ignore
    }

    return (lat: pos.latitude, lng: pos.longitude, accuracyM: pos.accuracy);
  }

  Future<({double lat, double lng, double accuracyM})>
      resolveLocationPublic() => _resolveLocation();

  Future<({int? percent, bool isCharging})> _readBatteryStatus() async {
    try {
      final battery = Battery();
      final percent = await battery.batteryLevel;
      final state = await battery.batteryState;
      return (
        percent: percent,
        isCharging: state == BatteryState.charging || state == BatteryState.full,
      );
    } catch (_) {
      // Battery information is supplementary; it must not block attendance.
      return (percent: null, isCharging: false);
    }
  }

  Future<void> _onPunchInRequested(
      PunchInRequested event, Emitter<AttendanceState> emit) async {
    emit(AttendanceLoading());
    final punchId = event.clientPunchId ?? const Uuid().v4();
    final punchTime = event.clientPunchTimeIso ?? DateTime.now().toUtc().toIso8601String();
    double? resolvedLat, resolvedLng, resolvedAccuracy;
    try {
      double lat = event.lat ?? 0;
      double lng = event.lng ?? 0;
      double accuracyM = event.accuracyM ?? 0;

      if (event.lat == null || event.lng == null) {
        final loc = await _resolveLocation();
        lat = loc.lat;
        lng = loc.lng;
        accuracyM = loc.accuracyM;
      }

      if (event.exceptionReason == null && event.siteLat != null && event.siteLng != null && event.allowedRadiusM != null) {
        final distance = Geolocator.distanceBetween(lat, lng, event.siteLat!, event.siteLng!);
        if (distance > event.allowedRadiusM!) {
          throw 'OUT_OF_RADIUS_REASON_REQUIRED';
        }
      }

      resolvedLat = lat;
      resolvedLng = lng;
      resolvedAccuracy = accuracyM;
      if (await OfflinePunchQueue().count() > 0) {
        await OfflinePunchQueue().add(OfflinePunch(clientPunchId: punchId, type: OfflinePunchType.inPunch, clientPunchTimeIso: punchTime, lat: lat, lng: lng, accuracyM: accuracyM, projectId: event.projectId, exceptionReason: event.exceptionReason));
        await PersistentBackgroundTrackingService.startTracking();
        emit(const PunchOfflineQueued());
        return;
      }

      final battery = await _readBatteryStatus();
      final response = await _repository.punchIn(
        lat: lat,
        lng: lng,
        accuracyM: accuracyM,
        exceptionReason: event.exceptionReason,
        projectId: event.projectId,
        clientPunchId: punchId,
        clientPunchTimeIso: punchTime,
        isOffline: event.isOffline,
        batteryPercent: battery.percent,
        isCharging: battery.isCharging,
      );
      unawaited(PersistentBackgroundTrackingService.startTracking(
        attendanceLogId: response.attendanceLogId,
        projectName: event.projectId,
      ));
      emit(PunchInSuccess(response: response));
    } catch (e) {
      final isOffline = ErrorHandler.isOfflineError(e);
      if (isOffline) {
        final loc = resolvedLat != null && resolvedLng != null
            ? (lat: resolvedLat, lng: resolvedLng, accuracyM: resolvedAccuracy ?? 0.0)
            : await resolveLocationPublic().catchError((_) => (lat: 0.0, lng: 0.0, accuracyM: 0.0));
        await OfflinePunchQueue().add(OfflinePunch(
          clientPunchId: punchId,
          type: OfflinePunchType.inPunch,
          clientPunchTimeIso: punchTime,
          lat: event.lat ?? loc.lat,
          lng: event.lng ?? loc.lng,
          accuracyM: event.accuracyM ?? loc.accuracyM,
          projectId: event.projectId,
          exceptionReason: event.exceptionReason,
        ));
        await PersistentBackgroundTrackingService.startTracking();
        emit(const PunchOfflineQueued());
      } else {
        final appError = ErrorHandler.handle(e);
        emit(AttendanceError(message: appError.userMessage));
      }
    }
  }

  Future<void> _onPunchOutRequested(
      PunchOutRequested event, Emitter<AttendanceState> emit) async {
    emit(AttendanceLoading());
    final punchId = event.clientPunchId ?? const Uuid().v4();
    final punchTime = event.clientPunchTimeIso ?? DateTime.now().toUtc().toIso8601String();
    double? resolvedLat, resolvedLng, resolvedAccuracy;
    try {
      double lat = event.lat ?? 0;
      double lng = event.lng ?? 0;
      double accuracyM = event.accuracyM ?? 0;

      if (event.lat == null || event.lng == null) {
        final loc = await _resolveLocation();
        lat = loc.lat;
        lng = loc.lng;
        accuracyM = loc.accuracyM;
      }

      if (event.exceptionReason == null && event.siteLat != null && event.siteLng != null && event.allowedRadiusM != null) {
        final distance = Geolocator.distanceBetween(lat, lng, event.siteLat!, event.siteLng!);
        if (distance > event.allowedRadiusM!) {
          throw 'OUT_OF_RADIUS_REASON_REQUIRED';
        }
      }

      resolvedLat = lat;
      resolvedLng = lng;
      resolvedAccuracy = accuracyM;
      if (await OfflinePunchQueue().count() > 0) {
        await OfflinePunchQueue().add(OfflinePunch(clientPunchId: punchId, type: OfflinePunchType.outPunch, clientPunchTimeIso: punchTime, lat: lat, lng: lng, accuracyM: accuracyM, remarks: event.remarks, exceptionReason: event.exceptionReason));
        await PersistentBackgroundTrackingService.stopTracking();
        emit(const PunchOfflineQueued());
        return;
      }

      final battery = await _readBatteryStatus();
      final response = await _repository.punchOut(
        lat: lat,
        lng: lng,
        accuracyM: accuracyM,
        exceptionReason: event.exceptionReason,
        remarks: event.remarks,
        clientPunchId: punchId,
        clientPunchTimeIso: punchTime,
        isOffline: event.isOffline,
        batteryPercent: battery.percent,
        isCharging: battery.isCharging,
      );
      await PersistentBackgroundTrackingService.stopTracking();
      emit(PunchOutSuccess(response: response));
    } catch (e) {
      final isOffline = ErrorHandler.isOfflineError(e);
      if (isOffline) {
        final loc = resolvedLat != null && resolvedLng != null
            ? (lat: resolvedLat, lng: resolvedLng, accuracyM: resolvedAccuracy ?? 0.0)
            : await resolveLocationPublic().catchError((_) => (lat: 0.0, lng: 0.0, accuracyM: 0.0));
        await OfflinePunchQueue().add(OfflinePunch(
          clientPunchId: punchId,
          type: OfflinePunchType.outPunch,
          clientPunchTimeIso: punchTime,
          lat: event.lat ?? loc.lat,
          lng: event.lng ?? loc.lng,
          accuracyM: event.accuracyM ?? loc.accuracyM,
          remarks: event.remarks,
          exceptionReason: event.exceptionReason,
        ));
        await PersistentBackgroundTrackingService.stopTracking();
        emit(const PunchOfflineQueued());
      } else {
        final appError = ErrorHandler.handle(e);
        emit(AttendanceError(message: appError.userMessage));
      }
    }
  }
}

