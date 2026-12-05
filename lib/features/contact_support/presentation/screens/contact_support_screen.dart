import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import 'package:sitepulse_engineer/core/config/app_config.dart';
import 'package:sitepulse_engineer/features/contact_support/data/models/contact_ticket_model.dart';
import 'package:sitepulse_engineer/features/contact_support/data/services/contact_ticket_service.dart';
import 'package:sitepulse_engineer/features/contact_support/presentation/screens/contact_ticket_detail_screen.dart';
import 'package:sitepulse_engineer/shared/widgets/app_file_upload_card.dart';
import 'package:sitepulse_engineer/shared/widgets/app_form_fields.dart';

class ContactSupportScreen extends StatefulWidget {
  const ContactSupportScreen({super.key});

  @override
  State<ContactSupportScreen> createState() => _ContactSupportScreenState();
}

class _ContactSupportScreenState extends State<ContactSupportScreen> {
  static const List<({String value, String label})> _statusFilters = [
    (value: 'ALL', label: 'All tickets'),
    (value: 'OPEN', label: 'Open'),
    (value: 'IN_PROGRESS', label: 'In Progress'),
    (value: 'RESOLVED', label: 'Resolved'),
    (value: 'CLOSED', label: 'Closed'),
  ];

  List<ContactTicketModel> _tickets = [];
  String _statusFilter = 'ALL';
  final Map<String, DateTime> _lastReadAdminReplyAt = {};
  bool _loading = true;
  bool _hasError = false;

  @override
  void initState() {
    super.initState();
    _loadTickets();
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _loadTickets() async {
    setState(() {
      _loading = true;
      _hasError = false;
    });
    try {
      final list = await ContactTicketService.getMyTickets();
      if (!mounted) return;
      setState(() => _tickets = list);
    } catch (_) {
      if (mounted) {
        setState(() => _hasError = true);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _formatDate(DateTime date) {
    return DateFormat(AppConfig.dateFormat).format(date);
  }

  DateTime? _latestAdminReplyAt(ContactTicketModel ticket) {
    for (final event in ticket.events.reversed) {
      if (event.eventType == 'REPLY' && !event.isEngineer) {
        return event.createdAt;
      }
    }
    return ticket.hasAdminReply ? ticket.updatedAt : null;
  }

  bool _hasUnreadAdminReply(ContactTicketModel ticket) {
    final latestReplyAt = _latestAdminReplyAt(ticket);
    if (latestReplyAt == null) return false;
    final lastReadAt = _lastReadAdminReplyAt[ticket.id];
    return lastReadAt == null || latestReplyAt.isAfter(lastReadAt);
  }

  Future<void> _openTicketChat(ContactTicketModel ticket) async {
    final latestReplyAt = _latestAdminReplyAt(ticket);
    if (latestReplyAt != null) {
      setState(() => _lastReadAdminReplyAt[ticket.id] = latestReplyAt);
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ContactTicketDetailScreen(
          initialTicket: ticket,
          onTicketUpdated: (updated) {
            if (!mounted) return;
            final latestReplyAt = _latestAdminReplyAt(updated);
            setState(() {
              if (latestReplyAt != null) {
                _lastReadAdminReplyAt[updated.id] = latestReplyAt;
              }
              _tickets = _tickets
                  .map((t) => t.id == updated.id ? updated : t)
                  .toList();
            });
          },
        ),
      ),
    );
  }

  Future<void> _openCreateTicketSheet() async {
    final created = await showModalBottomSheet<ContactTicketModel>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => const _CreateTicketSheet(),
    );
    if (!mounted || created == null) return;
    _showSnack('Support ticket ${created.ticketNumber} submitted.');
    await _loadTickets();
  }

  Future<void> _openStatusFilter() async {
    var draftStatus = _statusFilter;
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
              Text(
                'Filter support tickets',
                style: Theme.of(sheetContext)
                    .textTheme
                    .titleLarge
                    ?.copyWith(fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 20),
              AppDropdownField<String>(
                value: draftStatus,
                label: 'Status',
                icon: const Icon(Icons.keyboard_arrow_down_rounded),
                items: _statusFilters
                    .map(
                      (filter) => DropdownMenuItem<String>(
                        value: filter.value,
                        child: Text(filter.label),
                      ),
                    )
                    .toList(),
                onChanged: (value) => setSheetState(
                  () => draftStatus = value ?? 'ALL',
                ),
              ),
              const SizedBox(height: 32),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () {
                        draftStatus = 'ALL';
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

    if (applied == true && mounted) {
      setState(() => _statusFilter = draftStatus);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final activeCount = _tickets.where((t) => t.isActive).length;
    final filteredTickets = _statusFilter == 'ALL'
        ? _tickets
        : _tickets.where((ticket) => ticket.status == _statusFilter).toList();

    return Scaffold(
      backgroundColor: isDark ? colors.surface : const Color(0xFFF6F8FC),
      appBar: AppBar(
        title: const Text('Support Tickets'),
        actions: [
          IconButton(
            icon: Badge(
              isLabelVisible: _statusFilter != 'ALL',
              child: const Icon(Icons.filter_alt_outlined),
            ),
            tooltip: 'Filter by status',
            onPressed: _loading ? null : _openStatusFilter,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _loading ? null : _openCreateTicketSheet,
        icon: const Icon(Icons.add_comment_rounded),
        label: const Text('New Ticket'),
      ),
      body: RefreshIndicator(
        onRefresh: _loadTickets,
        color: colors.primary,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  _ContactIntroBanner(
                    totalCount: _tickets.length,
                    activeCount: activeCount,
                  ),
                  const SizedBox(height: 20),
                  if (_loading)
                    const Padding(
                      padding: EdgeInsets.only(top: 56),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (_hasError && _tickets.isEmpty)
                    _ContactStatusCard(
                      icon: Icons.cloud_off_outlined,
                      title: 'Support tickets are unavailable',
                      message: 'Pull down to try again.',
                      actionLabel: 'Try again',
                      onAction: _loadTickets,
                    )
                  else if (_tickets.isEmpty)
                    _ContactStatusCard(
                      icon: Icons.support_agent_rounded,
                      title: 'No support tickets yet',
                      message:
                          'Have a question about attendance, payroll, leave, or the app? Submit a ticket and receive support here.',
                      actionLabel: 'New ticket',
                      actionIcon: Icons.add_comment_rounded,
                      onAction: _openCreateTicketSheet,
                    )
                  else
                    ...filteredTickets.map(
                      (ticket) => Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: _ContactTicketListCard(
                          key: ValueKey(ticket.id),
                          ticket: ticket,
                          formattedDate: _formatDate(ticket.createdAt),
                          showUnreadReply: _hasUnreadAdminReply(ticket),
                          onTap: () => _openTicketChat(ticket),
                        ),
                      ),
                    ),
                  if (!_loading && _tickets.isNotEmpty && filteredTickets.isEmpty)
                    _ContactStatusCard(
                      icon: Icons.filter_alt_off_rounded,
                      title: 'No ${_statusFilters.firstWhere((filter) => filter.value == _statusFilter).label.toLowerCase()}',
                      message: 'Choose another status filter or pull down to refresh.',
                      actionLabel: 'Show all tickets',
                      onAction: () => setState(() => _statusFilter = 'ALL'),
                    ),
                ]),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _TicketAttachmentSource { camera, files }

class _CreateTicketSheet extends StatefulWidget {
  const _CreateTicketSheet();

  @override
  State<_CreateTicketSheet> createState() => _CreateTicketSheetState();
}

class _CreateTicketSheetState extends State<_CreateTicketSheet> {
  static const List<({String value, String label})> _categories = [
    (value: 'ATTENDANCE', label: 'Attendance'),
    (value: 'PAYROLL', label: 'Payroll & Payouts'),
    (value: 'LEAVE', label: 'Leave & Resignation'),
    (value: 'DOCUMENTS', label: 'Documents'),
    (value: 'APP_ISSUE', label: 'App Issue'),
    (value: 'OTHER', label: 'Other'),
  ];

  static const List<({String value, String label})> _priorities = [
    (value: 'LOW', label: 'Low'),
    (value: 'MEDIUM', label: 'Medium'),
    (value: 'HIGH', label: 'High'),
  ];

  final TextEditingController _subjectCtrl = TextEditingController();
  final TextEditingController _messageCtrl = TextEditingController();
  String _category = 'ATTENDANCE';
  String _priority = 'MEDIUM';
  PlatformFile? _selectedFile;
  String? _subjectError;
  String? _messageError;
  String? _fileError;
  String? _submitError;
  bool _submitting = false;

  @override
  void dispose() {
    _subjectCtrl.dispose();
    _messageCtrl.dispose();
    super.dispose();
  }

  Future<void> _chooseFile() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png'],
      withData: true,
    );
    if (picked == null || !mounted) return;
    final file = picked.files.single;
    if (file.size > 10 * 1024 * 1024) {
      setState(() => _fileError = 'File must be 10 MB or smaller.');
      return;
    }
    if (file.bytes == null) {
      setState(() => _fileError = 'Could not read the selected file.');
      return;
    }
    setState(() {
      _selectedFile = file;
      _fileError = null;
    });
  }

  Future<void> _takePhoto() async {
    try {
      final photo = await ImagePicker().pickImage(
        source: ImageSource.camera,
        imageQuality: 80,
        maxWidth: 1800,
        maxHeight: 1800,
      );
      if (photo == null || !mounted) return;
      final bytes = await photo.readAsBytes();
      if (bytes.length > 10 * 1024 * 1024) {
        setState(() => _fileError = 'Photo must be 10 MB or smaller.');
        return;
      }
      final fileName = photo.name.trim().isEmpty ? 'ticket-photo.jpg' : photo.name;
      setState(() {
        _selectedFile = PlatformFile(
          name: fileName,
          size: bytes.length,
          bytes: bytes,
        );
        _fileError = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _fileError = 'Unable to open the camera. Please check camera permission.');
      }
    }
  }

  Future<void> _selectAttachmentSource() async {
    final source = await showModalBottomSheet<_TicketAttachmentSource>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.camera_alt_outlined),
              title: const Text('Take photo'),
              subtitle: const Text('Capture a screenshot or document'),
              onTap: () => Navigator.of(sheetContext).pop(_TicketAttachmentSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.attach_file_rounded),
              title: const Text('Choose file'),
              subtitle: const Text('PDF, JPG, JPEG, or PNG up to 10 MB'),
              onTap: () => Navigator.of(sheetContext).pop(_TicketAttachmentSource.files),
            ),
          ],
        ),
      ),
    );
    if (!mounted || source == null) return;
    if (source == _TicketAttachmentSource.camera) {
      await _takePhoto();
    } else {
      await _chooseFile();
    }
  }

  Future<void> _handleSubmit() async {
    final subject = _subjectCtrl.text.trim();
    final message = _messageCtrl.text.trim();

    final nextSubjectError = subject.length < 3
        ? 'Please enter a subject (at least 3 characters).'
        : subject.length > 200
            ? 'Subject must be 200 characters or less.'
            : null;
    final nextMessageError = message.length < 10
        ? 'Please describe your issue in at least 10 characters.'
        : message.length > 2000
            ? 'Description must be 2000 characters or less.'
            : null;

    if (nextSubjectError != null || nextMessageError != null) {
      setState(() {
        _subjectError = nextSubjectError;
        _messageError = nextMessageError;
        _submitError = null;
      });
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _subjectError = null;
      _messageError = null;
      _submitError = null;
      _submitting = true;
    });

    try {
      final created = await ContactTicketService.createTicket(
        category: _category,
        priority: _priority,
        subject: subject,
        message: message,
        file: _selectedFile,
      );
      if (!mounted) return;
      Navigator.of(context).pop(created);
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _submitError = ContactTicketService.extractErrorMessage(err);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        24,
        8,
        24,
        24 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Support Tickets',
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Raise a support ticket and communicate with our admin support team.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 20),
          AppDropdownField<String>(
            label: 'Category',
            value: _category,
            enabled: !_submitting,
            items: _categories
                .map(
                  (item) => DropdownMenuItem<String>(
                    value: item.value,
                    child: Text(item.label),
                  ),
                )
                .toList(),
            onChanged: (val) {
              if (val != null) {
                setState(() => _category = val);
              }
            },
          ),
          const SizedBox(height: 16),
          Text(
            'Priority',
            style: theme.textTheme.labelMedium?.copyWith(
              color: colors.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: _priorities.map((p) {
              final isSelected = _priority == p.value;
              return Expanded(
                child: Padding(
                  padding: EdgeInsets.only(right: p.value == 'HIGH' ? 0 : 8),
                  child: ChoiceChip(
                    label: Center(child: Text(p.label)),
                    selected: isSelected,
                    showCheckmark: false,
                    onSelected: _submitting
                        ? null
                        : (_) => setState(() => _priority = p.value),
                    selectedColor: colors.primaryContainer,
                    labelStyle: TextStyle(
                      fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                      color: isSelected
                          ? colors.onPrimaryContainer
                          : colors.onSurfaceVariant,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(
                        color: isSelected ? colors.primary : colors.outlineVariant,
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 16),
          AppTextField(
            label: 'Subject',
            controller: _subjectCtrl,
            enabled: !_submitting,
            hintText: 'Brief summary of your query',
            errorText: _subjectError,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.next,
            onChanged: (_) {
              if (_subjectError != null) {
                setState(() => _subjectError = null);
              }
            },
          ),
          const SizedBox(height: 16),
          AppTextArea(
            label: 'Message',
            controller: _messageCtrl,
            enabled: !_submitting,
            errorText: _messageError,
            minLines: 4,
            maxLines: 6,
            onChanged: (_) {
              if (_messageError != null) {
                setState(() => _messageError = null);
              }
            },
          ),
          const SizedBox(height: 16),
          AppFileUploadCard(
            uploadLabel: 'Attach screenshot or PDF (Optional)',
            supportText: 'PDF, JPG or PNG up to 10 MB',
            fileName: _selectedFile?.name,
            fileSizeBytes: _selectedFile?.size,
            enabled: !_submitting,
            onTap: _selectAttachmentSource,
            onClear: () => setState(() {
              _selectedFile = null;
              _fileError = null;
            }),
          ),
          if (_fileError != null) ...[
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Text(
                _fileError!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.error,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
          if (_submitError != null) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.errorContainer.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: colors.error.withValues(alpha: 0.4),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.error_outline_rounded,
                    color: colors.error,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _submitError!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.error,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 22),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              TextButton(
                onPressed: _submitting ? null : () => Navigator.of(context).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: _submitting ? null : _handleSubmit,
                child: Text(_submitting ? 'Submitting...' : 'Submit Ticket'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ContactIntroBanner extends StatelessWidget {
  const _ContactIntroBanner({
    required this.totalCount,
    required this.activeCount,
  });

  final int totalCount;
  final int activeCount;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final subtitle = totalCount == 0
        ? 'Reach your admin support team and track ticket resolutions.'
        : '$activeCount active • $totalCount ${totalCount == 1 ? 'ticket' : 'tickets'} submitted';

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
              color: Colors.white.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(
              Icons.support_agent_rounded,
              color: Colors.white,
              size: 26,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Support Tickets',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                      ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Colors.white.withValues(alpha: 0.88),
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
}

class _ContactStatusCard extends StatelessWidget {
  const _ContactStatusCard({
    required this.icon,
    required this.title,
    required this.message,
    required this.actionLabel,
    required this.onAction,
    this.actionIcon = Icons.refresh_rounded,
  });

  final IconData icon;
  final String title;
  final String message;
  final String actionLabel;
  final IconData actionIcon;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      decoration: BoxDecoration(
        color: isDark ? colors.surfaceContainerLow : Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: colors.outlineVariant.withValues(alpha: 0.55),
        ),
      ),
      child: Column(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: colors.primaryContainer.withValues(alpha: 0.7),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: colors.primary, size: 28),
          ),
          const SizedBox(height: 14),
          Text(
            title,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: onAction,
            icon: Icon(actionIcon, size: 18),
            label: Text(actionLabel),
          ),
        ],
      ),
    );
  }
}

class _ContactTicketListCard extends StatelessWidget {
  const _ContactTicketListCard({
    super.key,
    required this.ticket,
    required this.formattedDate,
    required this.showUnreadReply,
    required this.onTap,
  });

  final ContactTicketModel ticket;
  final String formattedDate;
  final bool showUnreadReply;
  final VoidCallback onTap;

  ({Color bg, Color fg}) _statusColors(String status) {
    switch (status.toUpperCase()) {
      case 'IN_PROGRESS':
        return (bg: const Color(0xFFDBEAFE), fg: const Color(0xFF1D4ED8));
      case 'RESOLVED':
        return (bg: const Color(0xFFD1FAE5), fg: const Color(0xFF047857));
      case 'CLOSED':
        return (bg: const Color(0xFFE2E8F0), fg: const Color(0xFF475569));
      case 'OPEN':
      default:
        return (bg: const Color(0xFFFEF3C7), fg: const Color(0xFFB45309));
    }
  }

  ({Color bg, Color fg}) _priorityColors(String priority) {
    switch (priority.toUpperCase()) {
      case 'HIGH':
        return (bg: const Color(0xFFFEE2E2), fg: const Color(0xFFB91C1C));
      case 'LOW':
        return (bg: const Color(0xFFF1F5F9), fg: const Color(0xFF475569));
      case 'MEDIUM':
      default:
        return (bg: const Color(0xFFEFF6FF), fg: const Color(0xFF1E40AF));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final stColors = _statusColors(ticket.status);
    final prColors = _priorityColors(ticket.priority);
    final hasAttachment = ticket.attachmentFilename != null &&
        ticket.attachmentFilename!.trim().isNotEmpty;
    final replyCount = ticket.events
        .where((event) => event.eventType == 'REPLY' && !event.isEngineer)
        .length;

    return Container(
      decoration: BoxDecoration(
        color: isDark ? colors.surfaceContainerLow : Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: colors.outlineVariant.withValues(alpha: 0.55),
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: colors.primaryContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        ticket.categoryIcon,
                        color: colors.primary,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                ticket.ticketNumber,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: colors.primary,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.4,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '• $formattedDate',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            ticket.subject,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: colors.onSurface,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: stColors.bg,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        ticket.statusLabel,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: stColors.fg,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerHighest.withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        ticket.categoryLabel,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: prColors.bg,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '${ticket.priorityLabel} Priority',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: prColors.fg,
                        ),
                      ),
                    ),
                    if (hasAttachment)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: colors.primaryContainer.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.attach_file_rounded,
                              size: 12,
                              color: colors.primary,
                            ),
                            const SizedBox(width: 3),
                            Text(
                              'Attachment',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: colors.primary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (showUnreadReply)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFECFDF5),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.chat_bubble_outline_rounded,
                              size: 12,
                              color: Color(0xFF047857),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              replyCount > 0
                                  ? '$replyCount ${replyCount == 1 ? 'reply' : 'replies'}'
                                  : 'Replied',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF047857),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
