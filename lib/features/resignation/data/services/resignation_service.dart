import "package:intl/intl.dart";
import "package:sitepulse_engineer/core/config/app_config.dart";
import "package:sitepulse_engineer/core/network/api_client.dart";
import "package:sitepulse_engineer/features/resignation/data/models/resignation_model.dart";

class ResignationService {
  final ApiClient _apiClient;

  ResignationService({ApiClient? apiClient})
      : _apiClient = apiClient ?? ApiClient.instance;

  Future<ResignationPolicyModel> getMyPolicy() async {
    try {
      final dio = await _apiClient.dio;
      final response = await dio.get("/api/v1/resignations/my/policy");
      if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
        final policy = ResignationPolicyModel.fromJson(response.data as Map<String, dynamic>);
        AppConfig.setDateFormat(policy.dateFormat);
        return policy;
      }
    } catch (_) {
      // Fallback to defaults if endpoint unavailable
    }
    return const ResignationPolicyModel();
  }

  Future<ResignationModel?> getMyResignation() async {
    final dio = await _apiClient.dio;
    final response = await dio.get("/api/v1/resignations/my");
    if (response.statusCode == 200 && response.data != null) {
      if (response.data is Map<String, dynamic>) {
        return ResignationModel.fromJson(response.data as Map<String, dynamic>);
      }
    }
    return null;
  }

  Future<ResignationModel> applyResignation({
    required DateTime resignationDate,
    required String reason,
  }) async {
    final dio = await _apiClient.dio;
    final dateStr = DateFormat("yyyy-MM-dd").format(resignationDate);
    final response = await dio.post(
      "/api/v1/resignations/my",
      data: {
        "resignation_date": dateStr,
        "reason": reason.trim(),
      },
    );
    return ResignationModel.fromJson(response.data as Map<String, dynamic>);
  }

  Future<ResignationModel> withdrawResignation() async {
    final dio = await _apiClient.dio;
    final response = await dio.post("/api/v1/resignations/my/withdraw");
    return ResignationModel.fromJson(response.data as Map<String, dynamic>);
  }
}
