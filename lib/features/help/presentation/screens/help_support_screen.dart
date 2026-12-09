import "package:flutter/material.dart";
import "package:url_launcher/url_launcher.dart";
import "package:sitepulse_engineer/core/router/app_routes.dart";
import "package:sitepulse_engineer/core/network/api_client.dart";
import "package:sitepulse_engineer/core/storage/credential_store.dart";

class HelpSupportScreen extends StatefulWidget {
  const HelpSupportScreen({super.key});

  @override
  State<HelpSupportScreen> createState() => _HelpSupportScreenState();
}

class _HelpSupportScreenState extends State<HelpSupportScreen> {
  late final Future<Map<String, String>> _contactFuture = _loadVendorContact();

  Future<Map<String, String>> _loadVendorContact() async {
    try {
      final credentials = await CredentialStore.getCredentials();
      final vendorCode = credentials?['vendorCode']?.trim() ?? '';
      if (vendorCode.isEmpty) return const {};
      final client = await ApiClient.instance.dio;
      final response = await client.get('/api/v1/public/branding/$vendorCode');
      final data = response.data is Map ? Map<String, dynamic>.from(response.data as Map) : const <String, dynamic>{};
      return {
        'email': data['support_email']?.toString().trim() ?? '',
        'phone': (data['support_phone']?.toString().trim().isNotEmpty == true
                ? data['support_phone']?.toString().trim()
                : data['contact_person_phone']?.toString().trim()) ?? '',
        'officeDays': data['office_days']?.toString().trim() ?? '',
        'officeHours': data['office_hours']?.toString().trim() ?? '',
      };
    } catch (_) {
      return const {};
    }
  }

  Future<void> _launchEmail(String email) async {
    final Uri emailUri = Uri(
      scheme: 'mailto',
      path: email,
      query: 'subject=Support Request - JP SitePulse',
    );
    if (await canLaunchUrl(emailUri)) {
      await launchUrl(emailUri);
    }
  }

  Future<void> _launchPhone(String phone) async {
    final Uri phoneUri = Uri(
      scheme: 'tel',
      path: phone,
    );
    if (await canLaunchUrl(phoneUri)) {
      await launchUrl(phoneUri);
    }
  }

  @override
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: cs.surface,
      appBar: AppBar(
        backgroundColor: cs.surface,
        scrolledUnderElevation: 1,
        title: Text(
          "Help & Support",
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
        ),
        centerTitle: true,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeaderBanner(context, cs),
              const SizedBox(height: 20),

              _buildSupportTicketsCard(context, cs),
              const SizedBox(height: 24),

              _buildSectionTitle(context, "Contact Information"),
              const SizedBox(height: 12),
              FutureBuilder<Map<String, String>>(
                future: _contactFuture,
                builder: (context, snapshot) => _buildContactCard(context, cs, snapshot.data ?? const {}),
              ),
              const SizedBox(height: 32),

              _buildSectionTitle(context, "Frequently Asked Questions"),
              const SizedBox(height: 12),
              _buildFaqSection(context, cs),
              
              const SizedBox(height: 40),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeaderBanner(BuildContext context, ColorScheme cs) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            cs.primary,
            const Color(0xFF4338CA), // Deep Indigo
          ],
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: cs.primary.withValues(alpha: 0.3),
            blurRadius: 16,
            offset: const Offset(0, 8),
          )
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.2),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.live_help_rounded, color: Colors.white, size: 32),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "How can we help?",
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: 4),
                Text(
                  "Find answers, report issues, or contact your administrator.",
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Colors.white.withValues(alpha: 0.8),
                        height: 1.3,
                      ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSupportTicketsCard(BuildContext context, ColorScheme cs) {
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: cs.primaryContainer.withValues(alpha: 0.45),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: cs.primary.withValues(alpha: 0.25)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context).pushNamed(AppRoutes.contactSupport),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: cs.primary,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(
                  Icons.confirmation_number_outlined,
                  color: Colors.white,
                  size: 24,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "Support",
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: cs.onSurface,
                          ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      "Submit a new query or track admin replies on your tickets.",
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                            height: 1.3,
                          ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.arrow_forward_ios_rounded,
                size: 16,
                color: cs.primary,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSectionTitle(BuildContext context, String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
              color: Theme.of(context).colorScheme.primary,
            ),
      ),
    );
  }

  Widget _buildContactCard(BuildContext context, ColorScheme cs, Map<String, String> contact) {
    final email = contact['email']?.isNotEmpty == true ? contact['email']! : 'Support email unavailable';
    final phone = contact['phone']?.isNotEmpty == true ? contact['phone']! : 'Helpline unavailable';
    final officeDays = contact['officeDays']?.isNotEmpty == true ? contact['officeDays']! : 'Mon - Sat';
    final officeHours = contact['officeHours']?.isNotEmpty == true ? contact['officeHours']! : '9:30AM to 6:30PM';
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: cs.surfaceContainerHighest.withValues(alpha: 0.3),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Column(
        children: [
          _buildContactRow(
            context: context,
            icon: Icons.email_rounded,
            title: "Support Email",
            subtitle: email,
            onTap: email == 'Support email unavailable' ? null : () => _launchEmail(email),
          ),
          Divider(height: 1, indent: 56, color: cs.outlineVariant.withValues(alpha: 0.5)),
          _buildContactRow(
            context: context,
            icon: Icons.phone_rounded,
            title: "Helpline",
            subtitle: phone,
            onTap: phone == 'Helpline unavailable' ? null : () => _launchPhone(phone),
          ),
          Divider(height: 1, indent: 56, color: cs.outlineVariant.withValues(alpha: 0.5)),
          _buildContactRow(
            context: context,
            icon: Icons.access_time_filled_rounded,
            title: "Office Hours",
            subtitle: "$officeDays, $officeHours",
            onTap: null,
          ),
        ],
      ),
    );
  }

  Widget _buildContactRow({
    required BuildContext context,
    required IconData icon,
    required String title,
    required String subtitle,
    VoidCallback? onTap,
  }) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: cs.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: cs.primary, size: 20),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                            color: cs.onSurfaceVariant,
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            color: cs.onSurface,
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                  ],
                ),
              ),
              if (onTap != null)
                Icon(Icons.chevron_right_rounded, size: 22, color: cs.onSurfaceVariant.withValues(alpha: 0.5)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFaqSection(BuildContext context, ColorScheme cs) {
    final faqs = [
      {
        "q": "How do I punch in?",
        "a": "Navigate to the Attendance dashboard or use the Quick Punch button on the Home screen. Ensure your GPS is enabled, as you must be within the designated site radius to punch in."
      },
      {
        "q": "Why is my punch-in blocked?",
        "a": "Punch-ins are geofenced. If you are too far from the assignment location, the system will prevent the punch. Please ensure you are at the correct site and that your location permissions are granted."
      },
      {
        "q": "How do I upload custom documents?",
        "a": "Go to the Documents screen. Under 'Required Documents', you will see mandatory files. Scroll down to 'Custom Documents' and tap 'Add New' to upload additional files (PDF, JPG, PNG)."
      },
      {
        "q": "What happens if I forget to punch out?",
        "a": "If you do not punch out by midnight, the system will automatically close your shift (Auto-Close). Your timesheet will reflect 'Closed by system', and the hours may be flagged for review by your administrator."
      },
      {
        "q": "How can I view my past timesheets?",
        "a": "Tap on 'History' in the bottom navigation bar. You can view all past assignments, filter by specific dates, and download a PDF summary of your work history."
      },
    ];

    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: cs.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.6)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: faqs.map((faq) {
          final isLast = faq == faqs.last;
          return Column(
            children: [
              Theme(
                data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  collapsedIconColor: cs.primary,
                  iconColor: cs.primary,
                  tilePadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                  childrenPadding: const EdgeInsets.only(left: 20, right: 20, bottom: 20),
                  title: Text(
                    faq["q"]!,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: cs.onSurface,
                        ),
                  ),
                  children: [
                    Text(
                      faq["a"]!,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: cs.onSurfaceVariant,
                            height: 1.5,
                          ),
                    ),
                  ],
                ),
              ),
              if (!isLast)
                Divider(height: 1, indent: 20, endIndent: 20, color: cs.outlineVariant.withValues(alpha: 0.5)),
            ],
          );
        }).toList(),
      ),
    );
  }
}
