import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:sitepulse_engineer/core/error/error_handler.dart';
import 'package:sitepulse_engineer/core/network/api_client.dart';
import 'package:sitepulse_engineer/core/storage/session_store.dart';
import 'package:sitepulse_engineer/shared/widgets/app_form_fields.dart';
import 'package:sitepulse_engineer/shared/widgets/error_state_view.dart';

class TdsCertificatesScreen extends StatefulWidget {
  const TdsCertificatesScreen({super.key});

  @override
  State<TdsCertificatesScreen> createState() => _TdsCertificatesScreenState();
}

class _TdsCertificatesScreenState extends State<TdsCertificatesScreen> {
  late Future<List<dynamic>> _certificates;
  String? _downloadingId;
  int? _yearFilter;

  @override
  void initState() {
    super.initState();
    // No year is selected until the user applies a filter.
    _yearFilter = null;
    _certificates = _load();
  }

  Future<List<dynamic>> _load() async {
    final dio = await ApiClient.instance.dio;
    final response = await dio.get('/api/v1/engineer/tds-certificates');
    return List<dynamic>.from(response.data as List);
  }

  Future<void> _refresh() async {
    final next = _load();
    setState(() {
      _certificates = next;
    });
    await next;
  }

  int? _certificateYear(Map<String, dynamic> certificate) {
    final periodMonth =
        DateTime.tryParse(certificate['period_month']?.toString() ?? '');
    if (periodMonth != null) return periodMonth.year;
    final match = RegExp(r'\d{4}')
        .firstMatch(certificate['financial_year']?.toString() ?? '');
    if (match != null) return int.tryParse(match.group(0)!);
    return DateTime.tryParse(certificate['published_at']?.toString() ?? '')
        ?.year;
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
              Text('Filter tax documents',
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

  Future<void> _download(Map<String, dynamic> certificate) async {
    final certificateId = certificate['id']?.toString();
    if (certificateId == null || certificateId.isEmpty) return;
    setState(() => _downloadingId = certificateId);
    try {
      final dio = await ApiClient.instance.dio;
      final response = await dio
          .get('/api/v1/engineer/tds-certificates/$certificateId/download');
      final url = (response.data as Map)['download_url']?.toString();
      if (url == null || url.isEmpty)
        throw StateError('Download URL unavailable');

      final directory = await getTemporaryDirectory();
      final filename =
          certificate['original_filename']?.toString() ?? 'tds-certificate.pdf';
      final file = File('${directory.path}/$filename');
      await dio.download(
        url,
        file.path,
        options: Options(headers: {
          'Authorization': 'Bearer ${SessionStore.current?.token ?? ''}'
        }),
      );
      if (!mounted) return;
      await Share.shareXFiles([XFile(file.path)], text: 'TDS certificate');
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text(
                  'Unable to download TDS certificate. Please try again.')),
        );
      }
    } finally {
      if (mounted) setState(() => _downloadingId = null);
    }
  }

  String _period(Map<String, dynamic> certificate) {
    final periodMonth =
        DateTime.tryParse(certificate['period_month']?.toString() ?? '');
    if (periodMonth != null) {
      const months = [
        'January',
        'February',
        'March',
        'April',
        'May',
        'June',
        'July',
        'August',
        'September',
        'October',
        'November',
        'December'
      ];
      return '${months[periodMonth.month - 1]} ${periodMonth.year}';
    }
    final year = certificate['financial_year']?.toString() ?? '';
    final quarter = certificate['quarter']?.toString();
    return quarter == null || quarter.isEmpty
        ? 'Financial year $year'
        : 'Financial year $year  •  $quarter';
  }

  String _publishedDate(Map<String, dynamic> certificate) {
    final value = certificate['published_at']?.toString() ?? '';
    final date = DateTime.tryParse(value);
    if (date == null) return 'Available now';
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec'
    ];
    return 'Published ${date.day} ${months[date.month - 1]} ${date.year}';
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: const Color(0xFFF6F8FC),
      appBar: AppBar(
        title: const Text('Tax Documents'),
        actions: [
          IconButton(
            icon: Badge(
              isLabelVisible: _yearFilter != null,
              child: const Icon(Icons.filter_alt_outlined),
            ),
            tooltip: 'Filter tax documents',
            onPressed: _openYearFilter,
          ),
        ],
      ),
      body: FutureBuilder<List<dynamic>>(
        future: _certificates,
        builder: (context, snapshot) {
          final rows = snapshot.data ?? const <dynamic>[];
          final visibleRows = _yearFilter == null
              ? rows
              : rows
                  .where((item) =>
                      _certificateYear(
                          Map<String, dynamic>.from(item as Map)) ==
                      _yearFilter)
                  .toList();
          return RefreshIndicator(
            onRefresh: _refresh,
            color: colors.primary,
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
                  sliver: SliverList(
                    delegate: SliverChildListDelegate([
                      _PageIntro(count: visibleRows.length),
                      const SizedBox(height: 20),
                      if (snapshot.connectionState != ConnectionState.done)
                        const Padding(
                          padding: EdgeInsets.only(top: 56),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else if (snapshot.hasError)
                        ErrorStateView(
                          message: ErrorHandler.isOfflineError(snapshot.error)
                              ? 'Tax documents are unavailable while you are offline. Connect to the internet and try again.'
                              : 'Tax documents could not be loaded. Please try again.',
                          isOffline:
                              ErrorHandler.isOfflineError(snapshot.error),
                          onRetry: _refresh,
                        )
                      else if (visibleRows.isEmpty)
                        _StatusCard(
                          icon: Icons.folder_open_outlined,
                          title: _yearFilter == null
                              ? 'No certificates yet'
                              : 'No certificates for $_yearFilter',
                          message: _yearFilter == null
                              ? 'Your Form 16, Form 16A, and monthly Form 131 receipts will appear here once they are published.'
                              : 'Try another year or clear the year filter to show all tax documents.',
                          actionLabel:
                              _yearFilter == null ? 'Refresh' : 'Clear filter',
                          onAction: _yearFilter == null
                              ? _refresh
                              : () async => setState(
                                  () => _yearFilter = null),
                        )
                      else
                        ...visibleRows.map((item) {
                          final certificate =
                              Map<String, dynamic>.from(item as Map);
                          final certificateType =
                              certificate['certificate_type']?.toString();
                          final type = certificateType == 'FORM_131'
                              ? 'Form 131 receipt'
                              : certificateType?.replaceAll('_', ' ') ??
                                  'TDS Certificate';
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: _CertificateCard(
                              certificate: certificate,
                              type: type,
                              period: _period(certificate),
                              publishedDate: _publishedDate(certificate),
                              downloading: _downloadingId ==
                                  certificate['id']?.toString(),
                              onDownload: () => _download(certificate),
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

class _PageIntro extends StatelessWidget {
  const _PageIntro({required this.count});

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
            child: Icon(Icons.receipt_long_outlined, color: colors.onPrimary),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Your tax certificates',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: colors.onPrimary, fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(
                    count == 0
                        ? 'Download certificates when they are issued.'
                        : '$count certificate${count == 1 ? '' : 's'} available to download.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colors.onPrimary.withValues(alpha: 0.84))),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CertificateCard extends StatelessWidget {
  const _CertificateCard(
      {required this.certificate,
      required this.type,
      required this.period,
      required this.publishedDate,
      required this.downloading,
      required this.onDownload});

  final Map<String, dynamic> certificate;
  final String type;
  final String period;
  final String publishedDate;
  final bool downloading;
  final VoidCallback onDownload;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side:
              BorderSide(color: colors.outlineVariant.withValues(alpha: 0.55))),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                      color: colors.primaryContainer,
                      borderRadius: BorderRadius.circular(13)),
                  child: Icon(Icons.picture_as_pdf_outlined,
                      color: colors.primary),
                ),
                const SizedBox(width: 12),
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text(type,
                          style: Theme.of(context)
                              .textTheme
                              .titleSmall
                              ?.copyWith(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 3),
                      Text(period,
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(color: colors.onSurfaceVariant))
                    ])),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                  decoration: BoxDecoration(
                      color: const Color(0xFFE8F7EE),
                      borderRadius: BorderRadius.circular(20)),
                  child: const Text('AVAILABLE',
                      style: TextStyle(
                          color: Color(0xFF18794E),
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.6)),
                ),
              ],
            ),
            const SizedBox(height: 15),
            Row(children: [
              Icon(Icons.calendar_today_outlined,
                  size: 15, color: colors.onSurfaceVariant),
              const SizedBox(width: 7),
              Text(publishedDate,
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: colors.onSurfaceVariant))
            ]),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: downloading ? null : onDownload,
                icon: downloading
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.download_rounded),
                label: Text(
                    downloading ? 'Preparing download...' : 'Download PDF'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard(
      {required this.icon,
      required this.title,
      required this.message,
      required this.actionLabel,
      required this.onAction});

  final IconData icon;
  final String title;
  final String message;
  final String actionLabel;
  final Future<void> Function() onAction;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border:
              Border.all(color: colors.outlineVariant.withValues(alpha: 0.55))),
      child: Column(
        children: [
          Icon(icon, size: 42, color: colors.primary),
          const SizedBox(height: 14),
          Text(title,
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Text(message,
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: colors.onSurfaceVariant)),
          const SizedBox(height: 16),
          OutlinedButton.icon(
              onPressed: onAction,
              icon: const Icon(Icons.refresh_rounded),
              label: Text(actionLabel)),
        ],
      ),
    );
  }
}
