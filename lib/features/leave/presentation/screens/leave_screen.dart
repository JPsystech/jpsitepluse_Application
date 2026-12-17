import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:sitepulse_engineer/core/config/app_config.dart';
import 'package:sitepulse_engineer/core/error/error_handler.dart';
import 'package:sitepulse_engineer/core/network/api_client.dart';
import 'package:sitepulse_engineer/core/services/notification_service.dart';
import 'package:sitepulse_engineer/shared/widgets/app_date_picker.dart';
import 'package:sitepulse_engineer/shared/widgets/app_form_fields.dart';
import 'package:sitepulse_engineer/shared/widgets/error_state_view.dart';

class LeaveScreen extends StatefulWidget {
  const LeaveScreen({super.key});

  @override
  State<LeaveScreen> createState() => _LeaveScreenState();
}

class _LeaveScreenState extends State<LeaveScreen> with WidgetsBindingObserver {
  late Future<List<Map<String, dynamic>>> _requests;
  var _historyVersion = 0;
  final Set<String> _expandedRequestIds = {};
  String? _cancellingRequestId;
  String? _earlyReturnRequestId;
  int? _yearFilter;

  @override
  void initState() {
    super.initState();
    // Show all leave requests until the user applies a year filter.
    _yearFilter = null;
    _requests = _load();
    WidgetsBinding.instance.addObserver(this);
    NotificationService.leaveDecisionVersion
        .addListener(_reloadAfterLeaveDecision);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    NotificationService.leaveDecisionVersion
        .removeListener(_reloadAfterLeaveDecision);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_reload());
    }
  }

  void _reloadAfterLeaveDecision() {
    if (mounted) unawaited(_reload());
  }

  Future<List<Map<String, dynamic>>> _load() async {
    final dio = await ApiClient.instance.dio;
    final response = await dio.get(
      '/api/v1/engineer/leave-requests',
      queryParameters: {'refresh': DateTime.now().microsecondsSinceEpoch},
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    return List<dynamic>.from(response.data as List)
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
  }

  Future<void> _reload() async {
    final request = _load();
    if (mounted) {
      setState(() {
        _requests = request;
        _historyVersion++;
      });
    }
    await request;
  }

  List<int> get _availableYears => [
        for (var year = DateTime.now().year; year >= 2020; year--) year,
      ];

  Future<void> _openYearFilter() async {
    int? draftYear = _yearFilter;
    final applied = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) => Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Filter leave requests',
                  style: Theme.of(sheetContext)
                      .textTheme
                      .titleLarge
                      ?.copyWith(fontWeight: FontWeight.w900)),
              const SizedBox(height: 20),
              AppDropdownField<int?>(
                value: draftYear,
                label: 'Year',
                icon: const Icon(Icons.keyboard_arrow_down_rounded),
                items: [
                  const DropdownMenuItem<int?>(
                      value: null, child: Text('All years')),
                  ..._availableYears.map((year) => DropdownMenuItem<int?>(
                      value: year, child: Text(year.toString()))),
                ],
                onChanged: (value) => setSheetState(() => draftYear = value),
              ),
              const SizedBox(height: 32),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () {
                        draftYear = null;
                        Navigator.of(sheetContext).pop(true);
                      },
                      child: const Text('Clear'),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => Navigator.of(sheetContext).pop(true),
                      child: const Text('Apply'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (applied == true && mounted) setState(() => _yearFilter = draftYear);
  }

  String _isoDate(DateTime? value) {
    if (value == null) return '';
    return '${value.year}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';
  }

  String _displayPickerDate(DateTime? value) {
    if (value == null) return 'Select date';
    return DateFormat(AppConfig.dateFormat).format(value);
  }

  Future<void> _openApplyLeaveSheet() async {
    var reason = '';
    DateTime? fromDate;
    DateTime? toDate;
    var isSubmitting = false;
    String? fromDateError;
    String? toDateError;
    String? reasonError;

    final applied = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) => Padding(
          padding: EdgeInsets.fromLTRB(
              24, 8, 24, 24 + MediaQuery.of(sheetContext).viewInsets.bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Apply for leave',
                style: Theme.of(sheetContext)
                    .textTheme
                    .titleLarge
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                'Choose the leave dates and provide a reason for your coordinator.',
                style: Theme.of(sheetContext).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(sheetContext).colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 20),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: AppPickerField(
                      label: 'From date',
                      value: _displayPickerDate(fromDate),
                      errorText: fromDateError,
                      enabled: !isSubmitting,
                      onTap: () async {
                        final selected = await showAppDatePicker(
                          context: sheetContext,
                          initialDate: fromDate ?? DateTime.now(),
                          firstDate: DateTime(2020),
                          lastDate: DateTime(DateTime.now().year + 2),
                        );
                        if (selected != null) {
                          setSheetState(() {
                            fromDate = selected;
                            if (toDate != null && toDate!.isBefore(selected))
                              toDate = selected;
                            fromDateError = null;
                          });
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: AppPickerField(
                      label: 'To date',
                      value: _displayPickerDate(toDate),
                      errorText: toDateError,
                      enabled: !isSubmitting,
                      onTap: () async {
                        final selected = await showAppDatePicker(
                          context: sheetContext,
                          initialDate: toDate ?? fromDate ?? DateTime.now(),
                          firstDate: fromDate ?? DateTime(2020),
                          lastDate: DateTime(DateTime.now().year + 2),
                        );
                        if (selected != null) {
                          setSheetState(() {
                            toDate = selected;
                            toDateError = null;
                          });
                        }
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              AppTextArea(
                label: 'Reason',
                errorText: reasonError,
                enabled: !isSubmitting,
                onChanged: (value) {
                  reason = value;
                  if (reasonError != null)
                    setSheetState(() => reasonError = null);
                },
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton(
                    onPressed: isSubmitting
                        ? null
                        : () => Navigator.of(sheetContext).pop(),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed: isSubmitting
                        ? null
                        : () async {
                            if (fromDate == null ||
                                toDate == null ||
                                toDate!.isBefore(fromDate!) ||
                                reason.trim().isEmpty) {
                              setSheetState(() {
                                fromDateError = fromDate == null
                                    ? 'Select a start date.'
                                    : null;
                                toDateError = toDate == null
                                    ? 'Select an end date.'
                                    : toDate!.isBefore(fromDate!)
                                        ? 'End date cannot be before start date.'
                                        : null;
                                reasonError = reason.trim().isEmpty
                                    ? 'Enter a reason for leave.'
                                    : null;
                              });
                              return;
                            }
                            setSheetState(() => isSubmitting = true);
                            try {
                              final dio = await ApiClient.instance.dio;
                              final response = await dio.post(
                                '/api/v1/engineer/leave-requests',
                                data: {
                                  'from_date': _isoDate(fromDate),
                                  'to_date': _isoDate(toDate),
                                  'reason': reason.trim(),
                                },
                              );
                              final responseError =
                                  _responseError(response.data);
                              if (responseError != null) {
                                if (sheetContext.mounted) {
                                  setSheetState(() {
                                    isSubmitting = false;
                                    toDateError = responseError;
                                  });
                                  ScaffoldMessenger.of(sheetContext)
                                      .showSnackBar(
                                    SnackBar(content: Text(responseError)),
                                  );
                                }
                                return;
                              }
                              if (sheetContext.mounted) {
                                Navigator.of(sheetContext).pop(
                                    Map<String, dynamic>.from(
                                        response.data as Map));
                              }
                            } on DioException catch (error) {
                              final errorMessage =
                                  _apiError(error, 'Unable to submit leave.');
                              if (sheetContext.mounted) {
                                setSheetState(() {
                                  isSubmitting = false;
                                  if (error.response?.data != null)
                                    toDateError = errorMessage;
                                });
                                ScaffoldMessenger.of(sheetContext).showSnackBar(
                                  SnackBar(content: Text(errorMessage)),
                                );
                              }
                            }
                          },
                    child: Text(isSubmitting
                        ? 'Submitting...'
                        : 'Submit leave request'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (applied != null && mounted) {
      setState(() {
        _requests = _requests.then((items) =>
            [applied, ...items.where((item) => item['id'] != applied['id'])]);
        _historyVersion++;
      });
      _notice('Leave request submitted.');
    }
  }

  Future<void> _cancel(Map<String, dynamic> request) async {
    final requestId = request['id'].toString();
    if (_cancellingRequestId != null) return;
    setState(() => _cancellingRequestId = requestId);
    try {
      final dio = await ApiClient.instance.dio;
      final response = await dio
          .post('/api/v1/engineer/leave-requests/${request['id']}/cancel');
      final responseError = _responseError(response.data);
      if (responseError != null) {
        _notice(responseError);
        return;
      }
      if (response.data is! Map) {
        _notice(
            'Leave cancellation could not be confirmed. Please refresh and try again.');
        return;
      }
      final updatedRequest = Map<String, dynamic>.from(response.data as Map);
      if (mounted) {
        setState(() {
          _requests = _requests.then(
            (items) => items
                .map((item) =>
                    item['id'] == updatedRequest['id'] ? updatedRequest : item)
                .toList(),
          );
          _historyVersion++;
        });
      }
      _notice('Leave request cancelled.');
    } on DioException catch (error) {
      _notice(_apiError(error, 'Unable to cancel leave.'));
    } finally {
      if (mounted) setState(() => _cancellingRequestId = null);
    }
  }

  Future<void> _earlyReturn(Map<String, dynamic> request) async {
    final requestId = request['id'].toString();
    if (_cancellingRequestId != null || _earlyReturnRequestId != null) return;
    final fromDate = DateTime.parse(request['from_date'].toString());
    final toDate = DateTime.parse(request['to_date'].toString());
    final date = await showAppDatePicker(
      context: context,
      initialDate: fromDate,
      firstDate: fromDate,
      lastDate: toDate,
    );
    if (date == null) return;

    setState(() => _earlyReturnRequestId = requestId);
    try {
      final dio = await ApiClient.instance.dio;
      final response = await dio.post(
        '/api/v1/engineer/leave-requests/${request['id']}/return-early',
        data: {'return_date': _isoDate(date)},
      );
      final responseError = _responseError(response.data);
      if (responseError != null) {
        _notice(responseError);
        return;
      }
      if (response.data is! Map) {
        _notice(
            'Early-return request could not be confirmed. Please refresh and try again.');
        return;
      }
      final updatedRequest = Map<String, dynamic>.from(response.data as Map);
      if (mounted) {
        setState(() {
          _requests = _requests.then(
            (items) => items
                .map((item) =>
                    item['id'] == updatedRequest['id'] ? updatedRequest : item)
                .toList(),
          );
          _historyVersion++;
        });
      }
      _notice('Early-return request submitted.');
    } on DioException catch (error) {
      _notice(_apiError(error, 'Unable to request early return.'));
    } finally {
      if (mounted) setState(() => _earlyReturnRequestId = null);
    }
  }

  String _apiError(DioException error, String fallback) {
    return _responseError(error.response?.data) ?? fallback;
  }

  String? _responseError(Object? data) {
    if (data is! Map) return null;

    final detail = data['detail'];
    if (detail is String && detail.trim().isNotEmpty) return detail;

    final error = data['error'];
    if (error is Map) {
      final message = error['message'];
      if (message is String && message.trim().isNotEmpty) return message;
    }

    final message = data['message'];
    if (message is String && message.trim().isNotEmpty) return message;
    return null;
  }

  String _displayStatus(Map<String, dynamic> item) {
    final status = item['status'].toString();
    final days = List<dynamic>.from(item['days'] as List? ?? const []);
    final hasCancelled =
        days.any((day) => day is Map && day['state'] == 'CANCELLED');
    final hasLop =
        days.any((day) => day is Map && day['state'] == 'APPROVED_LOP');
    if (status == 'CANCELLATION_REQUESTED') return 'EARLY RETURN PENDING';
    if (status == 'APPROVED' && hasCancelled && hasLop)
      return 'PARTIALLY RETURNED';
    if (status == 'CANCELLED' &&
        item['cancellation_requested_return_date'] != null &&
        hasCancelled) {
      return 'RETURNED EARLY';
    }
    return status.replaceAll('_', ' ');
  }

  String _dayStateLabel(String state) {
    switch (state) {
      case 'APPROVED_LOP':
        return 'LOP';
      case 'APPROVED_PAID':
        return 'PAID';
      case 'PRESENT_OVERRIDE':
        return 'PRESENT';
      case 'CANCELLED':
        return 'Returned';
      default:
        return state.replaceAll('_', ' ');
    }
  }

  String _formatDate(Object? value) {
    final parsed = DateTime.tryParse(value?.toString() ?? '');
    if (parsed == null) return value?.toString() ?? '';
    return DateFormat(AppConfig.dateFormat).format(parsed);
  }

  String _dateRange(Map<String, dynamic> request) {
    final from = _formatDate(request['from_date']);
    final to = _formatDate(request['to_date']);
    return from == to ? from : '$from - $to';
  }

  ({Color bg, Color fg}) _statusBadgeColors(String displayStatus) {
    final upper = displayStatus.toUpperCase();
    if (upper.contains('PENDING')) {
      return (bg: const Color(0xFFFEF3C7), fg: const Color(0xFFB45309));
    }
    if (upper.contains('REJECTED')) {
      return (bg: const Color(0xFFFEE2E2), fg: const Color(0xFFB91C1C));
    }
    if (upper.contains('RETURNED') || upper == 'CANCELLED') {
      return (bg: const Color(0xFFF1F5F9), fg: const Color(0xFF475569));
    }
    return (bg: const Color(0xFFE8F7EE), fg: const Color(0xFF18794E));
  }

  void _notice(String text) {
    if (mounted)
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDark ? colors.surface : const Color(0xFFF6F8FC),
      appBar: AppBar(
        title: const Text('Leave Management'),
        actions: [
          IconButton(
            icon: Badge(
              isLabelVisible: _yearFilter != null,
              child: const Icon(Icons.filter_alt_outlined),
            ),
            tooltip: 'Filter leave requests',
            onPressed: _openYearFilter,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => unawaited(_openApplyLeaveSheet()),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Apply Leave'),
      ),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        key: ValueKey(_historyVersion),
        future: _requests,
        builder: (context, snapshot) {
          final items = snapshot.data ?? const <Map<String, dynamic>>[];
          final visibleItems = _yearFilter == null
              ? items
              : items
                  .where((item) =>
                      DateTime.tryParse(item['from_date']?.toString() ?? '')
                          ?.year ==
                      _yearFilter)
                  .toList();
          return RefreshIndicator(
            onRefresh: _reload,
            color: colors.primary,
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                  sliver: SliverList(
                    delegate: SliverChildListDelegate([
                      _LeavePageIntro(count: visibleItems.length),
                      const SizedBox(height: 20),
                      if (snapshot.connectionState != ConnectionState.done)
                        const Padding(
                          padding: EdgeInsets.only(top: 56),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else if (snapshot.hasError)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 24),
                          child: ErrorStateView(
                            message: ErrorHandler.isOfflineError(snapshot.error)
                                ? 'Leave requests are unavailable while you are offline. Connect to the internet and try again.'
                                : 'Leave requests could not be loaded. Please try again.',
                            isOffline:
                                ErrorHandler.isOfflineError(snapshot.error),
                            onRetry: _reload,
                          ),
                        )
                      else if (visibleItems.isEmpty)
                        _LeaveStatusCard(
                          icon: Icons.event_available_outlined,
                          title: _yearFilter == null
                              ? 'No leave requests yet'
                              : 'No leave requests for $_yearFilter',
                          message: _yearFilter == null
                              ? 'Submit a leave request anytime and track approval status and day-wise details here.'
                              : 'Try another year or clear the year filter to show all requests.',
                          actionLabel: _yearFilter == null
                              ? 'Apply for leave'
                              : 'Clear filter',
                          actionIcon: _yearFilter == null
                              ? Icons.add_rounded
                              : Icons.filter_alt_off_outlined,
                          onAction: _yearFilter == null
                              ? _openApplyLeaveSheet
                              : () async => setState(
                                  () => _yearFilter = null),
                        )
                      else
                        ...visibleItems.map((item) {
                          final status = item['status'].toString();
                          final days = List<dynamic>.from(
                              item['days'] as List? ?? const []);
                          final hasCancelledDay = days.any((day) =>
                              day is Map && day['state'] == 'CANCELLED');
                          final now = DateTime.now();
                          final today = DateTime(now.year, now.month, now.day);
                          final fromDate =
                              DateTime.parse(item['from_date'].toString());
                          final toDate =
                              DateTime.parse(item['to_date'].toString());
                          final leaveHasNotStarted = today.isBefore(fromDate);
                          final leaveIsInProgress = !today.isBefore(fromDate) &&
                              !today.isAfter(toDate);
                          final canCancel = (status == 'PENDING' ||
                                  (status == 'APPROVED' && !hasCancelledDay)) &&
                              leaveHasNotStarted;
                          final canReturnEarly = status == 'APPROVED' &&
                              !hasCancelledDay &&
                              leaveIsInProgress;
                          final displayStatus = _displayStatus(item);
                          final badgeColors = _statusBadgeColors(displayStatus);
                          final requestId = item['id'].toString();
                          final isExpanded =
                              _expandedRequestIds.contains(requestId);
                          final isCancelling =
                              _cancellingRequestId == requestId;
                          final isRequestingEarlyReturn =
                              _earlyReturnRequestId == requestId;
                          final isActionInProgress =
                              isCancelling || isRequestingEarlyReturn;

                          return Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Card(
                              elevation: 0,
                              color: isDark
                                  ? colors.surfaceContainerLow
                                  : Colors.white,
                              clipBehavior: Clip.antiAlias,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(18),
                                side: BorderSide(
                                    color: colors.outlineVariant
                                        .withValues(alpha: 0.55)),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    InkWell(
                                      borderRadius: BorderRadius.circular(12),
                                      onTap: () => setState(() {
                                        if (isExpanded) {
                                          _expandedRequestIds.remove(requestId);
                                        } else {
                                          _expandedRequestIds.add(requestId);
                                        }
                                      }),
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Container(
                                            width: 44,
                                            height: 44,
                                            decoration: BoxDecoration(
                                              color: colors.primaryContainer,
                                              borderRadius:
                                                  BorderRadius.circular(13),
                                            ),
                                            child: Icon(
                                                Icons.event_note_outlined,
                                                color: colors.primary),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  _dateRange(item),
                                                  style: theme
                                                      .textTheme.titleSmall
                                                      ?.copyWith(
                                                          fontWeight:
                                                              FontWeight.w800),
                                                ),
                                                const SizedBox(height: 3),
                                                Text(
                                                  '${days.length} day${days.length == 1 ? '' : 's'}  •  ${isExpanded ? 'Hide details' : 'Tap for details'}',
                                                  style: theme
                                                      .textTheme.bodySmall
                                                      ?.copyWith(
                                                    color:
                                                        colors.onSurfaceVariant,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.end,
                                            children: [
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 9,
                                                        vertical: 5),
                                                decoration: BoxDecoration(
                                                  color: badgeColors.bg,
                                                  borderRadius:
                                                      BorderRadius.circular(20),
                                                ),
                                                child: Text(
                                                  displayStatus,
                                                  style: TextStyle(
                                                    color: badgeColors.fg,
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w800,
                                                    letterSpacing: 0.6,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(height: 6),
                                              Icon(
                                                isExpanded
                                                    ? Icons
                                                        .keyboard_arrow_up_rounded
                                                    : Icons
                                                        .keyboard_arrow_down_rounded,
                                                size: 20,
                                                color: colors.onSurfaceVariant,
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                    if ((item['reason']
                                                ?.toString()
                                                .trim()
                                                .isNotEmpty ??
                                            false) &&
                                        !isExpanded) ...[
                                      const SizedBox(height: 12),
                                      Row(
                                        children: [
                                          Icon(Icons.notes_rounded,
                                              size: 15,
                                              color: colors.onSurfaceVariant),
                                          const SizedBox(width: 7),
                                          Expanded(
                                            child: Text(
                                              item['reason'].toString().trim(),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: theme.textTheme.bodySmall
                                                  ?.copyWith(
                                                      color: colors
                                                          .onSurfaceVariant),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                    if (canCancel || canReturnEarly)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 14),
                                        child: SizedBox(
                                          width: double.infinity,
                                          child: OutlinedButton.icon(
                                            style: OutlinedButton.styleFrom(
                                              foregroundColor: canCancel
                                                  ? colors.error
                                                  : colors.primary,
                                              side: BorderSide(
                                                color: (canCancel
                                                        ? colors.error
                                                        : colors.primary)
                                                    .withValues(alpha: 0.45),
                                              ),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      vertical: 10),
                                            ),
                                            onPressed: isActionInProgress
                                                ? null
                                                : () => canCancel
                                                    ? _cancel(item)
                                                    : _earlyReturn(item),
                                            icon: Icon(
                                              canCancel
                                                  ? Icons.close_rounded
                                                  : Icons
                                                      .keyboard_return_rounded,
                                              size: 18,
                                            ),
                                            label: Text(
                                              isCancelling
                                                  ? 'Cancelling...'
                                                  : isRequestingEarlyReturn
                                                      ? 'Submitting...'
                                                      : canCancel
                                                          ? 'Cancel request'
                                                          : 'Return early',
                                            ),
                                          ),
                                        ),
                                      ),
                                    if (isExpanded) ...[
                                      const SizedBox(height: 14),
                                      Divider(
                                          height: 1,
                                          color: colors.outlineVariant
                                              .withValues(alpha: 0.55)),
                                      const SizedBox(height: 12),
                                      Text(
                                        'Reason',
                                        style: theme.textTheme.labelMedium
                                            ?.copyWith(
                                          fontWeight: FontWeight.w800,
                                          color: colors.onSurfaceVariant,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        item['reason']?.toString() ?? '',
                                        style: theme.textTheme.bodyMedium,
                                      ),
                                      if (days.isNotEmpty) ...[
                                        const SizedBox(height: 12),
                                        Container(
                                          padding: const EdgeInsets.all(12),
                                          decoration: BoxDecoration(
                                            color: isDark
                                                ? colors.surfaceContainerHighest
                                                    .withValues(alpha: 0.4)
                                                : const Color(0xFFF8FAFC),
                                            borderRadius:
                                                BorderRadius.circular(12),
                                            border: Border.all(
                                              color: colors.outlineVariant
                                                  .withValues(alpha: 0.45),
                                            ),
                                          ),
                                          child: Column(
                                            children: days
                                                .whereType<Map>()
                                                .map((day) {
                                              final stateStr = _dayStateLabel(
                                                  day['state'].toString());
                                              return Padding(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        vertical: 4),
                                                child: Row(
                                                  children: [
                                                    Icon(
                                                      Icons
                                                          .calendar_today_outlined,
                                                      size: 14,
                                                      color: colors
                                                          .onSurfaceVariant,
                                                    ),
                                                    const SizedBox(width: 8),
                                                    Expanded(
                                                      child: Text(
                                                        _formatDate(
                                                            day['leave_date']),
                                                        style: theme
                                                            .textTheme.bodySmall
                                                            ?.copyWith(
                                                          fontWeight:
                                                              FontWeight.w600,
                                                        ),
                                                      ),
                                                    ),
                                                    Text(
                                                      stateStr,
                                                      style: theme
                                                          .textTheme.labelSmall
                                                          ?.copyWith(
                                                        color: colors.primary,
                                                        fontWeight:
                                                            FontWeight.w800,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              );
                                            }).toList(),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          );
                        }),
                    ]),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _LeavePageIntro extends StatelessWidget {
  const _LeavePageIntro({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colors.primary,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: colors.onPrimary.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(Icons.event_note_outlined, color: colors.onPrimary),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Your leave requests',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: colors.onPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 4),
                Text(
                  count == 0
                      ? 'Apply for leave and track approvals here.'
                      : '$count leave request${count == 1 ? '' : 's'} in your history.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colors.onPrimary.withValues(alpha: 0.84),
                      ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LeaveStatusCard extends StatelessWidget {
  const _LeaveStatusCard({
    required this.icon,
    required this.title,
    required this.message,
    required this.actionLabel,
    required this.onAction,
    this.actionIcon = Icons.refresh_rounded,
  });

  final IconData icon;
  final String title;
  final String message;
  final String actionLabel;
  final IconData actionIcon;
  final Future<void> Function() onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: isDark ? colors.surfaceContainerLow : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border:
            Border.all(color: colors.outlineVariant.withValues(alpha: 0.55)),
      ),
      child: Column(
        children: [
          Icon(icon, size: 42, color: colors.primary),
          const SizedBox(height: 14),
          Text(title,
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Text(
            message,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
              onPressed: onAction,
              icon: Icon(actionIcon),
              label: Text(actionLabel)),
        ],
      ),
    );
  }
}
