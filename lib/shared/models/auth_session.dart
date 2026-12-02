import "engineer.dart";

class AuthSession {
  final String token;
  final String refreshToken;
  final Engineer engineer;
  final bool mustChangePassword;
  final int? expiresAtMs;
  final int? refreshExpiresAtMs;
  final bool hasMpin;
  final bool acceptedTerms;

  AuthSession({
    required this.token,
    this.refreshToken = "",
    required this.engineer,
    required this.mustChangePassword,
    required this.expiresAtMs,
    this.refreshExpiresAtMs,
    this.hasMpin = false,
    this.acceptedTerms = false,
  });

  factory AuthSession.fromJson(Map<String, dynamic> json) {
    return AuthSession(
      token: (json["token"] as String?) ?? "",
      refreshToken: (json["refresh_token"] as String?) ?? "",
      engineer: Engineer.fromJson(
          (json["engineer"] as Map?)?.cast<String, dynamic>() ??
              <String, dynamic>{}),
      mustChangePassword: (json["must_change_password"] as bool?) ?? false,
      expiresAtMs: (json["expires_at_ms"] as num?)?.toInt(),
      refreshExpiresAtMs: (json["refresh_expires_at_ms"] as num?)?.toInt(),
      hasMpin: (json["has_mpin"] as bool?) ?? false,
      acceptedTerms: (json["accepted_terms"] as bool?) ?? false,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      "token": token,
      "refresh_token": refreshToken,
      "engineer": engineer.toJson(),
      "must_change_password": mustChangePassword,
      "expires_at_ms": expiresAtMs,
      "refresh_expires_at_ms": refreshExpiresAtMs,
      "has_mpin": hasMpin,
      "accepted_terms": acceptedTerms,
    };
  }

  AuthSession copyWith({
    String? token,
    String? refreshToken,
    Engineer? engineer,
    bool? mustChangePassword,
    int? expiresAtMs,
    int? refreshExpiresAtMs,
    bool? hasMpin,
    bool? acceptedTerms,
  }) {
    return AuthSession(
      token: token ?? this.token,
      refreshToken: refreshToken ?? this.refreshToken,
      engineer: engineer ?? this.engineer,
      mustChangePassword: mustChangePassword ?? this.mustChangePassword,
      expiresAtMs: expiresAtMs ?? this.expiresAtMs,
      refreshExpiresAtMs: refreshExpiresAtMs ?? this.refreshExpiresAtMs,
      hasMpin: hasMpin ?? this.hasMpin,
      acceptedTerms: acceptedTerms ?? this.acceptedTerms,
    );
  }
}

