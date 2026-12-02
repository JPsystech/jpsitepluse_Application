class ResignationPolicyModel {
  final int noticePeriodDays;
  final String lwdBasis;
  final bool extendLwdForLop;
  final String lopExtensionMode;
  final String dateFormat;

  const ResignationPolicyModel({
    this.noticePeriodDays = 30,
    this.lwdBasis = "approval_date",
    this.extendLwdForLop = true,
    this.lopExtensionMode = "approved_lop_only",
    this.dateFormat = "DD-MM-YYYY",
  });

  factory ResignationPolicyModel.fromJson(Map<String, dynamic> json) {
    return ResignationPolicyModel(
      noticePeriodDays: (json["resignation_notice_period_days"] as num?)?.toInt() ?? 30,
      lwdBasis: json["resignation_lwd_basis"] as String? ?? "approval_date",
      extendLwdForLop: json["resignation_extend_lwd_for_lop"] as bool? ?? true,
      lopExtensionMode: json["resignation_lop_extension_mode"] as String? ?? "approved_lop_only",
      dateFormat: json["date_format"] as String? ?? "DD-MM-YYYY",
    );
  }
}

class ResignationModel {
  final String id;
  final String vendorId;
  final String engineerId;
  final String? engineerName;
  final String? empCode;
  final String? department;
  final String? designation;
  final DateTime resignationDate;
  final String reason;
  final DateTime? noticeStartDate;
  final DateTime? baseLastWorkingDay;
  final int lopExtensionDays;
  final List<DateTime> lopDates;
  final DateTime? effectiveLastWorkingDay;
  final DateTime? approvedLastWorkingDay;
  final String status; // PENDING, APPROVED, REJECTED, WITHDRAWN, CANCELLED, COMPLETED
  final int? remainingDays;
  final String? reviewedByAdminId;
  final String? reviewerName;
  final DateTime? reviewedAt;
  final String? reviewRemarks;
  final DateTime? withdrawnAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  ResignationModel({
    required this.id,
    required this.vendorId,
    required this.engineerId,
    this.engineerName,
    this.empCode,
    this.department,
    this.designation,
    required this.resignationDate,
    required this.reason,
    this.noticeStartDate,
    this.baseLastWorkingDay,
    this.lopExtensionDays = 0,
    this.lopDates = const [],
    this.effectiveLastWorkingDay,
    this.approvedLastWorkingDay,
    required this.status,
    this.remainingDays,
    this.reviewedByAdminId,
    this.reviewerName,
    this.reviewedAt,
    this.reviewRemarks,
    this.withdrawnAt,
    required this.createdAt,
    required this.updatedAt,
  });

  bool get isPending => status.toUpperCase() == "PENDING";
  bool get isApproved => status.toUpperCase() == "APPROVED";
  bool get isRejected => status.toUpperCase() == "REJECTED";
  bool get isWithdrawn => status.toUpperCase() == "WITHDRAWN";
  bool get isCancelled => status.toUpperCase() == "CANCELLED";

  DateTime? get displayLastWorkingDay => effectiveLastWorkingDay ?? approvedLastWorkingDay;

  /// Dynamic remaining days calculation fallback if not computed by server
  int get calculatedRemainingDays {
    if (remainingDays != null) return remainingDays!;
    final targetLwd = displayLastWorkingDay;
    if (targetLwd != null) {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final lwd = DateTime(
        targetLwd.year,
        targetLwd.month,
        targetLwd.day,
      );
      final diff = lwd.difference(today).inDays + 1;
      return diff < 0 ? 0 : diff;
    }
    return 0;
  }

  factory ResignationModel.fromJson(Map<String, dynamic> json) {
    final rawLopDates = json["lop_dates"];
    final parsedLopDates = <DateTime>[];
    if (rawLopDates is List) {
      for (final item in rawLopDates) {
        if (item is String && item.isNotEmpty) {
          final parsed = DateTime.tryParse(item);
          if (parsed != null) parsedLopDates.add(parsed);
        }
      }
    }

    return ResignationModel(
      id: json["id"] as String,
      vendorId: json["vendor_id"] as String,
      engineerId: json["engineer_id"] as String,
      engineerName: json["engineer_name"] as String?,
      empCode: json["emp_code"] as String?,
      department: json["department"] as String?,
      designation: json["designation"] as String?,
      resignationDate: DateTime.parse(json["resignation_date"] as String),
      reason: json["reason"] as String? ?? "",
      noticeStartDate: json["notice_start_date"] != null
          ? DateTime.tryParse(json["notice_start_date"] as String)
          : null,
      baseLastWorkingDay: json["base_last_working_day"] != null
          ? DateTime.tryParse(json["base_last_working_day"] as String)
          : null,
      lopExtensionDays: (json["lop_extension_days"] as num?)?.toInt() ?? 0,
      lopDates: parsedLopDates,
      effectiveLastWorkingDay: json["effective_last_working_day"] != null
          ? DateTime.tryParse(json["effective_last_working_day"] as String)
          : null,
      approvedLastWorkingDay: json["approved_last_working_day"] != null
          ? DateTime.parse(json["approved_last_working_day"] as String)
          : null,
      status: json["status"] as String? ?? "PENDING",
      remainingDays: (json["remaining_days"] as num?)?.toInt(),
      reviewedByAdminId: json["reviewed_by_admin_id"] as String?,
      reviewerName: json["reviewer_name"] as String?,
      reviewedAt: json["reviewed_at"] != null
          ? DateTime.parse(json["reviewed_at"] as String)
          : null,
      reviewRemarks: json["review_remarks"] as String?,
      withdrawnAt: json["withdrawn_at"] != null
          ? DateTime.parse(json["withdrawn_at"] as String)
          : null,
      createdAt: DateTime.parse(json["created_at"] as String),
      updatedAt: DateTime.parse(json["updated_at"] as String),
    );
  }
}
