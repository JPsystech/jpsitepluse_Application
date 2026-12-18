import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sitepulse_engineer/core/error/error_handler.dart';
import 'package:sitepulse_engineer/core/network/api_client.dart';
import 'package:sitepulse_engineer/core/storage/session_store.dart';
import 'package:sitepulse_engineer/shared/widgets/app_form_fields.dart';
import 'package:sitepulse_engineer/shared/widgets/error_state_view.dart';

class MyPayoutsScreen extends StatefulWidget {
  const MyPayoutsScreen({super.key});

  @override
  State<MyPayoutsScreen> createState() => _MyPayoutsScreenState();
}

class _MyPayoutsScreenState extends State<MyPayoutsScreen> {
  static const _downloadsChannel = MethodChannel('com.jpsystech.sitepluse/downloads');
  late Future<({Map<String, dynamic>? estimate, List<dynamic> history, String? estimateError})> _data;
  int? _yearFilter;
  final Set<String> _expandedPayouts = <String>{};

  @override
  void initState() {
    super.initState();
    _yearFilter = null;
    _data = _load();
  }

  Future<({Map<String, dynamic>? estimate, List<dynamic> history, String? estimateError})>
      _load() async {
    final dio = await ApiClient.instance.dio;
    // Load sequentially so a failed estimate request does not leave the
    // already-started history request as an unhandled DioException offline.
    final historyResponse = await dio.get('/api/v1/engineer/payouts');

    Map<String, dynamic>? estimate;
    String? estimateError;
    try {
      final response = await dio.get('/api/v1/engineer/payouts/estimate');
      estimate = Map<String, dynamic>.from(response.data as Map);
      debugPrint('[Payouts] Estimate response: $estimate');
    } on DioException catch (error) {
      if (error.response?.statusCode == 409) {
        estimateError = ErrorHandler.handle(error).userMessage;
      } else if (error.response?.statusCode != 404) {
        rethrow;
      }
      // A 404 here is a valid business state: no payable, approved
      // attendance exists for the selected wage month yet.
      debugPrint('[Payouts] No payout estimate available yet.');
    }

    final histData = List<dynamic>.from(historyResponse.data as List);
    debugPrint('[Payouts] History response: $histData');
    return (
      estimate: estimate,
      history: histData,
      estimateError: estimateError,
    );
  }

  List<int> get _availableYears => [
        for (var year = DateTime.now().year; year >= 2020; year--) year,
      ];

  int? _payoutYear(dynamic item) => DateTime.tryParse(
          Map<String, dynamic>.from(item as Map)['wage_month']?.toString() ??
              '')
      ?.year;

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
              Text('Filter payouts',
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
    if (applied == true && mounted && draftYear != _yearFilter) {
      setState(() => _yearFilter = draftYear);
    }
  }

  String _money(dynamic value) => '₹${(value as num? ?? 0).toStringAsFixed(2)}';

  String _month(String value) {
    final date = DateTime.tryParse(value);
    if (date == null) return value;
    const names = [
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
    return '${names[date.month - 1]} ${date.year}';
  }

  String _paymentDetail(Map<String, dynamic> payout, String component) {
    final isSalary = component == 'salary';
    final status = payout[isSalary ? 'salary_payment_status' : 'allowance_payment_status']
        ?.toString()
        .toUpperCase();
    final amount = _money(payout[isSalary ? 'salary_net_payable' : 'allowance_net_payable']);
    if (status == 'PROCESSED') {
      final processedAt = payout[isSalary ? 'salary_processed_at' : 'allowance_processed_at']
          ?.toString();
      final date = DateTime.tryParse(processedAt ?? '');
      final paidOn = date == null
          ? ''
          : ' • ${date.day.toString().padLeft(2, '0')}-${date.month.toString().padLeft(2, '0')}-${date.year}';
      return '$amount • Paid$paidOn';
    }
    if (status == 'NOT_APPLICABLE') return '$amount • Not applicable';
    return '$amount • Pending';
  }

  String _formatNumber(dynamic val) {
    if (val == null) return "0";
    final num n = val as num;
    if (n == n.roundToDouble()) {
      return n.toInt().toString();
    }
    return n.toStringAsFixed(1);
  }

  num _amount(Map<String, dynamic> payout, String key) =>
      payout[key] as num? ?? 0;

  num _totalDeductions(Map<String, dynamic> payout) =>
      _amount(payout, 'tds_amount') +
      _amount(payout, 'professional_tax_amount') +
      _amount(payout, 'employee_pf_amount') +
      _amount(payout, 'other_deductions');

  String _statusLabel(dynamic value) {
    switch (value?.toString().toUpperCase()) {
      case 'PAID':
        return 'Paid';
      case 'PARTIALLY_PAID':
      case 'PARTIALLY_PROCESSED':
        return 'Partially Paid';
      case 'CALCULATED':
      case 'PENDING':
        return 'Pending';
      default:
        return value?.toString().isNotEmpty == true
            ? value.toString()
            : 'Pending';
    }
  }

  Widget _payoutDetailLine(
    BuildContext context, {
    required String label,
    required String value,
    Color? valueColor,
  }) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: cs.onSurfaceVariant),
            ),
          ),
          Text(
            value,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: valueColor ?? cs.onSurface,
                  fontWeight: FontWeight.w800,
                ),
          ),
        ],
      ),
    );
  }

  List<Widget> _payoutBreakdown(BuildContext context, Map<String, dynamic> payout) => [
        _payoutDetailLine(context, label: 'Gross amount', value: _money(payout['gross_payout'])),
        _payoutDetailLine(context, label: 'Deductions', value: _money(_totalDeductions(payout))),
        _payoutDetailLine(context, label: 'TDS', value: _money(payout['tds_amount'])),
        _payoutDetailLine(context, label: 'Employee PF', value: _money(payout['employee_pf_amount'])),
        if (payout['status']?.toString().toUpperCase() == 'PARTIALLY_PAID') ...[
          const Divider(height: 20),
          _payoutDetailLine(context, label: 'Salary payment', value: _paymentDetail(payout, 'salary')),
          _payoutDetailLine(context, label: 'Allowance payment', value: _paymentDetail(payout, 'allowance')),
        ],
        if (_amount(payout, 'professional_tax_amount') > 0)
          _payoutDetailLine(context, label: 'Professional tax', value: _money(payout['professional_tax_amount'])),
        if (_amount(payout, 'other_deductions') > 0)
          _payoutDetailLine(context, label: 'Other deductions', value: _money(payout['other_deductions'])),
        _payoutDetailLine(context, label: 'Paid days', value: '${_formatNumber(payout['attendance_days'])} days', valueColor: const Color(0xFF047857)),
        if (_formatNumber(payout['pending_exception_days']) != '0')
          _payoutDetailLine(context, label: 'Pending review', value: '${_formatNumber(payout['pending_exception_days'])} days', valueColor: const Color(0xFFB45309)),
      ];

  Future<void> _downloadPayslip(Map<String, dynamic> payout) async {
    if (payout['payslip_available'] != true &&
        payout['status']?.toString().toUpperCase() != 'PAID') {
      return;
    }
    final runId = payout['payout_run_id']?.toString();
    if (runId == null || runId.isEmpty) return;
    try {
      final client = await ApiClient.instance.dio;
      final month = payout['wage_month']?.toString().replaceAll(RegExp(r'[^0-9-]'), '') ?? 'payslip';
      final fileName = 'payslip-$month.pdf';
      final response = await client.get<dynamic>(
        '/api/v1/engineer/payouts/$runId/payslip.pdf',
        options: Options(headers: {
          'Authorization': 'Bearer ${SessionStore.current?.token ?? ''}',
        }, responseType: ResponseType.bytes),
      );
      final payload = response.data;
      final bytes = payload is Uint8List
          ? payload
          : Uint8List.fromList(List<int>.from(payload as List));
      await _downloadsChannel.invokeMethod<String>('savePdfToDownloads', {
        'fileName': fileName,
        'bytes': bytes,
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            defaultTargetPlatform == TargetPlatform.iOS
                ? 'Payslip saved to Files: $fileName'
                : 'Payslip saved to Downloads: $fileName',
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Unable to download payslip.')),
        );
      }
    }
  }

  Widget _historyPayoutCard(BuildContext context, Map<String, dynamic> payout) {
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final id = payout['payout_run_id']?.toString() ?? payout['wage_month'].toString();
    final isExpanded = _expandedPayouts.contains(id);
    final isPaid = payout['status']?.toString().toUpperCase() == 'PAID';
    final status = _statusLabel(payout['status']);
    final statusColor = isPaid ? const Color(0xFF047857) : const Color(0xFFB45309);

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Column(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => setState(() {
              isExpanded ? _expandedPayouts.remove(id) : _expandedPayouts.add(id);
            }),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _month(payout['wage_month'].toString()),
                      style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(_money(payout['net_payout']), style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900)),
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(color: statusColor.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
                        child: Text(status, style: TextStyle(color: statusColor, fontSize: 11, fontWeight: FontWeight.w800)),
                      ),
                    ],
                  ),
                  const SizedBox(width: 6),
                  Icon(isExpanded ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded, color: cs.onSurfaceVariant),
                ],
              ),
            ),
          ),
          if (isExpanded) ...[
            Divider(height: 1, color: cs.outlineVariant.withValues(alpha: 0.5)),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
              child: Column(
                children: [
                  ..._payoutBreakdown(context, payout),
                  if (payout['payslip_available'] == true) ...[
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerRight,
                      child: OutlinedButton.icon(
                        onPressed: () => _downloadPayslip(payout),
                        icon: const Icon(Icons.download_rounded, size: 16),
                        label: const Text('Payslip'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('My Payouts'),
        actions: [
          IconButton(
            icon: Badge(
              isLabelVisible: _yearFilter != null,
              child: const Icon(Icons.filter_alt_outlined),
            ),
            tooltip: 'Filter payouts',
            onPressed: _openYearFilter,
          ),
        ],
      ),
      body: FutureBuilder(
        future: _data,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            final isOffline = ErrorHandler.isOfflineError(snapshot.error);
            return ErrorStateView(
              message: isOffline
                  ? 'Payout details are unavailable while you are offline. Connect to the internet and try again.'
                  : 'Payout details are unavailable. Please try again.',
              isOffline: isOffline,
              onRetry: () => setState(() => _data = _load()),
            );
          }
          final data = snapshot.data!;
          final estimate = data.estimate;
          final now = DateTime.now();
          final history = data.history.where((item) {
            final wageMonth = DateTime.tryParse(
              Map<String, dynamic>.from(item as Map)['wage_month']?.toString() ?? '',
            );
            if (wageMonth == null ||
                (estimate != null && wageMonth.year == now.year && wageMonth.month == now.month)) {
              return false;
            }
            return _yearFilter == null || wageMonth.year == _yearFilter;
          }).toList();
          final payout = estimate ?? <String, dynamic>{};

          final isEstimate = payout['is_estimate'] == true;
          final netPayoutVal = payout['net_payout'];

          return RefreshIndicator(
            onRefresh: () async {
              setState(() {
                _data = _load();
              });
            },
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                // Hero Expected Payout Card
                Card(
                  elevation: 0,
                  margin: EdgeInsets.zero,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          cs.primaryContainer.withValues(alpha: 0.4),
                          cs.surfaceContainerHighest.withValues(alpha: 0.3),
                        ],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(
                        color: cs.primary.withValues(alpha: 0.2),
                      ),
                    ),
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: cs.primary.withValues(alpha: 0.15),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(Icons.account_balance_wallet_rounded,
                                  color: cs.primary, size: 20),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              estimate == null
                                  ? 'Expected Payout'
                                  : isEstimate
                                      ? 'Expected Net Payout'
                                      : 'Current Net Payout',
                              style: textTheme.labelLarge?.copyWith(
                                color: cs.primary,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        if (estimate == null) ...[
                          Text(
                            'Not available yet',
                            style: textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: cs.onSurface,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            data.estimateError ?? 'Your payout will appear after at least one completed shift is payroll-approved.',
                            style: textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ] else ...[
                          Text(
                            _money(netPayoutVal),
                            style: textTheme.headlineLarge?.copyWith(
                              fontWeight: FontWeight.w900,
                              color: cs.onSurface,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Divider(color: cs.outlineVariant.withValues(alpha: 0.5)),
                          const SizedBox(height: 4),
                          ..._payoutBreakdown(context, payout),
                          if (isEstimate) ...[
                            const SizedBox(height: 14),
                            Row(
                              children: [
                                Icon(Icons.info_outline_rounded,
                                    size: 14, color: cs.onSurfaceVariant),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    'Estimated amount. Final payout may change after review and adjustments.',
                                    style: textTheme.bodySmall
                                        ?.copyWith(color: cs.onSurfaceVariant),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 28),
                Text(
                  _yearFilter == null
                      ? 'Payout History'
                      : '$_yearFilter Payout History',
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: cs.onSurface,
                  ),
                ),
                const SizedBox(height: 12),

                ...history.map((item) => _historyPayoutCard(
                      context,
                      Map<String, dynamic>.from(item as Map),
                    )),

                if (history.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 32),
                    child: Center(
                      child: Text(
                        _yearFilter == null
                            ? 'No generated payroll yet.'
                            : 'No generated payroll for $_yearFilter yet.',
                        style: textTheme.bodyMedium
                            ?.copyWith(color: cs.onSurfaceVariant),
                      ),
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
