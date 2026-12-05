import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:sitepulse_engineer/core/config/api_config.dart';
import 'package:sitepulse_engineer/core/config/app_config.dart';
import 'package:sitepulse_engineer/features/contact_support/data/models/contact_ticket_model.dart';
import 'package:sitepulse_engineer/features/contact_support/data/services/contact_ticket_service.dart';
import 'package:sitepulse_engineer/shared/widgets/app_form_fields.dart';

class ContactTicketDetailScreen extends StatefulWidget {
  const ContactTicketDetailScreen({
    super.key,
    required this.initialTicket,
    this.onTicketUpdated,
  });

  final ContactTicketModel initialTicket;
  final ValueChanged<ContactTicketModel>? onTicketUpdated;

  @override
  State<ContactTicketDetailScreen> createState() =>
      _ContactTicketDetailScreenState();
}

enum _ReplyAttachmentSource { camera, files }

class _ContactTicketDetailScreenState extends State<ContactTicketDetailScreen> {
  late ContactTicketModel _ticket;
  final TextEditingController _replyCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();

  PlatformFile? _stagedFile;
  bool _refreshing = false;
  bool _sending = false;
  String? _composerError;

  @override
  void initState() {
    super.initState();
    _ticket = widget.initialTicket;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _scrollToBottom(animated: false);
      _refreshTicket();
    });
  }

  @override
  void dispose() {
    _replyCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _updateTicket(ContactTicketModel updated) {
    if (!mounted) return;
    setState(() => _ticket = updated);
    widget.onTicketUpdated?.call(updated);
  }

  void _scrollToBottom({bool animated = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollCtrl.hasClients) return;
      final target = _scrollCtrl.position.maxScrollExtent;
      if (animated) {
        _scrollCtrl.animateTo(
          target,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOut,
        );
      } else {
        _scrollCtrl.jumpTo(target);
      }
    });
  }

  void _showSnack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _refreshTicket() async {
    if (_refreshing || !mounted) return;
    setState(() => _refreshing = true);
    try {
      final fresh = await ContactTicketService.getTicketById(_ticket.id);
      if (!mounted) return;
      _updateTicket(fresh);
    } catch (_) {
      // Keep showing current ticket data silently on background refresh
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Future<void> _openAttachment(String rawUrl, {bool download = false}) async {
    try {
      final trimmed = rawUrl.trim();
      if (trimmed.isEmpty) return;
      String fullUrl = trimmed;
      if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
        final baseUrl = await resolveApiBaseUrl();
        final cleanBase = baseUrl.endsWith('/')
            ? baseUrl.substring(0, baseUrl.length - 1)
            : baseUrl;
        final cleanPath = trimmed.startsWith('/') ? trimmed : '/$trimmed';
        fullUrl = '$cleanBase$cleanPath';
      }
      if (download) {
        fullUrl = '$fullUrl${fullUrl.contains('?') ? '&' : '?'}download=1';
      }
      final uri = Uri.tryParse(fullUrl);
      if (uri != null && await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else {
        _showSnack('Could not open attachment.');
      }
    } catch (_) {
      _showSnack('Could not open attachment.');
    }
  }

  Future<void> _chooseReplyFile() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png'],
      withData: true,
    );
    if (picked == null || !mounted) return;
    final file = picked.files.single;
    if (file.size > 10 * 1024 * 1024) {
      setState(() => _composerError = 'Attachment must be 10 MB or smaller.');
      return;
    }
    if (file.bytes == null) {
      setState(() => _composerError = 'Could not read the selected file.');
      return;
    }
    setState(() {
      _stagedFile = file;
      _composerError = null;
    });
  }

  Future<void> _takeReplyPhoto() async {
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
        setState(() => _composerError = 'Photo must be 10 MB or smaller.');
        return;
      }
      final fileName = photo.name.trim().isEmpty ? 'ticket-reply.jpg' : photo.name;
      setState(() {
        _stagedFile = PlatformFile(
          name: fileName,
          size: bytes.length,
          bytes: bytes,
        );
        _composerError = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _composerError = 'Unable to open the camera. Please check camera permission.');
      }
    }
  }

  Future<void> _selectReplyAttachmentSource() async {
    final source = await showModalBottomSheet<_ReplyAttachmentSource>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.camera_alt_outlined),
              title: const Text('Take photo'),
              subtitle: const Text('Capture a photo to send with your reply'),
              onTap: () => Navigator.of(sheetContext).pop(_ReplyAttachmentSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.attach_file_rounded),
              title: const Text('Choose file'),
              subtitle: const Text('PDF, JPG, JPEG, or PNG up to 10 MB'),
              onTap: () => Navigator.of(sheetContext).pop(_ReplyAttachmentSource.files),
            ),
          ],
        ),
      ),
    );
    if (!mounted || source == null) return;
    if (source == _ReplyAttachmentSource.camera) {
      await _takeReplyPhoto();
    } else {
      await _chooseReplyFile();
    }
  }

  Future<void> _sendReply() async {
    final text = _replyCtrl.text.trim();
    if (text.isEmpty && _stagedFile == null) {
      setState(() => _composerError = 'Please enter a message or attach a file.');
      return;
    }

    setState(() {
      _sending = true;
      _composerError = null;
    });
    try {
      final updated = await ContactTicketService.replyToTicket(
        ticketId: _ticket.id,
        message: text,
        file: _stagedFile,
      );
      if (!mounted) return;
      _replyCtrl.clear();
      setState(() => _stagedFile = null);
      _updateTicket(updated);
      _scrollToBottom();
    } catch (err) {
      if (mounted) {
        setState(() {
          _composerError = ContactTicketService.extractErrorMessage(err);
        });
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _openReopenSheet() async {
    final updated = await showModalBottomSheet<ContactTicketModel>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _ReopenTicketSheet(
        ticketId: _ticket.id,
        ticketNumber: _ticket.ticketNumber,
      ),
    );
    if (!mounted || updated == null) return;
    _updateTicket(updated);
    _showSnack('Ticket ${updated.ticketNumber} reopened.');
    _scrollToBottom();
  }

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

  String _formatDateTime(DateTime date) {
    return DateFormat('${AppConfig.dateFormat}, hh:mm a').format(date);
  }

  String _formatTime(DateTime date) {
    return DateFormat('hh:mm a').format(date);
  }

  String _formatDateOnly(DateTime date) {
    return DateFormat(AppConfig.dateFormat).format(date);
  }

  Widget _buildAttachmentPill(
    BuildContext context, {
    required String url,
    required String filename,
    required bool onPrimaryBubble,
  }) {
    final colors = Theme.of(context).colorScheme;
    final fg = onPrimaryBubble ? Colors.white : colors.primary;
    final bg = onPrimaryBubble
        ? Colors.white.withValues(alpha: 0.16)
        : colors.primaryContainer.withValues(alpha: 0.5);
    final border = onPrimaryBubble
        ? Colors.white.withValues(alpha: 0.3)
        : colors.primary.withValues(alpha: 0.25);

    return Container(
      padding: const EdgeInsets.fromLTRB(10, 4, 4, 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: InkWell(
              onTap: () => _openAttachment(url),
              borderRadius: BorderRadius.circular(999),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.attach_file_rounded, size: 14, color: fg),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      filename,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: fg,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),
          Container(width: 1, height: 14, color: border),
          const SizedBox(width: 4),
          InkWell(
            onTap: () => _openAttachment(url, download: true),
            borderRadius: BorderRadius.circular(999),
            child: Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: onPrimaryBubble
                    ? Colors.white.withValues(alpha: 0.22)
                    : Colors.white,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.download_rounded,
                size: 14,
                color: fg,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSystemPill(
    BuildContext context, {
    required String text,
    required DateTime timestamp,
    bool isReopen = false,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final bg = isReopen
        ? const Color(0xFFFEF3C7)
        : (isDark
            ? theme.colorScheme.surfaceContainerHighest
            : const Color(0xFFE2E8F0));
    final fg = isReopen
        ? const Color(0xFF92400E)
        : (isDark
            ? theme.colorScheme.onSurfaceVariant
            : const Color(0xFF475569));

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 320),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(999),
            border: isReopen
                ? Border.all(color: const Color(0xFFFCD34D))
                : null,
          ),
          child: Text(
            '$text • ${_formatDateTime(timestamp)}',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: fg,
              height: 1.35,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildChatBubble(
    BuildContext context, {
    required bool isMine,
    required String senderName,
    String? message,
    String? attachmentUrl,
    String? attachmentFilename,
    required DateTime timestamp,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Align(
      alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.80,
        ),
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.fromLTRB(13, 9, 13, 8),
        decoration: BoxDecoration(
          color: isMine
              ? colors.primary
              : (isDark ? colors.surfaceContainerLow : Colors.white),
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(16),
            topRight: const Radius.circular(16),
            bottomLeft: Radius.circular(isMine ? 16 : 4),
            bottomRight: Radius.circular(isMine ? 4 : 16),
          ),
          border: isMine
              ? null
              : Border.all(
                  color: colors.outlineVariant.withValues(alpha: 0.55),
                ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 4,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!isMine) ...[
              Text(
                senderName,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.primary,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
            ],
            if (message != null && message.trim().isNotEmpty)
              Text(
                message.trim(),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: isMine ? Colors.white : colors.onSurface,
                  height: 1.45,
                  fontSize: 13.5,
                ),
              ),
            if (attachmentUrl != null && attachmentUrl.trim().isNotEmpty) ...[
              if (message != null && message.trim().isNotEmpty)
                const SizedBox(height: 8),
              _buildAttachmentPill(
                context,
                url: attachmentUrl,
                filename: attachmentFilename ?? 'Attachment',
                onPrimaryBubble: isMine,
              ),
            ],
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerRight,
              child: Text(
                _formatTime(timestamp),
                style: TextStyle(
                  fontSize: 10,
                  color: isMine
                      ? Colors.white.withValues(alpha: 0.78)
                      : colors.onSurfaceVariant.withValues(alpha: 0.75),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildChatItems(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final widgets = <Widget>[];
    String? lastDateKey;

    void maybeAddDayHeader(DateTime dt) {
      final key = _formatDateOnly(dt);
      if (key != lastDateKey) {
        lastDateKey = key;
        widgets.add(
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 6),
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(
                  color: isDark ? colors.surfaceContainerHigh : Colors.white,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: colors.outlineVariant.withValues(alpha: 0.5),
                  ),
                ),
                child: Text(
                  key,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
        );
      }
    }

    // Opening ticket message as the engineer's initial WhatsApp bubble
    maybeAddDayHeader(_ticket.createdAt);
    widgets.add(
      _buildChatBubble(
        context,
        isMine: true,
        senderName: 'You',
        message: _ticket.message,
        attachmentUrl: _ticket.attachmentUrl,
        attachmentFilename: _ticket.attachmentFilename,
        timestamp: _ticket.createdAt,
      ),
    );

    // Subsequent thread events
    for (final ev in _ticket.events) {
      if (ev.eventType == 'CREATED') {
        continue;
      }
      maybeAddDayHeader(ev.createdAt);

      if (ev.eventType == 'REPLY') {
        widgets.add(
          _buildChatBubble(
            context,
            isMine: ev.isEngineer,
            senderName: ev.isEngineer ? 'You' : ev.actorName,
            message: ev.message,
            attachmentUrl: ev.attachmentUrl,
            attachmentFilename: ev.attachmentFilename,
            timestamp: ev.createdAt,
          ),
        );
      } else if (ev.eventType == 'REOPENED') {
        final oldLbl = formatTicketStatusLabel(ev.oldValue ?? 'CLOSED');
        widgets.add(
          _buildSystemPill(
            context,
            text: 'You reopened this ticket ($oldLbl → Open)',
            timestamp: ev.createdAt,
            isReopen: true,
          ),
        );
      } else if (ev.eventType == 'STATUS_CHANGED') {
        final oldLbl = formatTicketStatusLabel(ev.oldValue ?? 'OPEN');
        final newLbl = formatTicketStatusLabel(ev.newValue ?? '');
        widgets.add(
          _buildSystemPill(
            context,
            text: '${ev.actorName} changed status: $oldLbl → $newLbl',
            timestamp: ev.createdAt,
          ),
        );
      } else if (ev.eventType == 'PRIORITY_CHANGED') {
        widgets.add(
          _buildSystemPill(
            context,
            text:
                '${ev.actorName} changed priority: ${ev.oldValue ?? ''} → ${ev.newValue ?? ''}',
            timestamp: ev.createdAt,
          ),
        );
      }
    }

    if (!_ticket.hasAdminReply && _ticket.isActive) {
      widgets.add(
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Center(
            child: Text(
              'Support team will respond here shortly.',
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.onSurfaceVariant,
                fontStyle: FontStyle.italic,
              ),
            ),
          ),
        ),
      );
    }

    return widgets;
  }

  Widget _buildBottomComposer(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    if (_ticket.canReopen) {
      return Container(
        decoration: BoxDecoration(
          color: isDark ? colors.surfaceContainerLow : Colors.white,
          border: Border(
            top: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.6)),
          ),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Row(
              children: [
                Icon(
                  Icons.lock_outline_rounded,
                  size: 18,
                  color: colors.onSurfaceVariant,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Ticket is ${formatTicketStatusLabel(_ticket.status)}',
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        'Still facing this issue? Reopen to continue the discussion.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                FilledButton.icon(
                  onPressed: _openReopenSheet,
                  icon: const Icon(Icons.refresh_rounded, size: 17),
                  label: const Text('Reopen'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: isDark ? colors.surfaceContainerLow : Colors.white,
        border: Border(
          top: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.6)),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_stagedFile != null) ...[
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: colors.primaryContainer.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.attach_file_rounded,
                          size: 16, color: colors.primary),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          _stagedFile!.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colors.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      InkWell(
                        onTap: _sending
                            ? null
                            : () => setState(() => _stagedFile = null),
                        child: Icon(Icons.close_rounded,
                            size: 18, color: colors.error),
                      ),
                    ],
                  ),
                ),
              ],
              if (_composerError != null) ...[
                Padding(
                  padding: const EdgeInsets.only(left: 6, bottom: 6),
                  child: Text(
                    _composerError!,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.error,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  IconButton(
                    tooltip: 'Attach a photo or file',
                    onPressed: _sending ? null : _selectReplyAttachmentSource,
                    icon: Icon(
                      Icons.attach_file_rounded,
                      color: colors.primary,
                    ),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _replyCtrl,
                      enabled: !_sending,
                      minLines: 1,
                      maxLines: 4,
                      textCapitalization: TextCapitalization.sentences,
                      onChanged: (_) {
                        if (_composerError != null) {
                          setState(() => _composerError = null);
                        }
                      },
                      decoration: InputDecoration(
                        hintText: 'Type a message...',
                        isDense: true,
                        filled: true,
                        fillColor: isDark
                            ? colors.surfaceContainerHighest.withValues(alpha: 0.45)
                            : const Color(0xFFF1F5F9),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(22),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 42,
                    height: 42,
                    child: FilledButton(
                      onPressed: _sending ? null : _sendReply,
                      style: FilledButton.styleFrom(
                        padding: EdgeInsets.zero,
                        shape: const CircleBorder(),
                      ),
                      child: _sending
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.send_rounded, size: 19),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final stColors = _statusColors(_ticket.status);
    final chatItems = _buildChatItems(context);

    return Scaffold(
      backgroundColor: isDark ? colors.surface : const Color(0xFFF1F5F9),
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _ticket.ticketNumber,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    _ticket.categoryLabel,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: stColors.bg,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                _ticket.statusLabel,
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
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            decoration: BoxDecoration(
              color: isDark ? colors.surfaceContainerLow : Colors.white,
              border: Border(
                bottom: BorderSide(
                  color: colors.outlineVariant.withValues(alpha: 0.5),
                ),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _ticket.subject,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${_ticket.priorityLabel} Priority • Opened ${_formatDateTime(_ticket.createdAt)}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _refreshTicket,
              color: colors.primary,
              child: ListView(
                controller: _scrollCtrl,
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 18),
                children: chatItems,
              ),
            ),
          ),
          _buildBottomComposer(context),
        ],
      ),
    );
  }
}

class _ReopenTicketSheet extends StatefulWidget {
  const _ReopenTicketSheet({
    required this.ticketId,
    required this.ticketNumber,
  });

  final String ticketId;
  final String ticketNumber;

  @override
  State<_ReopenTicketSheet> createState() => _ReopenTicketSheetState();
}

class _ReopenTicketSheetState extends State<_ReopenTicketSheet> {
  final TextEditingController _reasonCtrl = TextEditingController();
  String? _reasonError;
  String? _submitError;
  bool _reopening = false;

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleReopen() async {
    final reason = _reasonCtrl.text.trim();
    if (reason.length < 5) {
      setState(() {
        _reasonError = 'Please enter a brief reason (at least 5 characters).';
        _submitError = null;
      });
      return;
    }
    if (reason.length > 1000) {
      setState(() {
        _reasonError = 'Reason must be 1000 characters or fewer.';
        _submitError = null;
      });
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _reasonError = null;
      _submitError = null;
      _reopening = true;
    });

    try {
      final updated = await ContactTicketService.reopenTicket(
        ticketId: widget.ticketId,
        reason: reason,
      );
      if (!mounted) return;
      Navigator.of(context).pop(updated);
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _reopening = false;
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
            'Reopen Ticket ${widget.ticketNumber}',
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Let the support team know why this issue still needs attention. The ticket will move back to Open.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 18),
          AppTextArea(
            label: 'Reason for reopening',
            controller: _reasonCtrl,
            enabled: !_reopening,
            errorText: _reasonError,
            minLines: 3,
            maxLines: 5,
            onChanged: (_) {
              if (_reasonError != null) {
                setState(() => _reasonError = null);
              }
            },
          ),
          if (_submitError != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.errorContainer.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: colors.error.withValues(alpha: 0.4),
                ),
              ),
              child: Text(
                _submitError!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.error,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              TextButton(
                onPressed: _reopening ? null : () => Navigator.of(context).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton.icon(
                onPressed: _reopening ? null : _handleReopen,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: Text(_reopening ? 'Reopening...' : 'Reopen Ticket'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
