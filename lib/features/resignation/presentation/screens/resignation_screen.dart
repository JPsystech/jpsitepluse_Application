import "package:flutter/material.dart";
import "package:intl/intl.dart";
import "package:sitepulse_engineer/core/config/app_config.dart";
import "package:sitepulse_engineer/core/error/error_handler.dart";
import "package:sitepulse_engineer/core/theme/app_colors_extension.dart";
import "package:sitepulse_engineer/features/resignation/data/models/resignation_model.dart";
import "package:sitepulse_engineer/features/resignation/data/services/resignation_service.dart";
import "package:sitepulse_engineer/shared/widgets/app_date_picker.dart";
import "package:sitepulse_engineer/shared/widgets/primary_button.dart";

class ResignationScreen extends StatefulWidget {
  const ResignationScreen({super.key});

  @override
  State<ResignationScreen> createState() => _ResignationScreenState();
}

class _ResignationScreenState extends State<ResignationScreen> {
  final ResignationService _service = ResignationService();
  final _reasonController = TextEditingController();

  bool _isLoading = true;
  bool _isSubmitting = false;
  ResignationModel? _resignation;
  ResignationPolicyModel _policy = const ResignationPolicyModel();
  DateTime _selectedDate = DateTime.now();

  String? _reasonError;

  String _formatDate(DateTime date) {
    return DateFormat(AppConfig.dateFormat).format(date);
  }

  @override
  void initState() {
    super.initState();
    _fetchResignation();
  }

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  Future<void> _fetchResignation() async {
    setState(() => _isLoading = true);
    try {
      final results = await Future.wait<dynamic>([
        _service.getMyResignation(),
        _service.getMyPolicy(),
      ]);
      if (mounted) {
        setState(() {
          _resignation = results[0] as ResignationModel?;
          _policy = results[1] as ResignationPolicyModel;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _handleApply() async {
    final customReason = _reasonController.text.trim();

    if (customReason.isEmpty) {
      setState(() {
        _reasonError = "Please enter a detailed reason for your resignation";
      });
      return;
    }

    if (customReason.length < 10) {
      setState(() {
        _reasonError = "Reason must be at least 10 characters long";
      });
      return;
    }

    setState(() => _reasonError = null);
    final reasonText = customReason;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Confirm Resignation"),
        content: Text(
          "Are you sure you want to submit your resignation starting from ${_formatDate(_selectedDate)}? Your official Last Working Day (LWD) will be reviewed and assigned by Admin upon approval.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text("Cancel"),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text("Submit"),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    setState(() => _isSubmitting = true);
    try {
      final res = await _service.applyResignation(
        resignationDate: _selectedDate,
        reason: reasonText,
      );
      if (mounted) {
        setState(() {
          _resignation = res;
          _isSubmitting = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Resignation submitted successfully")),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSubmitting = false);
        final appError = ErrorHandler.handle(e);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(appError.userMessage),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    }
  }

  Future<void> _handleWithdraw() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Withdraw Resignation"),
        content: const Text(
          "Are you sure you want to withdraw your resignation request? Your status will return to normal employment.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text("Keep"),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text("Withdraw"),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    setState(() => _isSubmitting = true);
    try {
      final res = await _service.withdrawResignation();
      if (mounted) {
        setState(() {
          _resignation = res;
          _isSubmitting = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Resignation withdrawn successfully")),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSubmitting = false);
        final appError = ErrorHandler.handle(e);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(appError.userMessage),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    }
  }

  Future<void> _pickDate() async {
    final picked = await showAppDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime.now().subtract(const Duration(days: 7)),
      lastDate: DateTime.now().add(const Duration(days: 90)),
      helpText: "Select Resignation Date",
    );
    if (picked != null) {
      setState(() => _selectedDate = picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: const Text("Resignation & Notice Period"),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _fetchResignation,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16.0),
                child: _buildBody(theme, isDark),
              ),
            ),
    );
  }

  Widget _buildBody(ThemeData theme, bool isDark) {
    // If active resignation exists
    if (_resignation != null &&
        (_resignation!.isApproved || _resignation!.isPending || _resignation!.isRejected || _resignation!.isCancelled)) {
      if (_resignation!.isApproved) {
        return _buildApprovedCountdownView(theme, isDark);
      } else if (_resignation!.isPending) {
        return _buildPendingReviewView(theme, isDark);
      } else if (_resignation!.isRejected) {
        return _buildRejectedView(theme, isDark);
      } else if (_resignation!.isCancelled) {
        return _buildCancelledView(theme, isDark);
      }
    }

    // Default: Show Resignation Application Form
    return _buildApplicationForm(theme, isDark);
  }

  // 0. CANCELLED VIEW (Admin Cancelled)
  Widget _buildCancelledView(ThemeData theme, bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: const Color(0xFFF3E8FF),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFA855F7).withOpacity(0.4)),
          ),
          child: Column(
            children: [
              const Icon(Icons.check_circle_outline_rounded, color: Color(0xFF7E22CE), size: 48),
              const SizedBox(height: 12),
              const Text(
                "Resignation Cancelled by Management",
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF6B21A8),
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                "Your resignation has been cancelled by administration. Your employment status remains active.",
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: Color(0xFF3B0764)),
              ),
              if (_resignation!.reviewRemarks != null && _resignation!.reviewRemarks!.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  "Remarks: ${_resignation!.reviewRemarks}",
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF6B21A8)),
                ),
              ],
            ],
          ),
        ),

        const SizedBox(height: 24),

        PrimaryButton(
          label: "Submit New Request",
          onPressed: () {
            setState(() => _resignation = null);
          },
        ),
      ],
    );
  }

  // 1. APPROVED COUNTDOWN VIEW
  Widget _buildApprovedCountdownView(ThemeData theme, bool isDark) {
    final res = _resignation!;
    final remaining = res.calculatedRemainingDays;
    final effectiveLwd = res.displayLastWorkingDay;
    final lwdStr = effectiveLwd != null
        ? _formatDate(effectiveLwd)
        : "Pending Admin Assignment";
    final baseLwd = res.baseLastWorkingDay ?? res.approvedLastWorkingDay;
    final lopDays = res.lopExtensionDays;
    final appColors = theme.extension<AppColorsExtension>();
    final primaryGradient = appColors?.primaryGradient ??
        LinearGradient(
          colors: [theme.colorScheme.primary, theme.colorScheme.primary.withValues(alpha: 0.82)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Main Countdown KPI Card
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
          decoration: BoxDecoration(
            gradient: remaining > 0
                ? primaryGradient
                : const LinearGradient(
                    colors: [Color(0xFF37474F), Color(0xFF455A64)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
            borderRadius: BorderRadius.circular(20),
            boxShadow: appColors?.cardShadow ??
                [
                  BoxShadow(
                    color: theme.colorScheme.primary.withValues(alpha: 0.18),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
          ),
          child: Column(
            children: [
              const Text(
                "NOTICE PERIOD ACTIVE",
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.2,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                remaining > 1
                    ? "$remaining DAYS"
                    : remaining == 1
                        ? "LAST DAY TODAY"
                        : "COMPLETED",
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 34,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.5,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                remaining > 0 ? "Remaining until your Last Working Day" : "Your notice period has concluded",
                style: const TextStyle(color: Colors.white, fontSize: 13),
              ),
            ],
          ),
        ),

        const SizedBox(height: 20),

        // Timeline & Details Card
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: isDark ? Colors.white12 : Colors.black12),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "Resignation Details",
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                ),
                const Divider(height: 24),
                _detailRow("Resignation Date", _formatDate(res.resignationDate)),
                if (res.noticeStartDate != null) ...[
                  const SizedBox(height: 12),
                  _detailRow("Notice Period Start", _formatDate(res.noticeStartDate!)),
                ],
                if (lopDays > 0 && baseLwd != null) ...[
                  const SizedBox(height: 12),
                  _detailRow("Original Last Working Day", _formatDate(baseLwd)),
                  const SizedBox(height: 12),
                  _detailRow(
                    "LOP Extension",
                    "+$lopDays ${lopDays == 1 ? 'Day' : 'Days'} (Leave / LOP during notice period)",
                  ),
                  const SizedBox(height: 12),
                  _detailRow("Updated Last Working Day (LWD)", lwdStr, isHighlight: true),
                ] else ...[
                  const SizedBox(height: 12),
                  _detailRow("Official Last Working Day (LWD)", lwdStr, isHighlight: true),
                ],
                const SizedBox(height: 12),
                _detailRow("Reason", res.reason),
                if (res.reviewRemarks != null && res.reviewRemarks!.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  _detailRow("Admin Instructions / Remarks", res.reviewRemarks!),
                ],
              ],
            ),
          ),
        ),

        const SizedBox(height: 20),

        // Information banner
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: theme.colorScheme.primary.withOpacity(0.08),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: theme.colorScheme.primary.withOpacity(0.2)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline, color: theme.colorScheme.primary, size: 20),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  "Please ensure all site equipment, company assets, and active project tasks are handed over to your coordinator before your Last Working Day.",
                  style: TextStyle(fontSize: 13, height: 1.4),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // 2. PENDING REVIEW VIEW
  Widget _buildPendingReviewView(ThemeData theme, bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: isDark ? Colors.white12 : Colors.black12),
          ),
          child: Padding(
            padding: const EdgeInsets.all(18.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _detailRow("Resignation Date", _formatDate(_resignation!.resignationDate)),
                const SizedBox(height: 14),
                _detailRow("Reason", _resignation!.reason),
                const SizedBox(height: 14),
                _detailRow("Status", "PENDING ADMIN REVIEW", isHighlight: true),
              ],
            ),
          ),
        ),

        const SizedBox(height: 24),

        OutlinedButton.icon(
          onPressed: _isSubmitting ? null : _handleWithdraw,
          icon: const Icon(Icons.cancel_outlined, color: Colors.red),
          label: const Text("Withdraw Resignation", style: TextStyle(color: Colors.red)),
          style: OutlinedButton.styleFrom(
            side: const BorderSide(color: Colors.red),
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
      ],
    );
  }

  // 3. REJECTED VIEW
  Widget _buildRejectedView(ThemeData theme, bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: const Color(0xFFFFEBEE),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.red.withOpacity(0.3)),
          ),
          child: Column(
            children: [
              const Icon(Icons.cancel_rounded, color: Colors.red, size: 48),
              const SizedBox(height: 12),
              const Text(
                "Resignation Request Rejected",
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Colors.red,
                ),
              ),
              const SizedBox(height: 8),
              if (_resignation!.reviewRemarks != null)
                Text(
                  "Remarks: ${_resignation!.reviewRemarks}",
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 13, color: Colors.black87),
                ),
            ],
          ),
        ),

        const SizedBox(height: 24),

        PrimaryButton(
          label: "Submit New Request",
          onPressed: () {
            setState(() => _resignation = null);
          },
        ),
      ],
    );
  }

  // 4. APPLICATION FORM VIEW
  Widget _buildApplicationForm(ThemeData theme, bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Notice Info Header
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: theme.colorScheme.primary.withOpacity(0.06),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: theme.colorScheme.primary.withOpacity(0.18)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.assignment_ind_outlined, color: theme.colorScheme.primary, size: 24),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      "Resignation & Exit Procedure",
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      "Standard notice period is ${_policy.noticePeriodDays} days "
                      "(counted from ${_policy.lwdBasis == 'approval_date' ? 'Admin approval date' : 'your resignation date'}). "
                      "${_policy.extendLwdForLop ? 'Any LOP leave taken during the notice period will extend your Last Working Day accordingly. ' : ''}"
                      "Final LWD is confirmed by Admin.",
                      style: const TextStyle(fontSize: 12, height: 1.4),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 24),

        // Resignation Date Field
        Text("Resignation Date *", style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        InkWell(
          onTap: _pickDate,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              border: Border.all(color: isDark ? Colors.white24 : Colors.black26),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  _formatDate(_selectedDate),
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
                ),
                Icon(Icons.calendar_month, color: theme.colorScheme.primary),
              ],
            ),
          ),
        ),

        const SizedBox(height: 20),

        // Detailed Reason / Comments
        Text("Reason for Resignation *", style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        TextField(
          controller: _reasonController,
          maxLines: 4,
          onChanged: (val) {
            if (_reasonError != null && val.trim().length >= 10) {
              setState(() => _reasonError = null);
            }
          },
          decoration: InputDecoration(
            hintText: "Enter complete reason and handover details (compulsory, min 10 characters)...",
            errorText: _reasonError,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            contentPadding: const EdgeInsets.all(14),
          ),
        ),

        const SizedBox(height: 32),

        PrimaryButton(
          label: "Submit Resignation",
          isLoading: _isSubmitting,
          onPressed: _handleApply,
        ),
      ],
    );
  }

  Widget _detailRow(String label, String value, {bool isHighlight = false}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 12, color: Colors.grey, fontWeight: FontWeight.w500)),
        const SizedBox(height: 4),
        Text(
          value,
          style: TextStyle(
            fontSize: isHighlight ? 15 : 14,
            fontWeight: isHighlight ? FontWeight.bold : FontWeight.normal,
            color: isHighlight ? const Color(0xFF2E7D32) : null,
          ),
        ),
      ],
    );
  }
}
