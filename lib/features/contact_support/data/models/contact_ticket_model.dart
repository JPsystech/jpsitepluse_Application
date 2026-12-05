import 'package:flutter/material.dart';

DateTime? _parseTicketDate(dynamic value) {
  if (value == null) return null;
  if (value is String) {
    var str = value.trim();
    if (str.isEmpty) return null;
    if (!str.endsWith('Z') &&
        !str.contains('+') &&
        !RegExp(r'-\d{2}:\d{2}$').hasMatch(str)) {
      str = '${str}Z';
    }
    return DateTime.tryParse(str)?.toLocal();
  }
  return null;
}

String _safeActorName(dynamic rawName, String fallback) {
  final str = rawName?.toString().trim() ?? '';
  if (str.isEmpty || str.contains('@')) return fallback;
  return str;
}

String formatTicketStatusLabel(String status) {
  switch (status.toUpperCase()) {
    case 'IN_PROGRESS':
      return 'In Progress';
    case 'RESOLVED':
      return 'Resolved';
    case 'CLOSED':
      return 'Closed';
    case 'OPEN':
      return 'Open';
    default:
      return status.replaceAll('_', ' ');
  }
}

class ContactTicketEventModel {
  const ContactTicketEventModel({
    required this.id,
    required this.eventType,
    required this.actorType,
    required this.actorName,
    required this.createdAt,
    this.actorRole,
    this.oldValue,
    this.newValue,
    this.message,
    this.attachmentFilename,
    this.attachmentUrl,
  });

  final String id;
  final String eventType;
  final String actorType;
  final String actorName;
  final String? actorRole;
  final String? oldValue;
  final String? newValue;
  final String? message;
  final String? attachmentFilename;
  final String? attachmentUrl;
  final DateTime createdAt;

  bool get isEngineer => actorType == 'ENGINEER';

  factory ContactTicketEventModel.fromJson(Map<String, dynamic> json) {
    final actorType = (json['actor_type']?.toString() ?? 'ADMIN').toUpperCase();
    final actorRole = json['actor_role']?.toString().trim();
    final fallback = (actorRole != null && actorRole.isNotEmpty)
        ? actorRole
        : (actorType == 'ENGINEER' ? 'Engineer' : 'Admin');
    return ContactTicketEventModel(
      id: json['id']?.toString() ?? '',
      eventType: (json['event_type']?.toString() ?? 'REPLY').toUpperCase(),
      actorType: actorType,
      actorName: _safeActorName(json['actor_name'], fallback),
      actorRole: (actorRole != null && actorRole.isNotEmpty) ? actorRole : null,
      oldValue: json['old_value']?.toString(),
      newValue: json['new_value']?.toString(),
      message: json['message']?.toString(),
      attachmentFilename: json['attachment_filename']?.toString(),
      attachmentUrl: json['attachment_url']?.toString(),
      createdAt: _parseTicketDate(json['created_at']) ?? DateTime.now(),
    );
  }
}

class ContactTicketModel {
  const ContactTicketModel({
    required this.id,
    required this.ticketNumber,
    required this.category,
    required this.priority,
    required this.subject,
    required this.message,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    this.attachmentFilename,
    this.attachmentUrl,
    this.adminReply,
    this.handlerName,
    this.handlerRole,
    this.resolvedAt,
    this.events = const [],
  });

  final String id;
  final String ticketNumber;
  final String category;
  final String priority;
  final String subject;
  final String message;
  final String? attachmentFilename;
  final String? attachmentUrl;
  final String status;
  final String? adminReply;
  final String? handlerName;
  final String? handlerRole;
  final DateTime? resolvedAt;
  final DateTime createdAt;
  final DateTime updatedAt;
  final List<ContactTicketEventModel> events;

  factory ContactTicketModel.fromJson(Map<String, dynamic> json) {
    final now = DateTime.now();
    final rawRole = json['handler_role']?.toString().trim();
    final handlerRole = (rawRole != null && rawRole.isNotEmpty) ? rawRole : null;
    final rawHandler = json['handler_name']?.toString().trim();
    final handlerName = (rawHandler != null && rawHandler.isNotEmpty)
        ? _safeActorName(rawHandler, handlerRole ?? 'Admin')
        : null;

    final rawEvents = json['events'];
    final parsedEvents = <ContactTicketEventModel>[];
    if (rawEvents is List) {
      for (final item in rawEvents) {
        if (item is Map) {
          parsedEvents.add(
            ContactTicketEventModel.fromJson(Map<String, dynamic>.from(item)),
          );
        }
      }
    }

    return ContactTicketModel(
      id: json['id']?.toString() ?? '',
      ticketNumber: json['ticket_number']?.toString() ?? 'TKT',
      category: (json['category']?.toString() ?? 'OTHER').toUpperCase(),
      priority: (json['priority']?.toString() ?? 'MEDIUM').toUpperCase(),
      subject: json['subject']?.toString() ?? '',
      message: json['message']?.toString() ?? '',
      attachmentFilename: json['attachment_filename']?.toString(),
      attachmentUrl: json['attachment_url']?.toString(),
      status: (json['status']?.toString() ?? 'OPEN').toUpperCase(),
      adminReply: json['admin_reply']?.toString(),
      handlerName: handlerName,
      handlerRole: handlerRole,
      resolvedAt: _parseTicketDate(json['resolved_at']),
      createdAt: _parseTicketDate(json['created_at']) ?? now,
      updatedAt: _parseTicketDate(json['updated_at']) ?? now,
      events: parsedEvents,
    );
  }

  bool get isActive =>
      status == 'OPEN' || status == 'IN_PROGRESS' || status == 'RESOLVED';

  bool get canReopen => status == 'CLOSED';

  bool get hasAdminReply =>
      (adminReply != null && adminReply!.trim().isNotEmpty) ||
      events.any((e) => e.eventType == 'REPLY' && !e.isEngineer);

  String get latestPreview {
    for (int i = events.length - 1; i >= 0; i--) {
      final ev = events[i];
      if (ev.eventType == 'REPLY') {
        final msg = ev.message?.trim() ?? '';
        if (msg.isNotEmpty) {
          return ev.isEngineer ? 'You: $msg' : '${ev.actorName}: $msg';
        }
        if (ev.attachmentFilename != null && ev.attachmentFilename!.isNotEmpty) {
          return ev.isEngineer
              ? 'You sent an attachment'
              : '${ev.actorName} sent an attachment';
        }
      }
    }
    return message;
  }

  String get categoryLabel {
    switch (category) {
      case 'ATTENDANCE':
        return 'Attendance';
      case 'PAYROLL':
        return 'Payroll & Payouts';
      case 'LEAVE':
        return 'Leave & Resignation';
      case 'DOCUMENTS':
        return 'Documents';
      case 'APP_ISSUE':
        return 'App Issue';
      case 'OTHER':
      default:
        return 'Other';
    }
  }

  IconData get categoryIcon {
    switch (category) {
      case 'ATTENDANCE':
        return Icons.access_time_rounded;
      case 'PAYROLL':
        return Icons.account_balance_wallet_outlined;
      case 'LEAVE':
        return Icons.event_busy_rounded;
      case 'DOCUMENTS':
        return Icons.description_outlined;
      case 'APP_ISSUE':
        return Icons.bug_report_outlined;
      case 'OTHER':
      default:
        return Icons.support_agent_rounded;
    }
  }

  String get priorityLabel {
    switch (priority) {
      case 'HIGH':
        return 'High';
      case 'LOW':
        return 'Low';
      case 'MEDIUM':
      default:
        return 'Medium';
    }
  }

  String get statusLabel {
    switch (status) {
      case 'IN_PROGRESS':
        return 'IN PROGRESS';
      case 'RESOLVED':
        return 'RESOLVED';
      case 'CLOSED':
        return 'CLOSED';
      case 'OPEN':
      default:
        return 'OPEN';
    }
  }
}
