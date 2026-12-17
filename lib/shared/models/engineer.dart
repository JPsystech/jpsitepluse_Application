class Engineer {
  final String id;
  final String empCode;
  final String fullName;
  final String mobileNo;
  final String? email;
  final String? designation;
  final String? department;
  final String? birthDate;
  final String? bankAccountHolderName;
  final String? bankName;
  final String? bankAccountNumber;
  final String? bankIfscCode;
  final String? uanNumber;
  final String? panCardNumber;
  final String? aadhaarCardNumber;
  final String? profilePhotoUrl;

  Engineer({
    required this.id,
    required this.empCode,
    required this.fullName,
    required this.mobileNo,
    required this.email,
    this.designation,
    this.department,
    this.birthDate,
    this.bankAccountHolderName,
    this.bankName,
    this.bankAccountNumber,
    this.bankIfscCode,
    this.uanNumber,
    this.panCardNumber,
    this.aadhaarCardNumber,
    this.profilePhotoUrl,
  });

  factory Engineer.fromJson(Map<String, dynamic> json) {
    return Engineer(
      id: (json["id"] as String?) ?? "",
      empCode: (json["emp_code"] as String?) ?? "",
      fullName: (json["full_name"] as String?) ?? "",
      mobileNo: (json["mobile_no"] as String?) ?? "",
      email: json["email"] as String?,
      designation: json["designation"] as String?,
      department: json["department"] as String?,
      birthDate: json["birth_date"]?.toString(),
      bankAccountHolderName: json["bank_account_holder_name"] as String?,
      bankName: json["bank_name"] as String?,
      bankAccountNumber: json["bank_account_number"] as String?,
      bankIfscCode: json["bank_ifsc_code"] as String?,
      uanNumber: json["uan_number"] as String?,
      panCardNumber: json["pan_card_number"] as String?,
      aadhaarCardNumber: json["aadhaar_card_number"] as String?,
      profilePhotoUrl: json["profile_photo_url"] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      "id": id,
      "emp_code": empCode,
      "full_name": fullName,
      "mobile_no": mobileNo,
      "email": email,
      "designation": designation,
      "department": department,
      "birth_date": birthDate,
      "bank_account_holder_name": bankAccountHolderName,
      "bank_name": bankName,
      "bank_account_number": bankAccountNumber,
      "bank_ifsc_code": bankIfscCode,
      "uan_number": uanNumber,
      "pan_card_number": panCardNumber,
      "aadhaar_card_number": aadhaarCardNumber,
      "profile_photo_url": profilePhotoUrl,
    };
  }
}
