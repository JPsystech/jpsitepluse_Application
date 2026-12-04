import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:sitepulse_engineer/core/error/error_handler.dart';
import 'package:sitepulse_engineer/core/network/api_client.dart';
import 'package:sitepulse_engineer/shared/widgets/app_form_fields.dart';
import 'package:sitepulse_engineer/shared/widgets/app_date_picker.dart';
import 'package:sitepulse_engineer/shared/widgets/app_file_upload_card.dart';
import 'package:sitepulse_engineer/shared/widgets/error_state_view.dart';

class SignedAttendanceSheetsScreen extends StatefulWidget {
  const SignedAttendanceSheetsScreen({super.key});

  @override
  State<SignedAttendanceSheetsScreen> createState() => _SignedAttendanceSheetsScreenState();
}

class _SignedAttendanceSheetsScreenState extends State<SignedAttendanceSheetsScreen> {
  final _remarks = TextEditingController();
  DateTime _month = _currentMonth();
  DateTime _latestUploadableMonth = _currentMonth();
  List<Map<String, dynamic>> _projects = [];
  List<Map<String, dynamic>> _sheets = [];
  String? _projectId;
  PlatformFile? _file;
  bool _loading = true;
  bool _saving = false;
  String? _loadError;
  var _loadErrorIsOffline = false;

  String get _monthKey => DateFormat('yyyy-MM').format(_month);

  static DateTime _currentMonth() {
    final now = DateTime.now();
    return DateTime(now.year, now.month);
  }

  static DateTime? _monthFromApi(dynamic value) {
    if (value is! String) return null;
    final parsed = DateTime.tryParse(value);
    return parsed == null ? null : DateTime(parsed.year, parsed.month);
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _remarks.dispose();
    super.dispose();
  }

  void _notice(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  String _uploadErrorMessage(DioException error) {
    final data = error.response?.data;
    if (data is Map) {
      final detail = data['detail'] ?? data['message'] ?? (data['error'] is Map ? data['error']['message'] : null);
      if (detail is String && detail.trim().isNotEmpty) return detail.trim();
      if (detail is List && detail.isNotEmpty) {
        final messages = detail.map((item) => item is Map && item['msg'] != null ? item['msg'].toString() : item.toString()).where((message) => message.trim().isNotEmpty);
        if (messages.isNotEmpty) return messages.join('\n');
      }
    }
    final statusCode = error.response?.statusCode;
    return statusCode == null ? 'Upload could not reach the server. Please check your connection and try again.' : 'Upload failed (HTTP $statusCode). Please try again.';
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
      _loadErrorIsOffline = false;
    });
    try {
      final dio = await ApiClient.instance.dio;
      final eligibilityResponse = await dio.get('/api/v1/engineer/signed-attendance-sheets/upload-eligibility');
      final latestMonth = _monthFromApi(eligibilityResponse.data is Map ? eligibilityResponse.data['latest_uploadable_month'] : null);
      if (latestMonth != null) {
        _latestUploadableMonth = latestMonth;
        if (_month.isAfter(latestMonth)) _month = latestMonth;
      }
      final responses = await Future.wait([
        dio.get('/api/v1/engineer/signed-attendance-sheets'),
        dio.get('/api/v1/engineer/signed-attendance-sheets/eligible-projects', queryParameters: {'attendance_month': _monthKey}),
      ]);
      if (!mounted) return;
      setState(() {
        _sheets = (responses[0].data as List).whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList();
        _projects = (responses[1].data as List).whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList();
        if (!_projects.any((project) => project['id'] == _projectId)) _projectId = null;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _loadErrorIsOffline = ErrorHandler.isOfflineError(error);
          _loadError = _loadErrorIsOffline
              ? 'Signed attendance sheets are unavailable while you are offline. Connect to the internet and try again.'
              : 'Signed attendance sheets could not be loaded. Please try again.';
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _chooseMonth() async {
    final picked = await showAppDatePicker(context: context, initialDate: _month, firstDate: DateTime(2020), lastDate: DateTime(_latestUploadableMonth.year, _latestUploadableMonth.month + 1, 0));
    if (picked == null) return;
    _month = DateTime(picked.year, picked.month);
    await _load();
  }

  Future<void> _chooseFile() async {
    final picked = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png'], withData: true);
    if (picked == null) return;
    final file = picked.files.single;
    if (file.size > 10 * 1024 * 1024) return _notice('Files must be 10 MB or smaller.');
    setState(() => _file = file);
  }

  Future<bool> _upload() async {
    if (_projectId == null || _file?.bytes == null) {
      _notice('Choose an assigned project and a signed file.');
      return false;
    }
    setState(() => _saving = true);
    try {
      final ext = _file!.name.split('.').last.toLowerCase();
      final contentType = ext == 'pdf' ? 'application/pdf' : ext == 'png' ? 'image/png' : 'image/jpeg';
      final dio = await ApiClient.instance.dio;
      await dio.post('/api/v1/engineer/signed-attendance-sheets', data: FormData.fromMap({
        'project_id': _projectId,
        'attendance_month': _monthKey,
        'remarks': _remarks.text.trim(),
        'file': MultipartFile.fromBytes(_file!.bytes! as Uint8List, filename: _file!.name, contentType: DioMediaType.parse(contentType)),
      }));
      if (!mounted) return false;
      _remarks.clear();
      setState(() => _file = null);
      _notice('Signed attendance sheet uploaded for verification.');
      await _load();
      return true;
    } on DioException catch (error) {
      _notice(_uploadErrorMessage(error));
      return false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openUploadSheet() async {
    String? projectError;
    String? fileError;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) => Padding(
          padding: EdgeInsets.fromLTRB(24, 8, 24, 24 + MediaQuery.of(sheetContext).viewInsets.bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Upload signed attendance sheet', style: Theme.of(sheetContext).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Text('Select the attendance month and assigned project, then attach the client-signed sheet.', style: Theme.of(sheetContext).textTheme.bodyMedium?.copyWith(color: Theme.of(sheetContext).colorScheme.onSurfaceVariant)),
              const SizedBox(height: 20),
              AppPickerField(
                label: 'Attendance month',
                value: DateFormat('MMMM yyyy').format(_month),
                enabled: !_saving,
                onTap: () async { await _chooseMonth(); setSheetState(() {}); },
              ),
              const SizedBox(height: 12),
              AppDropdownField<String>(
                value: _projectId,
                label: 'Assigned project',
                errorText: projectError,
                items: _projects.map((project) => DropdownMenuItem(value: '${project['id']}', child: Text('${project['project_name']} - ${project['site_name']}', overflow: TextOverflow.ellipsis))).toList(),
                enabled: !_saving,
                onChanged: (value) => setSheetState(() { _projectId = value; projectError = null; }),
              ),
              const SizedBox(height: 12),
              AppFileUploadCard(
                uploadLabel: 'Tap to Upload Client-Signed Sheet',
                supportText: 'Supports PDF, JPG, JPEG, PNG up to 10 MB',
                fileName: _file?.name,
                fileSizeBytes: _file?.size,
                enabled: !_saving,
                onTap: () async {
                  await _chooseFile();
                  setSheetState(() {
                    if (_file != null) fileError = null;
                  });
                },
                onClear: () => setSheetState(() {
                  _file = null;
                  fileError = null;
                }),
              ),
              if (fileError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6, left: 12),
                  child: Text(
                    fileError!,
                    style: TextStyle(color: Theme.of(sheetContext).colorScheme.error, fontSize: 12),
                  ),
                ),
              const SizedBox(height: 12),
              AppTextArea(label: 'Remarks (optional)', controller: _remarks, enabled: !_saving),
              const SizedBox(height: 20),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                TextButton(onPressed: _saving ? null : () => Navigator.of(sheetContext).pop(), child: const Text('Cancel')),
                FilledButton(onPressed: _saving ? null : () async {
                  if (_projectId == null || _file?.bytes == null) {
                    setSheetState(() { projectError = _projectId == null ? 'Choose an assigned project.' : null; fileError = _file?.bytes == null ? 'Attach the client-signed sheet.' : null; });
                    return;
                  }
                  setSheetState(() {});
                  if (await _upload() && sheetContext.mounted) Navigator.of(sheetContext).pop();
                  else if (sheetContext.mounted) setSheetState(() {});
                }, child: Text(_saving ? 'Uploading...' : 'Upload signed sheet')),
              ]),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pendingCount = _sheets.where((sheet) => sheet['status']?.toString().toUpperCase() == 'PENDING').length;
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: const Color(0xFFF6F8FC),
      appBar: AppBar(title: const Text('Signed Attendance Sheets')),
      floatingActionButton: FloatingActionButton.extended(
        tooltip: 'Upload signed sheet',
        onPressed: _loading || _loadError != null ? null : _openUploadSheet,
        icon: const Icon(Icons.upload_file_rounded),
        label: const Text('Upload'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _loadError != null
              ? ErrorStateView(
                  message: _loadError!,
                  isOffline: _loadErrorIsOffline,
                  onRetry: _load,
                )
          : RefreshIndicator(
              onRefresh: _load,
              color: colors.primary,
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
                    sliver: SliverList(
                      delegate: SliverChildListDelegate([
                        _SignedSheetsIntro(totalCount: _sheets.length, pendingCount: pendingCount),
                        const SizedBox(height: 24),
                        Text('My uploads', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                        const SizedBox(height: 4),
                        Text('Track every client-signed sheet and its review status.', style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant)),
                        const SizedBox(height: 16),
                        if (_sheets.isEmpty)
                          _SignedSheetsEmptyState(onUpload: _openUploadSheet)
                        else
                          ..._sheets.map((sheet) => Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: _SignedAttendanceSheetCard(sheet: sheet),
                          )),
                      ]),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

class _SignedSheetsIntro extends StatelessWidget {
  const _SignedSheetsIntro({required this.totalCount, required this.pendingCount});

  final int totalCount;
  final int pendingCount;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: colors.primary, borderRadius: BorderRadius.circular(20)),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(color: colors.onPrimary.withValues(alpha: .16), borderRadius: BorderRadius.circular(14)),
            child: Icon(Icons.fact_check_outlined, color: colors.onPrimary),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Attendance sheets', style: Theme.of(context).textTheme.titleMedium?.copyWith(color: colors.onPrimary, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text(
                  totalCount == 0
                      ? 'Upload a client-signed sheet for verification.'
                      : '$totalCount upload${totalCount == 1 ? '' : 's'}${pendingCount == 0 ? ' reviewed' : ' · $pendingCount pending review'}',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.onPrimary.withValues(alpha: .86)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SignedAttendanceSheetCard extends StatelessWidget {
  const _SignedAttendanceSheetCard({required this.sheet});

  final Map<String, dynamic> sheet;

  ({Color foreground, Color background, IconData icon}) _statusStyle() {
    switch (sheet['status']?.toString().toUpperCase()) {
      case 'VERIFIED':
        return (foreground: const Color(0xFF18794E), background: const Color(0xFFE8F7EE), icon: Icons.verified_rounded);
      case 'REJECTED':
        return (foreground: const Color(0xFFBE123C), background: const Color(0xFFFFE4E6), icon: Icons.cancel_outlined);
      default:
        return (foreground: const Color(0xFF9A6700), background: const Color(0xFFFFF3C4), icon: Icons.schedule_rounded);
    }
  }

  String _monthLabel() {
    final month = DateTime.tryParse(sheet['attendance_month']?.toString() ?? '');
    return month == null ? (sheet['attendance_month']?.toString() ?? 'Attendance month') : DateFormat('MMMM yyyy').format(month);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final status = sheet['status']?.toString().toUpperCase() ?? 'PENDING';
    final style = _statusStyle();
    final remarks = sheet['admin_remarks']?.toString().trim();
    final fileName = sheet['original_filename']?.toString() ?? 'Signed attendance sheet';
    return Card(
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: colors.outlineVariant.withValues(alpha: .55))),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(color: colors.primaryContainer, borderRadius: BorderRadius.circular(13)),
                  child: Icon(Icons.description_outlined, color: colors.primary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(sheet['project_name']?.toString() ?? 'Assigned project', maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 3),
                      Text(_monthLabel(), style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                  decoration: BoxDecoration(color: style.background, borderRadius: BorderRadius.circular(20)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(style.icon, size: 13, color: style.foreground), const SizedBox(width: 4), Text(status, style: TextStyle(color: style.foreground, fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: .45))]),
                ),
              ],
            ),
            const SizedBox(height: 15),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: const Color(0xFFF8FAFC), borderRadius: BorderRadius.circular(12)),
              child: Row(children: [Icon(Icons.attach_file_rounded, size: 17, color: colors.onSurfaceVariant), const SizedBox(width: 8), Expanded(child: Text(fileName, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600))), Text('v${sheet['version'] ?? 1}', style: Theme.of(context).textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant))]),
            ),
            if (remarks != null && remarks.isNotEmpty) ...[
              const SizedBox(height: 12),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Icon(Icons.chat_bubble_outline_rounded, size: 16, color: colors.onSurfaceVariant), const SizedBox(width: 8), Expanded(child: Text(remarks, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)))]),
            ],
          ],
        ),
      ),
    );
  }
}

class _SignedSheetsEmptyState extends StatelessWidget {
  const _SignedSheetsEmptyState({required this.onUpload});

  final VoidCallback onUpload;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20), border: Border.all(color: colors.outlineVariant.withValues(alpha: .55))),
      child: Column(
        children: [
          Container(padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: colors.primaryContainer, shape: BoxShape.circle), child: Icon(Icons.upload_file_outlined, size: 36, color: colors.primary)),
          const SizedBox(height: 14),
          Text('No sheets uploaded yet', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Text('Upload a client-signed attendance sheet to send it for verification.', textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant)),
          const SizedBox(height: 18),
          FilledButton.icon(onPressed: onUpload, icon: const Icon(Icons.upload_file_rounded), label: const Text('Upload signed sheet')),
        ],
      ),
    );
  }
}
