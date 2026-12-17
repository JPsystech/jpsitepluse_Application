import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:sitepulse_engineer/core/error/error_handler.dart';
import 'package:sitepulse_engineer/core/network/api_client.dart';
import 'package:sitepulse_engineer/shared/widgets/app_date_picker.dart';
import 'package:sitepulse_engineer/shared/widgets/app_file_upload_card.dart';
import 'package:sitepulse_engineer/shared/widgets/app_form_fields.dart';
import 'package:sitepulse_engineer/shared/widgets/error_state_view.dart';

class SignedAttendanceSheetsScreen extends StatefulWidget {
  const SignedAttendanceSheetsScreen({super.key});

  @override
  State<SignedAttendanceSheetsScreen> createState() =>
      _SignedAttendanceSheetsScreenState();
}

class _SignedAttendanceSheetsScreenState
    extends State<SignedAttendanceSheetsScreen> {
  final _remarks = TextEditingController();
  DateTime _month = _currentMonth();
  DateTime _latestUploadableMonth = _currentMonth();
  List<Map<String, dynamic>> _projects = [];
  List<Map<String, dynamic>> _sheets = [];
  String? _projectId;
  PlatformFile? _file;
  bool _loading = true;
  String? _loadError;
  bool _loadErrorIsOffline = false;
  int? _yearFilter;
  bool _saving = false;
  String? _withdrawingSheetId;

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
    _yearFilter = null;
    _load();
  }

  @override
  void dispose() {
    _remarks.dispose();
    super.dispose();
  }

  void _notice(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  String _uploadErrorMessage(DioException error) {
    final data = error.response?.data;
    if (data is Map) {
      final detail = data['detail'] ??
          data['message'] ??
          (data['error'] is Map ? data['error']['message'] : null);
      if (detail is String && detail.trim().isNotEmpty) return detail.trim();
      if (detail is List && detail.isNotEmpty) {
        final messages = detail
            .map((item) => item is Map && item['msg'] != null
                ? item['msg'].toString()
                : item.toString())
            .where((message) => message.trim().isNotEmpty);
        if (messages.isNotEmpty) return messages.join('\n');
      }
    }
    final statusCode = error.response?.statusCode;
    return statusCode == null
        ? 'Upload could not reach the server. Please check your connection and try again.'
        : 'Upload failed (HTTP $statusCode). Please try again.';
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
      _loadErrorIsOffline = false;
    });
    try {
      final dio = await ApiClient.instance.dio;
      final eligibilityResponse = await dio
          .get('/api/v1/engineer/signed-attendance-sheets/upload-eligibility');
      final latestMonth = _monthFromApi(
        eligibilityResponse.data is Map
            ? eligibilityResponse.data['latest_uploadable_month']
            : null,
      );
      if (latestMonth != null) {
        _latestUploadableMonth = latestMonth;
        if (_month.isAfter(latestMonth)) _month = latestMonth;
      }
      final responses = await Future.wait([
        dio.get('/api/v1/engineer/signed-attendance-sheets'),
        dio.get(
          '/api/v1/engineer/signed-attendance-sheets/eligible-projects',
          queryParameters: {'attendance_month': _monthKey},
        ),
      ]);
      if (!mounted) return;
      setState(() {
        _sheets = (responses[0].data as List)
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
        _projects = (responses[1].data as List)
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
        if (!_projects.any((project) => project['id'] == _projectId))
          _projectId = null;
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
    final picked = await showAppDatePicker(
      context: context,
      initialDate: _month,
      firstDate: DateTime(2020),
      lastDate: DateTime(
          _latestUploadableMonth.year, _latestUploadableMonth.month + 1, 0),
    );
    if (picked == null) return;
    _month = DateTime(picked.year, picked.month);
    await _load();
  }

  Future<void> _chooseFile() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png'],
      withData: true,
    );
    if (picked == null) return;
    final file = picked.files.single;
    if (file.size > 10 * 1024 * 1024)
      return _notice('Files must be 10 MB or smaller.');
    setState(() => _file = file);
  }

  Future<void> _takePhoto() async {
    try {
      final photo = await ImagePicker().pickImage(
        source: ImageSource.camera,
        imageQuality: 80,
        maxWidth: 1800,
        maxHeight: 1800,
      );
      if (photo == null) return;

      final bytes = await photo.readAsBytes();
      if (bytes.length > 10 * 1024 * 1024) {
        _notice('Photos must be 10 MB or smaller. Please take a clearer, closer photo.');
        return;
      }
      final filename = photo.name.trim().isEmpty ? 'signed-attendance-sheet.jpg' : photo.name;
      setState(() => _file = PlatformFile(name: filename, size: bytes.length, bytes: bytes));
    } catch (_) {
      _notice('Unable to open the camera. Please check camera permission and try again.');
    }
  }

  Future<void> _selectUploadSource() async {
    final source = await showModalBottomSheet<_SignedSheetUploadSource>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.camera_alt_outlined),
              title: const Text('Take photo'),
              subtitle: const Text('Capture the signed sheet with your camera'),
              onTap: () => Navigator.of(sheetContext).pop(_SignedSheetUploadSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.attach_file_rounded),
              title: const Text('Choose file'),
              subtitle: const Text('PDF, JPG, JPEG, or PNG up to 10 MB'),
              onTap: () => Navigator.of(sheetContext).pop(_SignedSheetUploadSource.files),
            ),
          ],
        ),
      ),
    );
    if (!mounted || source == null) return;
    if (source == _SignedSheetUploadSource.camera) {
      await _takePhoto();
    } else {
      await _chooseFile();
    }
  }

  Future<bool> _upload() async {
    if (_projectId == null || _file?.bytes == null) {
      _notice('Choose an assigned project and a signed file.');
      return false;
    }
    setState(() => _saving = true);
    try {
      final ext = _file!.name.split('.').last.toLowerCase();
      final contentType = ext == 'pdf'
          ? 'application/pdf'
          : ext == 'png'
              ? 'image/png'
              : 'image/jpeg';
      final dio = await ApiClient.instance.dio;
      await dio.post(
        '/api/v1/engineer/signed-attendance-sheets',
        data: FormData.fromMap({
          'project_id': _projectId,
          'attendance_month': _monthKey,
          'remarks': _remarks.text.trim(),
          'file': MultipartFile.fromBytes(
            _file!.bytes! as Uint8List,
            filename: _file!.name,
            contentType: DioMediaType.parse(contentType),
          ),
        }),
      );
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

  Future<void> _withdrawSheet(Map<String, dynamic> sheet) async {
    final sheetId = sheet['id']?.toString();
    if (sheetId == null || sheetId.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Withdraw signed sheet?'),
        content: const Text(
          'This removes the sheet from admin review so you can submit the correct project, month, or file. Your withdrawal remains in the record history.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep sheet'),
          ),
          FilledButton.tonal(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Withdraw'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _withdrawingSheetId = sheetId);
    try {
      final dio = await ApiClient.instance.dio;
      await dio.post('/api/v1/engineer/signed-attendance-sheets/$sheetId/withdraw');
      if (!mounted) return;
      _notice('Signed sheet withdrawn. You can now upload the correct sheet.');
      await _load();
    } on DioException catch (error) {
      _notice(_uploadErrorMessage(error));
    } finally {
      if (mounted) setState(() => _withdrawingSheetId = null);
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
        builder: (sheetContext, setSheetState) => SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
              24, 8, 24, 24 + MediaQuery.of(sheetContext).viewInsets.bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Upload signed attendance sheet',
                style: Theme.of(sheetContext)
                    .textTheme
                    .titleLarge
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                'Select the attendance month and assigned project, then attach the client-signed sheet.',
                style: Theme.of(sheetContext).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(sheetContext).colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 20),
              AppPickerField(
                label: 'Attendance month',
                value: DateFormat('MMMM yyyy').format(_month),
                enabled: !_saving,
                onTap: () async {
                  await _chooseMonth();
                  setSheetState(() {});
                },
              ),
              const SizedBox(height: 12),
              AppDropdownField<String>(
                value: _projectId,
                label: 'Assigned project',
                errorText: projectError,
                items: _projects
                    .map(
                      (project) => DropdownMenuItem(
                        value: '${project['id']}',
                        child: Text(
                          '${project['project_name']} - ${project['site_name']}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                enabled: !_saving,
                onChanged: (value) => setSheetState(() {
                  _projectId = value;
                  projectError = null;
                }),
              ),
              const SizedBox(height: 12),
              AppFileUploadCard(
                uploadLabel: 'Tap to Upload Client-Signed Sheet',
                supportText: 'Supports PDF, JPG, JPEG, PNG up to 10 MB',
                fileName: _file?.name,
                fileSizeBytes: _file?.size,
                enabled: !_saving,
                onTap: () async {
                  await _selectUploadSource();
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
                    style: TextStyle(
                        color: Theme.of(sheetContext).colorScheme.error,
                        fontSize: 12),
                  ),
                ),
              const SizedBox(height: 12),
              AppTextArea(
                  label: 'Remarks (optional)',
                  controller: _remarks,
                  enabled: !_saving),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton(
                    onPressed:
                        _saving ? null : () => Navigator.of(sheetContext).pop(),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed: _saving
                        ? null
                        : () async {
                            if (_projectId == null || _file?.bytes == null) {
                              setSheetState(() {
                                projectError = _projectId == null
                                    ? 'Choose an assigned project.'
                                    : null;
                                fileError = _file?.bytes == null
                                    ? 'Attach the client-signed sheet.'
                                    : null;
                              });
                              return;
                            }
                            setSheetState(() {});
                            if (await _upload() && sheetContext.mounted) {
                              Navigator.of(sheetContext).pop();
                            } else if (sheetContext.mounted) {
                              setSheetState(() {});
                            }
                          },
                    child:
                        Text(_saving ? 'Uploading...' : 'Upload signed sheet'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatMonth(dynamic value) {
    final raw = value?.toString() ?? '';
    final parsed = DateTime.tryParse(raw.length == 7 ? '$raw-01' : raw);
    if (parsed == null) return raw;
    return DateFormat('MMMM yyyy').format(parsed);
  }

  DateTime? _sheetMonth(Map<String, dynamic> sheet) {
    final raw = sheet['attendance_month']?.toString() ?? '';
    return DateTime.tryParse(raw.length == 7 ? '$raw-01' : raw);
  }

  List<int> get _availableYears {
    final years = <int>{
      DateTime.now().year,
      ..._sheets
          .map(_sheetMonth)
          .whereType<DateTime>()
          .map((month) => month.year),
    };
    if (_yearFilter != null) {
      years.add(_yearFilter!);
    }
    return years.toList()..sort((left, right) => right.compareTo(left));
  }

  List<Map<String, dynamic>> get _visibleSheets => _yearFilter == null
      ? _sheets
      : _sheets
          .where((sheet) => _sheetMonth(sheet)?.year == _yearFilter)
          .toList();

  Future<void> _openYearFilter() async {
    final years = _availableYears;
    int? draftYear =
        _yearFilter != null && years.contains(_yearFilter) ? _yearFilter : null;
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
              Text('Filter signed sheets',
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
                  ...years.map((year) => DropdownMenuItem<int?>(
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final visibleSheets = _visibleSheets;

    return Scaffold(
      backgroundColor: isDark ? colors.surface : const Color(0xFFF6F8FC),
      appBar: AppBar(
        title: const Text('Signed Attendance Sheets'),
        actions: [
          IconButton(
            icon: Badge(
              isLabelVisible: _yearFilter != null,
              child: const Icon(Icons.filter_alt_outlined),
            ),
            tooltip: 'Filter signed sheets',
            onPressed: _loading ? null : _openYearFilter,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _loading ? null : _openUploadSheet,
        icon: const Icon(Icons.upload_file_rounded),
        label: const Text('Upload Sheet'),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        color: colors.primary,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  _SignSheetIntro(count: visibleSheets.length),
                  const SizedBox(height: 20),
                  if (_loading)
                    const Padding(
                      padding: EdgeInsets.only(top: 56),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (_loadError != null && _sheets.isEmpty)
                    ErrorStateView(
                      message: _loadError!,
                      isOffline: _loadErrorIsOffline,
                      onRetry: _load,
                    )
                  else if (_sheets.isEmpty)
                    _SignSheetStatusCard(
                      icon: Icons.fact_check_outlined,
                      title: 'No signed sheets yet',
                      message:
                          'Upload your monthly client-signed attendance sheets here to track review and verification status.',
                      actionLabel: 'Upload sheet',
                      actionIcon: Icons.upload_file_rounded,
                      onAction: _openUploadSheet,
                    )
                  else if (visibleSheets.isEmpty)
                    _SignSheetStatusCard(
                      icon: Icons.filter_alt_off_outlined,
                      title: _yearFilter == null ? 'No signed sheets yet' : 'No sheets for $_yearFilter',
                      message:
                          _yearFilter == null ? 'Upload your monthly client-signed attendance sheets here to track review and verification status.' : 'Try another year or clear the year filter to show all signed sheets.',
                      actionLabel: _yearFilter == null ? 'Upload sheet' : 'Clear filter',
                      actionIcon: Icons.filter_alt_off_outlined,
                      onAction: _yearFilter == null ? _openUploadSheet : () async => setState(() => _yearFilter = null),
                    )
                  else
                    ...visibleSheets.map(
                      (sheet) => Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: _SignedSheetCard(
                          projectName:
                              sheet['project_name']?.toString() ?? 'Project',
                          attendanceMonth:
                              _formatMonth(sheet['attendance_month']),
                          version: sheet['version']?.toString() ?? '1',
                          filename: sheet['original_filename']?.toString() ??
                              'Signed sheet',
                          status: sheet['status']?.toString() ?? 'PENDING',
                          adminRemarks: sheet['admin_remarks']?.toString(),
                          canWithdraw: sheet['is_current'] == true &&
                              sheet['status']?.toString().toUpperCase() ==
                                  'PENDING',
                          withdrawing: _withdrawingSheetId ==
                              sheet['id']?.toString(),
                          onWithdraw: () => _withdrawSheet(sheet),
                        ),
                      ),
                    ),
                ]),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _SignedSheetUploadSource { camera, files }

class _SignSheetIntro extends StatelessWidget {
  const _SignSheetIntro({required this.count});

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
            child: Icon(Icons.fact_check_outlined, color: colors.onPrimary),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Signed attendance sheets',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: colors.onPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 4),
                Text(
                  count == 0
                      ? 'Upload monthly signed sheets for admin review.'
                      : '$count signed sheet${count == 1 ? '' : 's'} uploaded and tracked.',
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

class _SignedSheetCard extends StatelessWidget {
  const _SignedSheetCard({
    required this.projectName,
    required this.attendanceMonth,
    required this.version,
    required this.filename,
    required this.status,
    this.adminRemarks,
    required this.canWithdraw,
    required this.withdrawing,
    required this.onWithdraw,
  });

  final String projectName;
  final String attendanceMonth;
  final String version;
  final String filename;
  final String status;
  final String? adminRemarks;
  final bool canWithdraw;
  final bool withdrawing;
  final Future<void> Function() onWithdraw;

  ({Color bg, Color fg}) _badgeColors() {
    final upper = status.toUpperCase();
    if (upper.contains('APPROV') ||
        upper.contains('VERIF') ||
        upper.contains('MATCH')) {
      return (bg: const Color(0xFFE8F7EE), fg: const Color(0xFF18794E));
    }
    if (upper.contains('REJECT') || upper.contains('DISCREP')) {
      return (bg: const Color(0xFFFEE2E2), fg: const Color(0xFFB91C1C));
    }
    if (upper.contains('PENDING') ||
        upper.contains('UPLOAD') ||
        upper.contains('SUBMIT')) {
      return (bg: const Color(0xFFFEF3C7), fg: const Color(0xFFB45309));
    }
    return (bg: const Color(0xFFF1F5F9), fg: const Color(0xFF475569));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final badge = _badgeColors();
    final isPdf = filename.toLowerCase().endsWith('.pdf');
    final cleanStatus = status.replaceAll('_', ' ').toUpperCase();

    return Card(
      elevation: 0,
      color: isDark ? colors.surfaceContainerLow : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.55)),
      ),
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
                  decoration: BoxDecoration(
                    color: colors.primaryContainer,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Icon(
                    isPdf
                        ? Icons.picture_as_pdf_outlined
                        : Icons.image_outlined,
                    color: colors.primary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        projectName,
                        style: theme.textTheme.titleSmall
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '$attendanceMonth  •  v$version',
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: colors.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                  decoration: BoxDecoration(
                    color: badge.bg,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    cleanStatus,
                    style: TextStyle(
                      color: badge.fg,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.6,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Icon(Icons.insert_drive_file_outlined,
                    size: 15, color: colors.onSurfaceVariant),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    filename,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: colors.onSurfaceVariant),
                  ),
                ),
              ],
            ),
            if (adminRemarks != null && adminRemarks!.trim().isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                  color: isDark
                      ? colors.surfaceContainerHighest.withValues(alpha: 0.45)
                      : const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                      color: colors.outlineVariant.withValues(alpha: 0.45)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.comment_outlined,
                        size: 15, color: colors.onSurfaceVariant),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Admin: ${adminRemarks!.trim()}',
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: colors.onSurface, height: 1.35),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (canWithdraw) ...[
              const SizedBox(height: 14),
              Align(
                alignment: Alignment.centerRight,
                child: OutlinedButton.icon(
                  onPressed: withdrawing ? null : onWithdraw,
                  icon: withdrawing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.undo_rounded),
                  label: Text(withdrawing ? 'Withdrawing...' : 'Withdraw'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SignSheetStatusCard extends StatelessWidget {
  const _SignSheetStatusCard({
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
