import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:sitepulse_engineer/core/network/api_client.dart';
import 'package:sitepulse_engineer/features/contact_support/data/models/contact_ticket_model.dart';

class ContactTicketService {
  const ContactTicketService._();

  static MultipartFile _buildMultipartFile(PlatformFile file) {
    final ext = file.name.contains('.')
        ? file.name.split('.').last.toLowerCase()
        : '';
    final contentType = ext == 'pdf'
        ? 'application/pdf'
        : ext == 'png'
            ? 'image/png'
            : 'image/jpeg';
    return MultipartFile.fromBytes(
      file.bytes!,
      filename: file.name,
      contentType: DioMediaType.parse(contentType),
    );
  }

  static Future<List<ContactTicketModel>> getMyTickets() async {
    final dio = await ApiClient.instance.dio;
    final response = await dio.get('/api/v1/contact-tickets/my');
    final data = response.data;
    if (data is List) {
      return data
          .whereType<Map>()
          .map((item) => ContactTicketModel.fromJson(Map<String, dynamic>.from(item)))
          .toList();
    }
    return const [];
  }

  static Future<ContactTicketModel> getTicketById(String ticketId) async {
    final dio = await ApiClient.instance.dio;
    final response = await dio.get('/api/v1/contact-tickets/my/$ticketId');
    final data = response.data;
    if (data is Map) {
      return ContactTicketModel.fromJson(Map<String, dynamic>.from(data));
    }
    throw Exception('Unexpected response when loading support ticket.');
  }

  static Future<ContactTicketModel> createTicket({
    required String category,
    required String priority,
    required String subject,
    required String message,
    PlatformFile? file,
  }) async {
    final dio = await ApiClient.instance.dio;
    final map = <String, dynamic>{
      'category': category,
      'priority': priority,
      'subject': subject.trim(),
      'message': message.trim(),
    };

    if (file != null && file.bytes != null) {
      map['file'] = _buildMultipartFile(file);
    }

    final response = await dio.post(
      '/api/v1/contact-tickets/my',
      data: FormData.fromMap(map),
    );
    final data = response.data;
    if (data is Map) {
      return ContactTicketModel.fromJson(Map<String, dynamic>.from(data));
    }
    throw Exception('Unexpected response when submitting support ticket.');
  }

  static Future<ContactTicketModel> replyToTicket({
    required String ticketId,
    String message = '',
    PlatformFile? file,
  }) async {
    final dio = await ApiClient.instance.dio;
    final map = <String, dynamic>{
      'message': message.trim(),
    };
    if (file != null && file.bytes != null) {
      map['file'] = _buildMultipartFile(file);
    }

    final response = await dio.post(
      '/api/v1/contact-tickets/my/$ticketId/reply',
      data: FormData.fromMap(map),
    );
    final data = response.data;
    if (data is Map) {
      return ContactTicketModel.fromJson(Map<String, dynamic>.from(data));
    }
    throw Exception('Unexpected response when sending reply.');
  }

  static Future<ContactTicketModel> reopenTicket({
    required String ticketId,
    required String reason,
  }) async {
    final dio = await ApiClient.instance.dio;
    final response = await dio.post(
      '/api/v1/contact-tickets/my/$ticketId/reopen',
      data: {'reason': reason.trim()},
    );
    final data = response.data;
    if (data is Map) {
      return ContactTicketModel.fromJson(Map<String, dynamic>.from(data));
    }
    throw Exception('Unexpected response when reopening ticket.');
  }

  static String extractErrorMessage(Object error) {
    if (error is DioException) {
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
              .where((msg) => msg.trim().isNotEmpty);
          if (messages.isNotEmpty) return messages.join('\n');
        }
      }
      final statusCode = error.response?.statusCode;
      return statusCode == null
          ? 'Could not reach the server. Please check your connection and try again.'
          : 'Request failed (HTTP $statusCode). Please try again.';
    }
    return 'Something went wrong. Please try again.';
  }
}
