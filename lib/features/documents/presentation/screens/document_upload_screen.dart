import "dart:io";

import "package:file_picker/file_picker.dart";
import "package:flutter/material.dart";
import "package:flutter/services.dart";
import "package:flutter_bloc/flutter_bloc.dart";
import "package:image_picker/image_picker.dart";
import "package:open_filex/open_filex.dart";
import "package:share_plus/share_plus.dart";

import "package:sitepulse_engineer/core/storage/session_store.dart";
import "package:sitepulse_engineer/core/utils/formatters.dart";
import "package:sitepulse_engineer/shared/models/engineer_document_model.dart";
import "package:sitepulse_engineer/features/documents/data/services/documents_service.dart";
import "package:sitepulse_engineer/shared/widgets/image_viewer.dart";
import "package:sitepulse_engineer/shared/widgets/status_chip.dart";
import "package:sitepulse_engineer/shared/widgets/app_form_fields.dart";
import "package:sitepulse_engineer/shared/widgets/app_date_picker.dart";
import "package:sitepulse_engineer/features/documents/presentation/bloc/documents_bloc.dart";
import "package:sitepulse_engineer/core/error/error_handler.dart";
import "package:sitepulse_engineer/core/services/required_documents_store.dart";

import "../../../../core/theme/app_colors_extension.dart";

class DocumentUploadScreen extends StatelessWidget {
  final DocumentsBloc? bloc;

  const DocumentUploadScreen({super.key, this.bloc});

  @override
  Widget build(BuildContext context) {
    if (bloc != null) {
      return BlocProvider.value(
        value: bloc!,
        child: const _DocumentUploadView(),
      );
    }
    try {
      final existing = context.read<DocumentsBloc>();
      return BlocProvider.value(
        value: existing,
        child: const _DocumentUploadView(),
      );
    } catch (_) {
      return BlocProvider(
        create: (_) => DocumentsBloc()
          ..add(LoadDocumentsRequested(
              sessionToken: (SessionStore.current?.token ?? "").trim())),
        child: const _DocumentUploadView(),
      );
    }
  }
}

enum _DocFilter { all, actionNeeded, inReview, approved }

class _DocumentUploadView extends StatefulWidget {
  const _DocumentUploadView();

  @override
  State<_DocumentUploadView> createState() => _DocumentUploadViewState();
}

class _DocumentUploadViewState extends State<_DocumentUploadView> {
  _DocFilter _selectedFilter = _DocFilter.all;
  Set<String>? _requiredDocumentTypes;
  Map<String, DocumentTypeDefinition> _configuredDocumentTypes = const {};
  bool _isSelectionMode = false;
  final Set<String> _selectedDocKeys = <String>{};

  String get _token => (SessionStore.current?.token ?? "").trim();

  String _docSelectionKey(EngineerDocument doc) {
    final id = doc.id.trim();
    if (id.isNotEmpty && id != "-1") return "id::$id";
    return "local::${doc.documentType}::${doc.documentName}::${doc.fileUrl}";
  }

  void _enterSelectionMode([EngineerDocument? initialDoc]) {
    HapticFeedback.mediumImpact();
    setState(() {
      _isSelectionMode = true;
      if (initialDoc != null && initialDoc.fileUrl.trim().isNotEmpty) {
        _selectedDocKeys.add(_docSelectionKey(initialDoc));
      }
    });
  }

  void _exitSelectionMode() {
    if (!_isSelectionMode && _selectedDocKeys.isEmpty) return;
    setState(() {
      _isSelectionMode = false;
      _selectedDocKeys.clear();
    });
  }

  void _toggleDocSelection(EngineerDocument doc) {
    if (doc.fileUrl.trim().isEmpty) return;
    final key = _docSelectionKey(doc);
    setState(() {
      if (_selectedDocKeys.contains(key)) {
        _selectedDocKeys.remove(key);
      } else {
        _selectedDocKeys.add(key);
      }
    });
  }

  void _toggleSelectAllVisible(List<EngineerDocument> visibleDocs) {
    final visibleKeys = visibleDocs.map(_docSelectionKey).toSet();
    final allSelected =
        visibleKeys.isNotEmpty && visibleKeys.every(_selectedDocKeys.contains);
    setState(() {
      if (allSelected) {
        _selectedDocKeys.removeAll(visibleKeys);
      } else {
        _selectedDocKeys.addAll(visibleKeys);
      }
    });
  }

  Future<void> _sharePreparedFiles(
      BuildContext context, List<String> paths) async {
    try {
      final box = context.findRenderObject() as RenderBox?;
      final origin =
          box != null ? box.localToGlobal(Offset.zero) & box.size : null;
      final xFiles = paths.map((p) => XFile(p)).toList(growable: false);
      final subject = xFiles.length == 1
          ? "SitePulse Document"
          : "SitePulse Documents (${xFiles.length})";
      await Share.shareXFiles(
        xFiles,
        subject: subject,
        sharePositionOrigin: origin,
      );
    } catch (e) {
      if (!context.mounted) return;
      final appError = ErrorHandler.handle(e);
      _showSnackBar(
        context,
        "Unable to open share sheet. ${appError.userMessage}",
        isError: true,
      );
    }
  }

  @override
  void initState() {
    super.initState();
    _requiredDocumentTypes = RequiredDocumentsStore.requiredTypes.value;
    RequiredDocumentsStore.requiredTypes
        .addListener(_onRequiredDocumentsChanged);
    RequiredDocumentsStore.refresh(token: _token);
    _loadConfiguredDocumentTypes();
  }

  @override
  void dispose() {
    RequiredDocumentsStore.requiredTypes
        .removeListener(_onRequiredDocumentsChanged);
    super.dispose();
  }

  void _onRequiredDocumentsChanged() {
    if (mounted) {
      setState(() =>
          _requiredDocumentTypes = RequiredDocumentsStore.requiredTypes.value);
    }
  }

  Future<void> _loadConfiguredDocumentTypes() async {
    if (_token.isEmpty) return;
    try {
      final types = await DocumentsService().documentTypes(token: _token);
      if (!mounted) return;
      setState(() {
        _configuredDocumentTypes = {
          for (final type in types) type.code.trim().toLowerCase(): type,
        };
      });
    } catch (_) {
      // Keep built-in labels as an offline fallback.
    }
  }

  List<_DocumentDefinition> _configuredDefinitions() {
    final types = {...?_requiredDocumentTypes};
    for (final configured in _configuredDocumentTypes.values) {
      if (configured.departmentApplicability == "optional") types.add(configured.code);
    }
    return _getDefinitionsForRequiredTypes(types).map((definition) {
        final configured =
            _configuredDocumentTypes[definition.type.trim().toLowerCase()];
        return definition.copyWith(
          displayName: configured?.name.isNotEmpty == true ? configured!.name : definition.displayName,
          isRequired: _requiredDocumentTypes?.contains(definition.type) ?? false,
        );
      }).toList();
  }

  void _showSnackBar(BuildContext context, String message,
      {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Theme.of(context).colorScheme.error : null,
      ),
    );
  }

  Future<void> _addCustomDocument(
      BuildContext context, DocumentsState state) async {
    final values = await _showDocumentDetailsSheet(
      context,
      const [
        DocumentFieldDefinition(
          key: "document_name",
          label: "Document Name",
          fieldType: "text",
          required: true,
          options: [],
        ),
      ],
    );
    if (values == null) return;

    final trimmed = values["document_name"]?.toString().trim() ?? "";
    final customError = _validateCustomDocumentName(trimmed);
    if (customError != null) {
      if (!context.mounted) return;
      _showSnackBar(context, customError, isError: true);
      return;
    }

    if (!context.mounted) return;
    await _handleUpload(
      context: context,
      definition: _customDefinition,
      customDocumentName: trimmed,
      busyKey: "custom::$trimmed",
      state: state,
    );
  }

  Future<void> _handleUpload({
    required BuildContext context,
    required _DocumentDefinition definition,
    required String busyKey,
    required DocumentsState state,
    String? customDocumentName,
  }) async {
    if (state.busyKeys.contains(busyKey)) return;

    if (definition.type != "other") {
      EngineerDocument? existingDoc;
      for (final d in state.documents) {
        if (d.documentType == definition.type) {
          existingDoc = d;
          break;
        }
      }
      if (existingDoc != null &&
          existingDoc.verificationStatus.trim().toUpperCase() == "APPROVED") {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text("Replace Approved Document?"),
            content: Text(
              "Your ${definition.displayName} is already approved. Uploading a new file will replace the current document and submit it for Admin review.\n\nDo you want to continue?",
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text("Cancel"),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text("Replace & Upload"),
              ),
            ],
          ),
        );
        if (confirmed != true || !context.mounted) return;
      }
    }

    final configuredType = await DocumentsService().documentType(
      token: _token,
      documentType: definition.type,
    );
    if (!context.mounted) return;
    final fieldDefinitions =
        configuredType?.fields ?? const <DocumentFieldDefinition>[];
    final effectiveDefinition = configuredType == null
        ? definition
        : definition.copyWith(
            displayName: configuredType.name.isEmpty
                ? definition.displayName
                : configuredType.name,
            allowedExtensions: configuredType.extensions.isEmpty
                ? definition.allowedExtensions
                : configuredType.extensions,
            uploadSources: configuredType.sources.isEmpty
                ? (definition.allowsCameraOrGallery
                    ? const ["files", "camera", "gallery"]
                    : const ["files"])
                : configuredType.sources,
          );
    final fieldValues =
        await _showDocumentDetailsSheet(context, fieldDefinitions);
    if (fieldValues == null) return;
    if (!context.mounted) return;
    final selected = await _pickFile(context, effectiveDefinition);
    if (selected == null) return;

    final validationError = _validateSelectedFile(
        definition: effectiveDefinition,
        selected: selected,
        customDocumentName: customDocumentName);
    if (validationError != null) {
      if (!context.mounted) return;
      _showSnackBar(context, validationError, isError: true);
      return;
    }

    final token = _token;
    if (token.isEmpty) {
      if (!context.mounted) return;
      _showSnackBar(context, "Session expired. Please login again.",
          isError: true);
      return;
    }

    if (!context.mounted) return;
    context.read<DocumentsBloc>().add(UploadDocumentRequested(
          sessionToken: token,
          documentType: definition.type,
          documentName: customDocumentName ?? definition.displayName,
          bytes: selected.bytes,
          originalFileName: selected.fileName,
          contentType: selected.contentType,
          sizeBytes: selected.sizeBytes,
          fileExtension: selected.fileExtension,
          fieldValues: fieldValues,
          busyKey: busyKey,
        ));
  }

  Future<Map<String, dynamic>?> _showDocumentDetailsSheet(
    BuildContext context,
    List<DocumentFieldDefinition> fields,
  ) {
    if (fields.isEmpty) return Future.value({});
    return showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _DocumentDetailsSheet(fields: fields),
    );
  }

  Future<_SelectedUploadFile?> _pickFile(
      BuildContext context, _DocumentDefinition definition) async {
    if (definition.uploadSources.any((source) => source != "files")) {
      final source = await showModalBottomSheet<_DocumentPickSource>(
        context: context,
        showDragHandle: true,
        builder: (_) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (definition.uploadSources.contains("camera"))
                ListTile(
                  leading: const Icon(Icons.camera_alt_outlined),
                  title: const Text("Camera"),
                  onTap: () =>
                      Navigator.of(context).pop(_DocumentPickSource.camera),
                ),
              if (definition.uploadSources.contains("gallery"))
                ListTile(
                  leading: const Icon(Icons.photo_library_outlined),
                  title: const Text("Gallery"),
                  onTap: () =>
                      Navigator.of(context).pop(_DocumentPickSource.gallery),
                ),
              if (definition.uploadSources.contains("files"))
                ListTile(
                  leading: const Icon(Icons.attach_file_rounded),
                  title: const Text("Files"),
                  onTap: () =>
                      Navigator.of(context).pop(_DocumentPickSource.files),
                ),
            ],
          ),
        ),
      );

      if (source == null) return null;
      if (!context.mounted) return null;
      switch (source) {
        case _DocumentPickSource.camera:
          return _pickWithImagePicker(context, ImageSource.camera);
        case _DocumentPickSource.gallery:
          return _pickWithImagePicker(context, ImageSource.gallery);
        case _DocumentPickSource.files:
          return _pickWithFilePicker(context,
              allowedExtensions: _pickerExtensionsForDefinition(definition));
      }
    }

    return _pickWithFilePicker(context,
        allowedExtensions: _pickerExtensionsForDefinition(definition));
  }

  Future<_SelectedUploadFile?> _pickWithFilePicker(BuildContext context,
      {required List<String> allowedExtensions}) async {
    try {
      final result = await FilePicker.platform.pickFiles(
        withData: true,
        type: FileType.custom,
        allowedExtensions: allowedExtensions,
      );
      if (result == null || result.files.isEmpty) return null;

      final file = result.files.single;
      final bytes = file.bytes;
      if (bytes == null) {
        throw "Unable to read the selected file";
      }

      final name = file.name.trim();
      final prepared = _prepareSelectedFile(
        fileName: name,
        bytes: bytes,
        explicitSize: file.size,
      );
      return prepared;
    } catch (e) {
      if (context.mounted) {
        final appError = ErrorHandler.handle(e);
        _showSnackBar(context, appError.userMessage, isError: true);
      }
      return null;
    }
  }

  Future<_SelectedUploadFile?> _pickWithImagePicker(
      BuildContext context, ImageSource source) async {
    try {
      final imagePicker = ImagePicker();
      final file = await imagePicker.pickImage(
        source: source,
        imageQuality: 75,
        maxWidth: 1800,
        maxHeight: 1800,
      );
      if (file == null) return null;

      final bytes = await file.readAsBytes();
      final name = file.name.trim().isEmpty
          ? file.path.split(Platform.pathSeparator).last
          : file.name.trim();
      return _prepareSelectedFile(
        fileName: name,
        bytes: bytes,
        explicitSize: bytes.length,
      );
    } catch (e) {
      if (context.mounted) {
        final appError = ErrorHandler.handle(e);
        _showSnackBar(context, appError.userMessage, isError: true);
      }
      return null;
    }
  }

  _SelectedUploadFile _prepareSelectedFile({
    required String fileName,
    required Uint8List bytes,
    required int explicitSize,
  }) {
    final extension = _extensionOf(fileName);
    final contentType = _contentTypeForExtension(extension);
    if (contentType == null) {
      throw "Unsupported format. Please select a valid file type.";
    }

    final size = explicitSize > 0 ? explicitSize : bytes.length;
    if (size > DocumentsService.maxBytes) {
      throw "File size too large. Please upload a file smaller than 15 MB.";
    }

    return _SelectedUploadFile(
      fileName: fileName,
      bytes: bytes,
      sizeBytes: size,
      fileExtension: extension,
      contentType: contentType,
    );
  }

  String? _validateCustomDocumentName(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return "Document name is required";
    if (trimmed.length < 3) {
      return "Document name must be at least 3 characters";
    }
    if (!RegExp(r"^[A-Za-z0-9 &()_\-./]+$").hasMatch(trimmed)) {
      return "Document name contains invalid characters";
    }
    return null;
  }

  String? _validateSelectedFile({
    required _DocumentDefinition definition,
    required _SelectedUploadFile selected,
    String? customDocumentName,
  }) {
    if (definition.type == "other") {
      final customError = _validateCustomDocumentName(customDocumentName ?? "");
      if (customError != null) return customError;
    }

    final ext = selected.fileExtension.trim().toLowerCase();
    final allowed = definition.allowedExtensions;
    if (allowed.isNotEmpty && !allowed.contains(ext)) {
      return "Invalid file type for ${definition.displayName}. Allowed: ${allowed.join(", ").toUpperCase()}";
    }
    return null;
  }

  List<String> _pickerExtensionsForDefinition(_DocumentDefinition definition) {
    if (definition.allowedExtensions.isNotEmpty) {
      return definition.allowedExtensions;
    }
    return definition.allowPdf
        ? const ["pdf", "jpg", "jpeg", "png"]
        : const ["jpg", "jpeg", "png"];
  }

  Future<void> _viewDocument(BuildContext context, EngineerDocument document,
      DocumentsState state) async {
    final busyKey = "view::${document.id}";
    if (state.busyKeys.contains(busyKey)) return;

    final url = document.fileUrl.trim();
    if (url.isEmpty) {
      _showSnackBar(context, "No file is available to view", isError: true);
      return;
    }

    context
        .read<DocumentsBloc>()
        .add(ViewDocumentRequested(document: document, busyKey: busyKey));
  }

  Future<void> _downloadDocument(BuildContext context,
      EngineerDocument document, DocumentsState state) async {
    final busyKey = "download::${document.id}";
    if (state.busyKeys.contains(busyKey)) return;

    final url = document.fileUrl.trim();
    if (url.isEmpty) {
      _showSnackBar(context, "No file is available to download", isError: true);
      return;
    }

    context.read<DocumentsBloc>().add(
        DownloadDocumentToPhoneRequested(document: document, busyKey: busyKey));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final department = SessionStore.current?.engineer.department;
    return BlocConsumer<DocumentsBloc, DocumentsState>(
      listenWhen: (previous, current) =>
          current.snackbarMessage != previous.snackbarMessage ||
          current.downloadedFilePath != previous.downloadedFilePath ||
          current.shareFilePaths != previous.shareFilePaths ||
          current.clearSelection != previous.clearSelection,
      listener: (context, state) {
        if (state.clearSelection && _isSelectionMode) {
          _exitSelectionMode();
        }
        if (state.snackbarMessage != null) {
          _showSnackBar(context, state.snackbarMessage!,
              isError: state.isErrorSnackbar);
        }
        if (state.shareFilePaths != null && state.shareFilePaths!.isNotEmpty) {
          _sharePreparedFiles(context, state.shareFilePaths!);
        }
        if (state.downloadedFilePath != null) {
          if (state.isImageDownloaded) {
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => ImageViewer(url: state.downloadedFilePath!),
              ),
            );
          } else {
            OpenFilex.open(state.downloadedFilePath!);
          }
        }
      },
      builder: (context, state) {
        final isLoading = state.status == DocumentsStatus.loading ||
            state.status == DocumentsStatus.initial;

        // Group documents
        final latestByType = <String, EngineerDocument>{};
        final customDocuments = <EngineerDocument>[];
        for (final doc in state.documents) {
          if (doc.documentType == "other") {
            customDocuments.add(doc);
          } else {
            latestByType.putIfAbsent(doc.documentType, () => doc);
          }
        }
        customDocuments.sort((a, b) => b.uploadedAt.compareTo(a.uploadedAt));

        final definitions = _configuredDefinitions();
        final requiredDefinitions =
            definitions.where((d) => d.isRequired).toList();
        final optionalDefinitions =
            definitions.where((d) => !d.isRequired).toList();

        final totalRequired = requiredDefinitions.length;
        int validUploadedRequired = 0;
        int approvedCount = 0;
        int pendingReviewCount = 0;
        int rejectedCount = 0;
        int pendingUploadRequired = 0;

        for (final def in requiredDefinitions) {
          final doc = latestByType[def.type];
          if (doc == null || doc.fileUrl.trim().isEmpty) {
            pendingUploadRequired++;
          }
        }

        for (final def in definitions) {
          final doc = latestByType[def.type];
          if (doc != null && doc.fileUrl.trim().isNotEmpty) {
            final status = doc.verificationStatus.trim().toUpperCase();
            if (status == "APPROVED") {
              approvedCount++;
              if (def.isRequired) validUploadedRequired++;
            } else if (status == "REJECTED") {
              rejectedCount++;
            } else {
              pendingReviewCount++;
              if (def.isRequired) validUploadedRequired++;
            }
          }
        }

        for (final doc in customDocuments) {
          if (doc.fileUrl.trim().isNotEmpty) {
            final status = doc.verificationStatus.trim().toUpperCase();
            if (status == "APPROVED") {
              approvedCount++;
            } else if (status == "REJECTED") {
              rejectedCount++;
            } else {
              pendingReviewCount++;
            }
          }
        }

        final progress = totalRequired > 0
            ? (validUploadedRequired / totalRequired).clamp(0.0, 1.0)
            : 0.0;

        final visibleRequired = requiredDefinitions
            .where((d) => _matchesFilter(_selectedFilter, latestByType[d.type]))
            .toList()
          ..sort((a, b) => _documentPriority(latestByType[a.type])
              .compareTo(_documentPriority(latestByType[b.type])));
        final visibleOptional = optionalDefinitions.where((d) {
          final doc = latestByType[d.type];
          return _selectedFilter == _DocFilter.actionNeeded
              ? doc != null && _matchesFilter(_selectedFilter, doc)
              : _matchesFilter(_selectedFilter, doc);
        }).toList()
          ..sort((a, b) => _documentPriority(latestByType[a.type])
              .compareTo(_documentPriority(latestByType[b.type])));
        final visibleCustom = customDocuments
            .where((doc) => _selectedFilter == _DocFilter.actionNeeded
                ? doc.verificationStatus.trim().toUpperCase() == "REJECTED"
                : _matchesFilter(_selectedFilter, doc))
            .toList();
        final totalAllDocs = definitions.length + customDocuments.length;
        final hasAnyVisible = visibleRequired.isNotEmpty ||
            visibleOptional.isNotEmpty ||
            visibleCustom.isNotEmpty;

        // Collect all uploaded (downloadable/shareable) docs currently present
        final allSelectableByKey = <String, EngineerDocument>{};
        for (final def in definitions) {
          final doc = latestByType[def.type];
          if (doc != null && doc.fileUrl.trim().isNotEmpty) {
            allSelectableByKey[_docSelectionKey(doc)] = doc;
          }
        }
        for (final doc in customDocuments) {
          if (doc.fileUrl.trim().isNotEmpty) {
            allSelectableByKey[_docSelectionKey(doc)] = doc;
          }
        }

        final visibleSelectableDocs = <EngineerDocument>[
          for (final def in visibleRequired)
            if (latestByType[def.type] != null &&
                latestByType[def.type]!.fileUrl.trim().isNotEmpty)
              latestByType[def.type]!,
          for (final def in visibleOptional)
            if (latestByType[def.type] != null &&
                latestByType[def.type]!.fileUrl.trim().isNotEmpty)
              latestByType[def.type]!,
          for (final doc in visibleCustom)
            if (doc.fileUrl.trim().isNotEmpty) doc,
        ];

        final selectedDocs = _selectedDocKeys
            .map((k) => allSelectableByKey[k])
            .whereType<EngineerDocument>()
            .toList(growable: false);
        final allVisibleSelected = visibleSelectableDocs.isNotEmpty &&
            visibleSelectableDocs
                .every((d) => _selectedDocKeys.contains(_docSelectionKey(d)));

        return PopScope(
          canPop: !_isSelectionMode,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && _isSelectionMode && !state.isBulkProcessing) {
              _exitSelectionMode();
            }
          },
          child: Scaffold(
            backgroundColor: cs.surface,
            bottomNavigationBar: _isSelectionMode
                ? _buildBulkSelectionBottomBar(
                    context: context,
                    state: state,
                    selectedDocs: selectedDocs,
                  )
                : null,
            body: SafeArea(
              child: RefreshIndicator(
                onRefresh: () async {
                  // Required-document rules are managed by Admin and may have
                  // changed since this screen was opened. Refresh them together
                  // with the engineer's uploaded-document list.
                  final requirementsRefresh =
                      RequiredDocumentsStore.refresh(token: _token);
                  context.read<DocumentsBloc>().add(LoadDocumentsRequested(
                      sessionToken: _token, showLoader: true));
                  await requirementsRefresh;
                  await Future.delayed(const Duration(milliseconds: 600));
                },
                child: CustomScrollView(
                  slivers: [
                    SliverAppBar(
                      pinned: true,
                      backgroundColor: _isSelectionMode
                          ? cs.primaryContainer.withValues(alpha: 0.45)
                          : cs.surface,
                      scrolledUnderElevation: 1,
                      leading: _isSelectionMode
                          ? IconButton(
                              onPressed: state.isBulkProcessing
                                  ? null
                                  : _exitSelectionMode,
                              tooltip: "Cancel selection",
                              icon: const Icon(Icons.close_rounded),
                            )
                          : null,
                      title: _isSelectionMode
                          ? Text(
                              selectedDocs.isEmpty
                                  ? "Select documents"
                                  : "${selectedDocs.length} selected",
                              style: Theme.of(context)
                                  .textTheme
                                  .titleMedium
                                  ?.copyWith(fontWeight: FontWeight.bold),
                            )
                          : Row(
                              children: [
                                Icon(Icons.folder_shared_rounded,
                                    color: cs.primary),
                                const SizedBox(width: 12),
                                Text(
                                  "My Documents",
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleLarge
                                      ?.copyWith(
                                        fontWeight: FontWeight.bold,
                                      ),
                                ),
                              ],
                            ),
                      actions: _isSelectionMode
                          ? [
                              if (visibleSelectableDocs.isNotEmpty)
                                TextButton(
                                  onPressed: state.isBulkProcessing
                                      ? null
                                      : () => _toggleSelectAllVisible(
                                          visibleSelectableDocs),
                                  child: Text(
                                    allVisibleSelected ? "Clear" : "Select all",
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold),
                                  ),
                                ),
                              const SizedBox(width: 6),
                            ]
                          : [
                              if (!isLoading && allSelectableByKey.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: TextButton.icon(
                                    onPressed: () => _enterSelectionMode(),
                                    icon: const Icon(Icons.checklist_rounded,
                                        size: 18),
                                    label: const Text(
                                      "Select",
                                      style: TextStyle(
                                          fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                ),
                            ],
                    ),
                    if (isLoading)
                      const SliverFillRemaining(
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 20, vertical: 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _buildComplianceSummaryCard(
                                context: context,
                                streamName: department,
                                totalRequired: totalRequired,
                                uploadedRequired: validUploadedRequired,
                                progress: progress,
                                requiredDefinitions: requiredDefinitions,
                                latestByType: latestByType,
                              ),
                              if (rejectedCount > 0) ...[
                                const SizedBox(height: 12),
                                _buildRejectionAlertBanner(
                                    context, rejectedCount),
                              ],
                              const SizedBox(height: 4),
                              _UploadRulesButton(
                                loadError: state.status == DocumentsStatus.error
                                    ? state.errorMessage
                                    : null,
                              ),
                              const SizedBox(height: 12),
                              _buildFilterTabs(
                                context: context,
                                totalAllDocs: totalAllDocs,
                                pendingUploadCount: pendingUploadRequired,
                                inReviewCount: pendingReviewCount,
                                rejectedCount: rejectedCount,
                                approvedCount: approvedCount,
                              ),
                              const SizedBox(height: 20),
                              if (_selectedFilter != _DocFilter.all &&
                                  !hasAnyVisible)
                                _buildFilterEmptyCard(context, _selectedFilter)
                              else ...[
                                if (visibleRequired.isNotEmpty) ...[
                                  Padding(
                                    padding: const EdgeInsets.only(
                                        left: 4, bottom: 12),
                                    child: Row(
                                      children: [
                                        Text(
                                          "Required Documents",
                                          style: Theme.of(context)
                                              .textTheme
                                              .titleMedium
                                              ?.copyWith(
                                                fontWeight: FontWeight.bold,
                                                color: cs.primary,
                                              ),
                                        ),
                                        const SizedBox(width: 8),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 8, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: cs.primary
                                                .withValues(alpha: 0.1),
                                            borderRadius:
                                                BorderRadius.circular(10),
                                          ),
                                          child: Text(
                                            "$validUploadedRequired/$totalRequired",
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.bold,
                                              color: cs.primary,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  ...visibleRequired.map((definition) {
                                    final doc = latestByType[definition.type];
                                    final busyKey =
                                        "upload::${definition.type}";
                                    final hasFile = doc != null &&
                                        doc.fileUrl.trim().isNotEmpty;
                                    final isCardSelected = hasFile &&
                                        _selectedDocKeys
                                            .contains(_docSelectionKey(doc));
                                    return Padding(
                                      padding:
                                          const EdgeInsets.only(bottom: 16),
                                      child: _DocumentCard(
                                        title: definition.displayName,
                                        requiredLabel:
                                            _requiredLabel(definition, doc),
                                        requiredColor: _requiredColor(
                                            context, definition, doc),
                                        statusLabel: _statusLabel(doc),
                                        statusColor: _statusColor(context, doc),
                                        expiryLabel: _expiredLabel(doc),
                                        expiryColor:
                                            Theme.of(context).colorScheme.error,
                                        remarks: doc?.adminRemarks,
                                        helperText: null,
                                        helperColor: null,
                                        fieldValues:
                                            doc?.fieldValues ?? const {},
                                        isUploading:
                                            state.busyKeys.contains(busyKey),
                                        isViewing: doc != null &&
                                            state.busyKeys
                                                .contains("view::${doc.id}"),
                                        onUpload: () => _handleUpload(
                                            context: context,
                                            definition: definition,
                                            busyKey: busyKey,
                                            state: state),
                                        onView: hasFile
                                            ? () => _viewDocument(
                                                context, doc, state)
                                            : null,
                                        onDownload: hasFile
                                            ? () => _downloadDocument(
                                                context, doc, state)
                                            : null,
                                        onShare: hasFile &&
                                                !state.isBulkProcessing
                                            ? () => context
                                                .read<DocumentsBloc>()
                                                .add(
                                                    BulkShareDocumentsRequested(
                                                        documents: [doc]))
                                            : null,
                                        isDownloading: doc != null &&
                                            state.busyKeys.contains(
                                                "download::${doc.id}"),
                                        uploadLabel: doc == null
                                            ? "Upload"
                                            : "Re-upload",
                                        isSelectionMode: _isSelectionMode,
                                        isSelectable: hasFile,
                                        isSelected: isCardSelected,
                                        onToggleSelect: hasFile
                                            ? () => _toggleDocSelection(doc)
                                            : null,
                                        onLongPress:
                                            hasFile && !_isSelectionMode
                                                ? () => _enterSelectionMode(doc)
                                                : null,
                                      ),
                                    );
                                  }),
                                ],
                                if (visibleOptional.isNotEmpty) ...[
                                  const SizedBox(height: 16),
                                  Padding(
                                    padding: const EdgeInsets.only(
                                        left: 4, bottom: 12),
                                    child: Text(
                                      "Optional Documents",
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.bold,
                                            color: cs.primary,
                                          ),
                                    ),
                                  ),
                                  ...visibleOptional.map((definition) {
                                    final doc = latestByType[definition.type];
                                    final busyKey =
                                        "upload::${definition.type}";
                                    final hasFile = doc != null &&
                                        doc.fileUrl.trim().isNotEmpty;
                                    final isCardSelected = hasFile &&
                                        _selectedDocKeys
                                            .contains(_docSelectionKey(doc));
                                    return Padding(
                                      padding:
                                          const EdgeInsets.only(bottom: 16),
                                      child: _DocumentCard(
                                        title: definition.displayName,
                                        requiredLabel:
                                            _requiredLabel(definition, doc),
                                        requiredColor: _requiredColor(
                                            context, definition, doc),
                                        statusLabel: _statusLabel(doc),
                                        statusColor: _statusColor(context, doc),
                                        expiryLabel: _expiredLabel(doc),
                                        expiryColor:
                                            Theme.of(context).colorScheme.error,
                                        remarks: doc?.adminRemarks,
                                        helperText: null,
                                        helperColor: null,
                                        fieldValues:
                                            doc?.fieldValues ?? const {},
                                        isUploading:
                                            state.busyKeys.contains(busyKey),
                                        isViewing: doc != null &&
                                            state.busyKeys
                                                .contains("view::${doc.id}"),
                                        onUpload: () => _handleUpload(
                                            context: context,
                                            definition: definition,
                                            busyKey: busyKey,
                                            state: state),
                                        onView: hasFile
                                            ? () => _viewDocument(
                                                context, doc, state)
                                            : null,
                                        onDownload: hasFile
                                            ? () => _downloadDocument(
                                                context, doc, state)
                                            : null,
                                        onShare: hasFile &&
                                                !state.isBulkProcessing
                                            ? () => context
                                                .read<DocumentsBloc>()
                                                .add(
                                                    BulkShareDocumentsRequested(
                                                        documents: [doc]))
                                            : null,
                                        isDownloading: doc != null &&
                                            state.busyKeys.contains(
                                                "download::${doc.id}"),
                                        uploadLabel: doc == null
                                            ? "Upload"
                                            : "Re-upload",
                                        isSelectionMode: _isSelectionMode,
                                        isSelectable: hasFile,
                                        isSelected: isCardSelected,
                                        onToggleSelect: hasFile
                                            ? () => _toggleDocSelection(doc)
                                            : null,
                                        onLongPress:
                                            hasFile && !_isSelectionMode
                                                ? () => _enterSelectionMode(doc)
                                                : null,
                                      ),
                                    );
                                  }),
                                ],
                                if (_selectedFilter == _DocFilter.all ||
                                    visibleCustom.isNotEmpty) ...[
                                  const SizedBox(height: 24),
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Expanded(
                                        child: Padding(
                                          padding:
                                              const EdgeInsets.only(left: 4),
                                          child: Text(
                                            "Custom Documents",
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleMedium
                                                ?.copyWith(
                                                  fontWeight: FontWeight.bold,
                                                  color: cs.primary,
                                                ),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      if (!_isSelectionMode)
                                        FilledButton.tonalIcon(
                                          onPressed: () => _addCustomDocument(
                                              context, state),
                                          icon: const Icon(Icons.add_rounded,
                                              size: 18),
                                          label: const Text("Add New"),
                                          style: FilledButton.styleFrom(
                                            visualDensity:
                                                VisualDensity.compact,
                                            shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(12)),
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                  if (customDocuments.isEmpty &&
                                      _selectedFilter == _DocFilter.all)
                                    const _EmptyCustomCard()
                                  else
                                    ...visibleCustom.map((doc) {
                                      final busyKey =
                                          "custom::${doc.documentName}";
                                      final hasFile =
                                          doc.fileUrl.trim().isNotEmpty;
                                      final isCardSelected = hasFile &&
                                          _selectedDocKeys
                                              .contains(_docSelectionKey(doc));
                                      return Padding(
                                        padding:
                                            const EdgeInsets.only(bottom: 16),
                                        child: _DocumentCard(
                                          title: doc.documentName,
                                          requiredLabel: _requiredLabel(
                                              _customDefinition, doc),
                                          requiredColor: _requiredColor(
                                              context, _customDefinition, doc),
                                          statusLabel: _statusLabel(doc),
                                          statusColor:
                                              _statusColor(context, doc),
                                          expiryLabel: _expiredLabel(doc),
                                          expiryColor: Theme.of(context)
                                              .colorScheme
                                              .error,
                                          remarks: doc.adminRemarks,
                                          helperText: null,
                                          helperColor: null,
                                          fieldValues: doc.fieldValues,
                                          isUploading:
                                              state.busyKeys.contains(busyKey),
                                          isViewing: state.busyKeys
                                              .contains("view::${doc.id}"),
                                          isDownloading: state.busyKeys
                                              .contains("download::${doc.id}"),
                                          onUpload: () => _handleUpload(
                                            context: context,
                                            definition: _customDefinition,
                                            customDocumentName:
                                                doc.documentName,
                                            busyKey: busyKey,
                                            state: state,
                                          ),
                                          onView: hasFile
                                              ? () => _viewDocument(
                                                  context, doc, state)
                                              : null,
                                          onDownload: hasFile
                                              ? () => _downloadDocument(
                                                  context, doc, state)
                                              : null,
                                          onShare: hasFile &&
                                                  !state.isBulkProcessing
                                              ? () => context
                                                  .read<DocumentsBloc>()
                                                  .add(
                                                      BulkShareDocumentsRequested(
                                                          documents: [doc]))
                                              : null,
                                          onDelete: () =>
                                              _confirmDeleteCustomDocument(
                                                  context, doc),
                                          isDeleting: state.busyKeys
                                              .contains("delete::${doc.id}"),
                                          uploadLabel: "Re-upload",
                                          isSelectionMode: _isSelectionMode,
                                          isSelectable: hasFile,
                                          isSelected: isCardSelected,
                                          onToggleSelect: hasFile
                                              ? () => _toggleDocSelection(doc)
                                              : null,
                                          onLongPress: hasFile &&
                                                  !_isSelectionMode
                                              ? () => _enterSelectionMode(doc)
                                              : null,
                                        ),
                                      );
                                    }),
                                ],
                              ],
                              const SizedBox(height: 40),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildBulkSelectionBottomBar({
    required BuildContext context,
    required DocumentsState state,
    required List<EngineerDocument> selectedDocs,
  }) {
    final cs = Theme.of(context).colorScheme;
    final hasSelection = selectedDocs.isNotEmpty;

    return Container(
      decoration: BoxDecoration(
        color: cs.surface,
        border: Border(
          top: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.7)),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 12,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: state.isBulkProcessing
              ? Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        color: cs.primary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Flexible(
                      child: Text(
                        state.bulkProgressMessage ?? "Processing documents...",
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: cs.onSurface,
                            ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                )
              : Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: hasSelection
                            ? () => context.read<DocumentsBloc>().add(
                                  BulkDownloadDocumentsRequested(
                                    documents: selectedDocs,
                                  ),
                                )
                            : null,
                        icon: const Icon(Icons.download_rounded, size: 19),
                        label: Text(
                          hasSelection
                              ? "Download (${selectedDocs.length})"
                              : "Download",
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 48),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          side: BorderSide(
                            color:
                                hasSelection ? cs.primary : cs.outlineVariant,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: hasSelection
                            ? () => context.read<DocumentsBloc>().add(
                                  BulkShareDocumentsRequested(
                                    documents: selectedDocs,
                                  ),
                                )
                            : null,
                        icon: const Icon(Icons.share_rounded, size: 19),
                        label: Text(
                          hasSelection
                              ? "Share (${selectedDocs.length})"
                              : "Share",
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 48),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  String _requiredLabel(_DocumentDefinition definition, EngineerDocument? doc) {
    final backend = (doc?.requiredLabel ?? "").trim();
    if (backend.isNotEmpty) return backend;
    return definition.isRequired ? "Required" : "Optional";
  }

  Color _requiredColor(BuildContext context, _DocumentDefinition definition,
      EngineerDocument? doc) {
    return definition.isRequired
        ? Theme.of(context).colorScheme.primary
        : Theme.of(context).colorScheme.onSurfaceVariant;
  }

  String _statusLabel(EngineerDocument? doc) {
    if (doc == null) return "Not uploaded";
    switch (doc.verificationStatus.trim().toUpperCase()) {
      case "APPROVED":
        return "Approved";
      case "REJECTED":
        return "Rejected — upload replacement";
      case "SUPERSEDED":
        return "Superseded";
      case "PENDING":
      default:
        return "Awaiting approval";
    }
  }

  Color _statusColor(BuildContext context, EngineerDocument? doc) {
    if (doc == null) return Theme.of(context).colorScheme.onSurfaceVariant;
    switch (doc.verificationStatus.trim().toUpperCase()) {
      case "APPROVED":
        return Theme.of(context).extension<AppColorsExtension>()!.success;
      case "REJECTED":
        return Theme.of(context).colorScheme.error;
      case "SUPERSEDED":
        return Theme.of(context).colorScheme.onSurfaceVariant;
      case "PENDING":
      default:
        return Theme.of(context).extension<AppColorsExtension>()!.warning;
    }
  }

  String? _expiredLabel(EngineerDocument? doc) {
    if (doc == null) return null;
    final definition =
        _configuredDocumentTypes[doc.documentType.trim().toLowerCase()];
    if (definition == null) return null;

    final expiryFields = definition.fields.where(
      (field) => field.fieldType == "date" && field.isExpiry,
    );
    final today = DateTime.now();
    final startOfToday = DateTime(today.year, today.month, today.day);
    for (final field in expiryFields) {
      final rawValue = doc.fieldValues[field.key]?.toString().trim() ?? "";
      final expiry = DateTime.tryParse(rawValue);
      if (expiry == null) continue;
      final expiryDate = DateTime(expiry.year, expiry.month, expiry.day);
      if (expiryDate.isBefore(startOfToday)) {
        return "Expired ${AppFormatters.formatDate(expiryDate)}";
      }
    }
    return null;
  }

  Widget _buildComplianceSummaryCard({
    required BuildContext context,
    String? streamName,
    required int totalRequired,
    required int uploadedRequired,
    required double progress,
    required List<_DocumentDefinition> requiredDefinitions,
    required Map<String, EngineerDocument> latestByType,
  }) {
    final cs = Theme.of(context).colorScheme;
    final percent = (progress * 100).toInt();

    // Build exact Admin outstandingRequiredDocuments list:
    // Any required document whose status is NOT "APPROVED" is still remaining.
    final outstandingRequired = <MapEntry<String, String>>[];
    for (final req in requiredDefinitions) {
      final doc = latestByType[req.type];
      final statusUpper = doc?.verificationStatus.trim().toUpperCase() ?? "";
      if (statusUpper == "APPROVED") continue;
      final statusText = statusUpper == "PENDING"
          ? "Awaiting approval"
          : statusUpper == "REJECTED"
              ? "Rejected — upload a replacement"
              : "Not uploaded";
      outstandingRequired.add(MapEntry(req.displayName, statusText));
    }

    final isAllApproved = totalRequired > 0 && outstandingRequired.isEmpty;
    final notUploadedCount = outstandingRequired
        .where((entry) => entry.value == "Not uploaded")
        .length;
    final inReviewRequiredCount = outstandingRequired
        .where((entry) => entry.value == "Awaiting approval")
        .length;
    final rejectedRequiredCount = outstandingRequired
        .where((entry) => entry.value.startsWith("Rejected"))
        .length;

    String subtitle;
    if (totalRequired == 0) {
      subtitle =
          "Required-document tracking is not configured for this department.";
    } else if (isAllApproved) {
      subtitle = "All required documents are approved.";
    } else {
      final rem = outstandingRequired.length;
      subtitle =
          "$rem required document${rem == 1 ? "" : "s"} remaining ($uploadedRequired/$totalRequired uploaded)";
    }

    // The document rows and filters already show the individual files. Keep
    // this summary focused on progress and counts to avoid duplicate detail.
    outstandingRequired.clear();

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isAllApproved
              ? [
                  const Color(0xFF10B981).withValues(alpha: 0.12),
                  const Color(0xFF059669).withValues(alpha: 0.05),
                ]
              : [
                  cs.primaryContainer.withValues(alpha: 0.45),
                  cs.surfaceContainerHighest.withValues(alpha: 0.35),
                ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isAllApproved
              ? const Color(0xFF10B981).withValues(alpha: 0.4)
              : cs.outlineVariant.withValues(alpha: 0.6),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: isAllApproved
                      ? const Color(0xFF10B981).withValues(alpha: 0.2)
                      : cs.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  isAllApproved
                      ? Icons.verified_user_rounded
                      : Icons.folder_shared_rounded,
                  color: isAllApproved ? const Color(0xFF10B981) : cs.primary,
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "Upload & Verification Status",
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    if (streamName != null && streamName.trim().isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        "Stream: ${streamName.trim()}",
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: cs.primary,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ],
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                    ),
                  ],
                ),
              ),
              if (totalRequired > 0)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: isAllApproved
                        ? const Color(0xFF10B981).withValues(alpha: 0.15)
                        : cs.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    "$percent%",
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color:
                          isAllApproved ? const Color(0xFF10B981) : cs.primary,
                    ),
                  ),
                ),
            ],
          ),
          if (totalRequired > 0 && outstandingRequired.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: cs.surface.withValues(alpha: 0.8),
                borderRadius: BorderRadius.circular(12),
                border:
                    Border.all(color: cs.outlineVariant.withValues(alpha: 0.5)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "${outstandingRequired.length} required document${outstandingRequired.length == 1 ? '' : 's'} remaining",
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: cs.onSurface,
                        ),
                  ),
                  const SizedBox(height: 6),
                  ...outstandingRequired.map(
                    (entry) => Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text("• ",
                              style: TextStyle(fontWeight: FontWeight.bold)),
                          Expanded(
                            child: Text(
                              "${entry.key}: ${entry.value}",
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(
                                    color: entry.value.startsWith("Rejected")
                                        ? cs.error
                                        : entry.value == "Awaiting approval"
                                            ? Colors.amber.shade900
                                            : cs.onSurfaceVariant,
                                    fontWeight:
                                        entry.value.startsWith("Rejected")
                                            ? FontWeight.w600
                                            : FontWeight.normal,
                                  ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (totalRequired > 0) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 6,
                backgroundColor: cs.outlineVariant.withValues(alpha: 0.3),
                valueColor: AlwaysStoppedAnimation<Color>(
                  isAllApproved ? const Color(0xFF10B981) : cs.primary,
                ),
              ),
            ),
            if (!isAllApproved) ...[
              const SizedBox(height: 8),
              Text(
                [
                  if (notUploadedCount > 0) "$notUploadedCount not uploaded",
                  if (inReviewRequiredCount > 0)
                    "$inReviewRequiredCount in review",
                  if (rejectedRequiredCount > 0)
                    "$rejectedRequiredCount rejected",
                ].join("  •  "),
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: cs.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildRejectionAlertBanner(BuildContext context, int rejectedCount) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFEF4444).withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: const Color(0xFFEF4444).withValues(alpha: 0.3),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.warning_amber_rounded,
            color: Color(0xFFEF4444),
            size: 22,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "Action Required: $rejectedCount Document${rejectedCount == 1 ? '' : 's'} Rejected",
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFFEF4444),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  "Please review admin remarks on the rejected document${rejectedCount == 1 ? '' : 's'} and re-upload.",
                  style: TextStyle(
                    fontSize: 12,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterTabs({
    required BuildContext context,
    required int totalAllDocs,
    required int pendingUploadCount,
    required int inReviewCount,
    required int rejectedCount,
    required int approvedCount,
  }) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _buildFilterChip(
            context: context,
            label: "All",
            filter: _DocFilter.all,
            count: totalAllDocs,
          ),
          _buildFilterChip(
            context: context,
            label: "Action needed",
            filter: _DocFilter.actionNeeded,
            count: pendingUploadCount + rejectedCount,
          ),
          _buildFilterChip(
            context: context,
            label: "In review",
            filter: _DocFilter.inReview,
            count: inReviewCount,
          ),
          _buildFilterChip(
            context: context,
            label: "Approved",
            filter: _DocFilter.approved,
            count: approvedCount,
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChip({
    required BuildContext context,
    required String label,
    required _DocFilter filter,
    required int count,
  }) {
    final cs = Theme.of(context).colorScheme;
    final isSelected = _selectedFilter == filter;

    Color badgeColor;
    switch (filter) {
      case _DocFilter.approved:
        badgeColor = const Color(0xFF10B981);
        break;
      case _DocFilter.inReview:
        badgeColor = const Color(0xFFF59E0B);
        break;
      case _DocFilter.actionNeeded:
        badgeColor = const Color(0xFF3B82F6);
        break;
      case _DocFilter.all:
        badgeColor = cs.primary;
        break;
    }

    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: FilterChip(
        selected: isSelected,
        showCheckmark: false,
        backgroundColor: cs.surfaceContainerHighest.withValues(alpha: 0.35),
        selectedColor: badgeColor.withValues(alpha: 0.18),
        side: BorderSide(
          color: isSelected
              ? badgeColor
              : cs.outlineVariant.withValues(alpha: 0.5),
          width: isSelected ? 1.5 : 1.0,
        ),
        label: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                color: isSelected ? badgeColor : cs.onSurface,
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: isSelected
                    ? badgeColor.withValues(alpha: 0.25)
                    : cs.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                "$count",
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: isSelected ? badgeColor : cs.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
        onSelected: (_) {
          setState(() {
            _selectedFilter = isSelected ? _DocFilter.all : filter;
          });
        },
      ),
    );
  }

  bool _matchesFilter(_DocFilter filter, EngineerDocument? doc) {
    switch (filter) {
      case _DocFilter.all:
        return true;
      case _DocFilter.actionNeeded:
        return doc == null ||
            doc.fileUrl.trim().isEmpty ||
            doc.verificationStatus.trim().toUpperCase() == "REJECTED";
      case _DocFilter.inReview:
        return doc != null &&
            doc.fileUrl.trim().isNotEmpty &&
            doc.verificationStatus.trim().toUpperCase() == "PENDING";
      case _DocFilter.approved:
        return doc != null &&
            doc.fileUrl.trim().isNotEmpty &&
            doc.verificationStatus.trim().toUpperCase() == "APPROVED";
    }
  }

  Future<void> _confirmDeleteCustomDocument(
      BuildContext context, EngineerDocument document) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text("Delete custom document?"),
        content: Text(
          '"${document.documentName}" and its uploaded file will be permanently deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text("Cancel"),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: Theme.of(dialogContext).colorScheme.error),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text("Delete"),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    context.read<DocumentsBloc>().add(DeleteDocumentRequested(
          sessionToken: _token,
          documentId: document.id,
          busyKey: "delete::${document.id}",
        ));
  }

  int _documentPriority(EngineerDocument? doc) {
    if (doc == null || doc.fileUrl.trim().isEmpty) return 1;
    switch (doc.verificationStatus.trim().toUpperCase()) {
      case "REJECTED":
        return 0;
      case "PENDING":
        return 2;
      case "SUPERSEDED":
        return 4;
      case "APPROVED":
      default:
        return 3;
    }
  }

  Widget _buildFilterEmptyCard(BuildContext context, _DocFilter filter) {
    String title;
    String message;
    IconData icon;
    Color iconColor;

    switch (filter) {
      case _DocFilter.actionNeeded:
        title = "No Actions Needed";
        message =
            "All required documents are uploaded and none need replacement.";
        icon = Icons.check_circle_outline_rounded;
        iconColor = const Color(0xFF10B981);
        break;
      case _DocFilter.inReview:
        title = "No Documents In Review";
        message =
            "You don't have any documents currently awaiting admin review.";
        icon = Icons.schedule_rounded;
        iconColor = const Color(0xFFF59E0B);
        break;
      case _DocFilter.approved:
        title = "No Approved Documents Yet";
        message = "Documents uploaded will appear here once verified by admin.";
        icon = Icons.folder_outlined;
        iconColor = Theme.of(context).colorScheme.primary;
        break;
      case _DocFilter.all:
        title = "No Documents";
        message = "No documents found.";
        icon = Icons.folder_outlined;
        iconColor = Theme.of(context).colorScheme.primary;
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 20),
      decoration: BoxDecoration(
        color: Theme.of(context)
            .colorScheme
            .surfaceContainerHighest
            .withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: Theme.of(context)
              .colorScheme
              .outlineVariant
              .withValues(alpha: 0.5),
        ),
      ),
      child: Column(
        children: [
          Icon(icon, size: 40, color: iconColor),
          const SizedBox(height: 12),
          Text(
            title,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
          ),
          const SizedBox(height: 4),
          Text(
            message,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: 16),
          OutlinedButton(
            onPressed: () {
              setState(() {
                _selectedFilter = _DocFilter.all;
              });
            },
            child: const Text("Show All Documents"),
          ),
        ],
      ),
    );
  }
}

class _DocumentDetailsSheet extends StatefulWidget {
  const _DocumentDetailsSheet({required this.fields});

  final List<DocumentFieldDefinition> fields;

  @override
  State<_DocumentDetailsSheet> createState() => _DocumentDetailsSheetState();
}

class _DocumentDetailsSheetState extends State<_DocumentDetailsSheet> {
  final Map<String, TextEditingController> _controllers = {};
  final Map<String, dynamic> _values = {};
  final Map<String, String> _validationErrors = {};

  @override
  void initState() {
    super.initState();
    for (final field in widget.fields) {
      if (field.fieldType == "checkbox") {
        _values[field.key] = false;
      } else if (field.fieldType != "select") {
        _controllers[field.key] = TextEditingController();
      }
    }
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDate(DocumentFieldDefinition field) async {
    final date = await showAppDatePicker(
      context: context,
      initialDate: DateTime.now(),
      firstDate: field.isExpiry ? DateTime.now() : DateTime(1900),
      lastDate: DateTime(2100),
    );
    if (date == null || !mounted) return;
    setState(() {
      _controllers[field.key]!.text =
          "${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}";
      _validationErrors.remove(field.key);
    });
  }

  void _continue() {
    final errors = <String, String>{};
    for (final field in widget.fields) {
      if (field.fieldType != "checkbox" && field.fieldType != "select") {
        _values[field.key] = _controllers[field.key]!.text.trim();
      }
      final value = _values[field.key];
      final missing = value == null ||
          value == "" ||
          (field.fieldType == "checkbox" && value != true);
      if (field.required && missing) {
        errors[field.key] = field.fieldType == "select"
            ? "Please select ${field.label}"
            : field.fieldType == "checkbox"
                ? "Please confirm ${field.label}"
                : "Please enter ${field.label}";
      }
    }
    if (errors.isNotEmpty) {
      setState(() {
        _validationErrors
          ..clear()
          ..addAll(errors);
      });
      return;
    }
    Navigator.of(context).pop(_values);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          24,
          8,
          24,
          MediaQuery.viewInsetsOf(context).bottom + 24,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                "Document details",
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
              ),
              const SizedBox(height: 8),
              Text(
                "Complete the required information before choosing your document.",
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
              ),
              const SizedBox(height: 16),
              ...widget.fields.map((field) {
                final label = field.required ? "${field.label} *" : field.label;
                if (field.fieldType == "select") {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: AppDropdownField<String>(
                      value: _values[field.key] as String?,
                      label: label,
                      helperText: field.helpText,
                      errorText: _validationErrors[field.key],
                      items: field.options
                          .map((option) => DropdownMenuItem(
                                value: option,
                                child: Text(option),
                              ))
                          .toList(),
                      onChanged: (value) => setState(() {
                        _values[field.key] = value;
                        _validationErrors.remove(field.key);
                      }),
                    ),
                  );
                }
                if (field.fieldType == "checkbox") {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(label),
                        subtitle: field.helpText == null
                            ? null
                            : Text(field.helpText!),
                        value: _values[field.key] == true,
                        onChanged: (value) => setState(() {
                          _values[field.key] = value == true;
                          _validationErrors.remove(field.key);
                        }),
                      ),
                      if (_validationErrors[field.key] != null)
                        Padding(
                          padding: const EdgeInsets.only(left: 12, bottom: 8),
                          child: Text(
                            _validationErrors[field.key]!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                              fontSize: 12,
                            ),
                          ),
                        ),
                    ],
                  );
                }
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: AppTextField(
                    controller: _controllers[field.key],
                    label: label,
                    helperText: field.helpText,
                    errorText: _validationErrors[field.key],
                    keyboardType: field.fieldType == "number"
                        ? TextInputType.number
                        : TextInputType.text,
                    readOnly: field.fieldType == "date",
                    onChanged: (_) =>
                        setState(() => _validationErrors.remove(field.key)),
                    onTap: field.fieldType == "date"
                        ? () => _pickDate(field)
                        : null,
                    maxLines: field.fieldType == "textarea" ? 3 : 1,
                    suffixIcon: field.fieldType == "date"
                        ? const Icon(Icons.calendar_today_outlined)
                        : null,
                  ),
                );
              }),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text("Cancel"),
                  ),
                  const SizedBox(width: 12),
                  FilledButton(
                    onPressed: _continue,
                    child: const Text("Continue"),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DocumentCard extends StatefulWidget {
  const _DocumentCard({
    required this.title,
    required this.requiredLabel,
    required this.requiredColor,
    required this.statusLabel,
    required this.statusColor,
    this.expiryLabel,
    this.expiryColor,
    required this.remarks,
    required this.helperText,
    required this.helperColor,
    required this.fieldValues,
    required this.isUploading,
    required this.isViewing,
    this.isDownloading = false,
    required this.onUpload,
    required this.onView,
    this.onDownload,
    this.onShare,
    this.onDelete,
    this.isDeleting = false,
    required this.uploadLabel,
    this.isSelectionMode = false,
    this.isSelectable = false,
    this.isSelected = false,
    this.onToggleSelect,
    this.onLongPress,
  });

  final String title;
  final String requiredLabel;
  final Color requiredColor;
  final String statusLabel;
  final Color statusColor;
  final String? expiryLabel;
  final Color? expiryColor;
  final String? remarks;
  final String? helperText;
  final Color? helperColor;
  final Map<String, dynamic> fieldValues;
  final bool isUploading;
  final bool isViewing;
  final bool isDownloading;
  final VoidCallback onUpload;
  final VoidCallback? onView;
  final VoidCallback? onDownload;
  final VoidCallback? onShare;
  final VoidCallback? onDelete;
  final bool isDeleting;
  final String uploadLabel;
  final bool isSelectionMode;
  final bool isSelectable;
  final bool isSelected;
  final VoidCallback? onToggleSelect;
  final VoidCallback? onLongPress;

  @override
  State<_DocumentCard> createState() => _DocumentCardState();
}

class _DocumentCardState extends State<_DocumentCard> {
  bool _isExpanded = false;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final displayRemarks = (widget.remarks ?? "").trim();
    final displayHelper = (widget.helperText ?? "").trim();
    final displayFieldValues = widget.fieldValues.entries
        .where((entry) =>
            entry.value != null && entry.value.toString().trim().isNotEmpty)
        .toList();

    final isApproved = widget.statusLabel.toLowerCase() == "approved";
    final isRejected = widget.statusLabel.toLowerCase().startsWith("rejected");
    final isExpired = (widget.expiryLabel ?? "").trim().isNotEmpty;
    final useCompactActions = widget.onDelete != null;
    final isDimmedInSelection = widget.isSelectionMode && !widget.isSelectable;

    final cardBackgroundColor = widget.isSelected
        ? cs.primaryContainer.withValues(alpha: 0.35)
        : isExpired
            ? cs.errorContainer.withValues(alpha: 0.16)
            : isApproved
                ? const Color(0xFF10B981).withValues(alpha: 0.08)
                : (isRejected
                    ? cs.errorContainer.withValues(alpha: 0.15)
                    : cs.surface);

    final cardBorderColor = widget.isSelected
        ? cs.primary
        : isExpired
            ? cs.error.withValues(alpha: 0.5)
            : isApproved
                ? const Color(0xFF10B981).withValues(alpha: 0.3)
                : (isRejected
                    ? cs.error.withValues(alpha: 0.3)
                    : cs.outlineVariant.withValues(alpha: 0.6));

    return Opacity(
      opacity: isDimmedInSelection ? 0.45 : 1.0,
      child: Card(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: cardBackgroundColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: cardBorderColor,
            width: widget.isSelected ? 1.8 : 1.0,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              onTap: widget.isSelectionMode
                  ? (widget.isSelectable ? widget.onToggleSelect : null)
                  : () => setState(() => _isExpanded = !_isExpanded),
              onLongPress: widget.onLongPress,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    if (widget.isSelectionMode) ...[
                      SizedBox(
                        width: 24,
                        height: 24,
                        child: Checkbox(
                          value: widget.isSelected,
                          onChanged: widget.isSelectable
                              ? (_) => widget.onToggleSelect?.call()
                              : null,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(6),
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      child: Text(
                        widget.title,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: cs.onSurface,
                            ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (isExpired) ...[
                          StatusChip(
                            label: widget.expiryLabel!,
                            color: widget.expiryColor ?? cs.error,
                            textColor: Colors.white,
                          ),
                          const SizedBox(width: 6),
                        ],
                        StatusChip(
                            label: widget.statusLabel,
                            color: widget.statusColor,
                            textColor: Colors.white),
                        if (!widget.isSelectionMode) ...[
                          const SizedBox(width: 6),
                          Icon(
                            _isExpanded
                                ? Icons.keyboard_arrow_up_rounded
                                : Icons.keyboard_arrow_down_rounded,
                            color: cs.onSurfaceVariant,
                            size: 22,
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
            if (isRejected && displayRemarks.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                child: Text(
                  "Admin remark: $displayRemarks",
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: cs.error,
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ),
            if (_isExpanded && !widget.isSelectionMode) ...[
              if (displayFieldValues.isNotEmpty)
                Container(
                  margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: cs.primaryContainer.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: displayFieldValues
                        .map((entry) => Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Text(
                                "${_fieldLabel(entry.key)}: ${_fieldValue(entry.value)}",
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(
                                      color: cs.onSurface,
                                      fontWeight: FontWeight.w600,
                                    ),
                              ),
                            ))
                        .toList(),
                  ),
                ),
              if (displayHelper.isNotEmpty ||
                  (displayRemarks.isNotEmpty && !isRejected))
                Container(
                  margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: isApproved
                        ? const Color(0xFF10B981).withValues(alpha: 0.1)
                        : cs.surfaceContainerHighest.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: isApproved
                          ? const Color(0xFF10B981).withValues(alpha: 0.3)
                          : cs.outlineVariant.withValues(alpha: 0.5),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (displayHelper.isNotEmpty)
                        Row(
                          children: [
                            Icon(Icons.info_outline_rounded,
                                size: 16,
                                color:
                                    widget.helperColor ?? cs.onSurfaceVariant),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                displayHelper,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(
                                      color: widget.helperColor ??
                                          cs.onSurfaceVariant,
                                      fontWeight: FontWeight.w600,
                                    ),
                              ),
                            ),
                          ],
                        ),
                      if (displayHelper.isNotEmpty &&
                          displayRemarks.isNotEmpty &&
                          !isRejected)
                        const SizedBox(height: 8),
                      if (displayRemarks.isNotEmpty && !isRejected)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              isApproved
                                  ? Icons.verified_user_outlined
                                  : Icons.feedback_rounded,
                              size: 16,
                              color: isApproved
                                  ? const Color(0xFF10B981)
                                  : cs.error,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                "Remarks: $displayRemarks",
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(
                                      color: isApproved
                                          ? const Color(0xFF10B981)
                                          : cs.error,
                                      fontWeight: FontWeight.w600,
                                    ),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              Container(
                padding: EdgeInsets.all(useCompactActions ? 10 : 16),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHighest.withValues(alpha: 0.2),
                  border: Border(
                    top: BorderSide(
                        color: cs.outlineVariant.withValues(alpha: 0.4)),
                  ),
                ),
                child: Row(
                  children: [
                    if (widget.onView != null) ...[
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: widget.isViewing ? null : widget.onView,
                          icon: widget.isViewing
                              ? SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2, color: cs.primary),
                                )
                              : const Icon(Icons.visibility_rounded, size: 16),
                          label: Text("View",
                              style: TextStyle(
                                  fontSize: useCompactActions ? 11 : 13,
                                  fontWeight: FontWeight.bold)),
                          style: OutlinedButton.styleFrom(
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12)),
                            minimumSize: Size(0, useCompactActions ? 40 : 44),
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            side: BorderSide(color: cs.outlineVariant),
                          ),
                        ),
                      ),
                      if (widget.onDownload != null) ...[
                        SizedBox(width: useCompactActions ? 4 : 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed:
                                widget.isDownloading ? null : widget.onDownload,
                            icon: widget.isDownloading
                                ? SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2, color: cs.primary),
                                  )
                                : const Icon(Icons.download_rounded, size: 16),
                            label: Text("Save",
                                style: TextStyle(
                                    fontSize: useCompactActions ? 11 : 13,
                                    fontWeight: FontWeight.bold)),
                            style: OutlinedButton.styleFrom(
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12)),
                              minimumSize: Size(0, useCompactActions ? 40 : 44),
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 4),
                              side: BorderSide(color: cs.outlineVariant),
                            ),
                          ),
                        ),
                      ],
                      if (widget.onShare != null) ...[
                        SizedBox(width: useCompactActions ? 4 : 8),
                        SizedBox(
                          width: useCompactActions ? 38 : 44,
                          height: useCompactActions ? 40 : 44,
                          child: OutlinedButton(
                            onPressed: widget.onShare,
                            style: OutlinedButton.styleFrom(
                              padding: EdgeInsets.zero,
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12)),
                              side: BorderSide(color: cs.outlineVariant),
                            ),
                            child: const Icon(Icons.share_rounded, size: 18),
                          ),
                        ),
                      ],
                      SizedBox(width: useCompactActions ? 4 : 8),
                    ],
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: widget.isUploading ? null : widget.onUpload,
                        icon: widget.isUploading
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: Colors.white),
                              )
                            : Icon(
                                widget.statusLabel.toLowerCase() !=
                                        "not uploaded"
                                    ? Icons.refresh_rounded
                                    : Icons.upload_file_rounded,
                                size: 16),
                        label: Text(widget.uploadLabel,
                            style: TextStyle(
                                fontSize: useCompactActions ? 11 : 13,
                                fontWeight: FontWeight.bold)),
                        style: FilledButton.styleFrom(
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
                          minimumSize: Size(0, useCompactActions ? 40 : 44),
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                        ),
                      ),
                    ),
                    if (widget.onDelete != null) ...[
                      const SizedBox(width: 4),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: widget.isDeleting ? null : widget.onDelete,
                          icon: widget.isDeleting
                              ? SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2, color: cs.error),
                                )
                              : const Icon(Icons.delete_outline_rounded,
                                  size: 16),
                          label: const Text("Delete",
                              style: TextStyle(
                                  fontSize: 11, fontWeight: FontWeight.bold)),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: cs.error,
                            side: BorderSide(
                                color: cs.error.withValues(alpha: 0.6)),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12)),
                            minimumSize: const Size(0, 40),
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _fieldLabel(String key) => key
      .split("_")
      .where((part) => part.isNotEmpty)
      .map((part) => "${part[0].toUpperCase()}${part.substring(1)}")
      .join(" ");

  String _fieldValue(dynamic value) {
    final text = value.toString();
    final date = DateTime.tryParse(text);
    if (date != null && RegExp(r"^\d{4}-\d{2}-\d{2}").hasMatch(text)) {
      return "${date.day.toString().padLeft(2, "0")}-${date.month.toString().padLeft(2, "0")}-${date.year}";
    }
    return value is bool ? (value ? "Yes" : "No") : text;
  }
}

class _UploadRulesButton extends StatelessWidget {
  const _UploadRulesButton({required this.loadError});

  final String? loadError;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: () {
          showModalBottomSheet<void>(
            context: context,
            useSafeArea: true,
            showDragHandle: true,
            builder: (sheetContext) => Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              child: _InfoCard(loadError: loadError),
            ),
          );
        },
        icon: const Icon(Icons.info_outline_rounded, size: 18),
        label: const Text("Upload rules"),
        style: TextButton.styleFrom(
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 4),
        ),
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.loadError});

  final String? loadError;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: cs.primaryContainer.withValues(alpha: 0.3),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: cs.primary.withValues(alpha: 0.2)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.lightbulb_outline_rounded, color: cs.primary),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "Accepted file formats and upload options are set by your administrator for each document. Maximum file size is 15 MB.",
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: cs.onSurface,
                          fontWeight: FontWeight.w600,
                          height: 1.5,
                        ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    "Some documents may require additional details configured by your administrator before you choose a file.",
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                          height: 1.5,
                        ),
                  ),
                  if ((loadError ?? "").trim().isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: cs.errorContainer,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        "API warning: $loadError",
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: cs.onErrorContainer,
                              fontWeight: FontWeight.bold,
                            ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyCustomCard extends StatelessWidget {
  const _EmptyCustomCard();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: cs.surfaceContainerHighest.withValues(alpha: 0.3),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: cs.primaryContainer,
                shape: BoxShape.circle,
              ),
              child:
                  Icon(Icons.folder_open_rounded, size: 40, color: cs.primary),
            ),
            const SizedBox(height: 20),
            Text(
              "No custom documents",
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: cs.onSurface,
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const SizedBox(height: 8),
            Text(
              "Use 'Add New' to upload an extra file.",
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SelectedUploadFile {
  const _SelectedUploadFile({
    required this.fileName,
    required this.bytes,
    required this.sizeBytes,
    required this.fileExtension,
    required this.contentType,
  });

  final String fileName;
  final Uint8List bytes;
  final int sizeBytes;
  final String fileExtension;
  final String contentType;
}

enum _DocumentPickSource { camera, gallery, files }

class _DocumentDefinition {
  const _DocumentDefinition({
    required this.type,
    required this.displayName,
    required this.isRequired,
    this.allowPdf = true,
    this.allowsCameraOrGallery = false,
    this.allowedExtensions = const <String>[],
    this.uploadSources = const <String>["files"],
  });

  final String type;
  final String displayName;
  final bool isRequired;
  final bool allowPdf;
  final bool allowsCameraOrGallery;
  final List<String> allowedExtensions;
  final List<String> uploadSources;

  _DocumentDefinition copyWith({
    String? type,
    String? displayName,
    bool? isRequired,
    bool? allowPdf,
    bool? allowsCameraOrGallery,
    List<String>? allowedExtensions,
    List<String>? uploadSources,
  }) {
    return _DocumentDefinition(
      type: type ?? this.type,
      displayName: displayName ?? this.displayName,
      isRequired: isRequired ?? this.isRequired,
      allowPdf: allowPdf ?? this.allowPdf,
      allowsCameraOrGallery:
          allowsCameraOrGallery ?? this.allowsCameraOrGallery,
      allowedExtensions: allowedExtensions ?? this.allowedExtensions,
      uploadSources: uploadSources ?? this.uploadSources,
    );
  }
}

const List<_DocumentDefinition> _allStandardDefinitions = <_DocumentDefinition>[
  _DocumentDefinition(
    type: "cv",
    displayName: "CV / Resume",
    isRequired: true,
    allowedExtensions: <String>["pdf", "doc", "docx"],
  ),
  _DocumentDefinition(
    type: "degree",
    displayName: "Degree / Diploma Certificate",
    isRequired: true,
  ),
  _DocumentDefinition(
    type: "ndt",
    displayName: "NDT Certificate",
    isRequired: true,
  ),
  _DocumentDefinition(
    type: "pan",
    displayName: "PAN Card",
    isRequired: true,
    allowsCameraOrGallery: true,
  ),
  _DocumentDefinition(
    type: "aadhaar",
    displayName: "Aadhaar Card",
    isRequired: true,
    allowsCameraOrGallery: true,
  ),
  _DocumentDefinition(
    type: "bank_passbook",
    displayName: "Bank Passbook / Cancelled Cheque",
    isRequired: true,
    allowsCameraOrGallery: true,
  ),
  _DocumentDefinition(
    type: "selfie",
    displayName: "Selfie / Passport Size Photo",
    isRequired: false,
    allowPdf: false,
    allowsCameraOrGallery: true,
  ),
  _DocumentDefinition(
    type: "signature",
    displayName: "Signature Photo",
    isRequired: false,
    allowPdf: false,
    allowsCameraOrGallery: true,
  ),
  _DocumentDefinition(
    type: "appointment_letter",
    displayName: "Signed Appointment Letter",
    isRequired: false,
  ),
];

List<_DocumentDefinition> _getDefinitionsForRequiredTypes(
    Set<String>? requiredTypes) {
  if (requiredTypes == null) return const <_DocumentDefinition>[];
  final standardDefinitions = {
    for (final definition in _allStandardDefinitions)
      definition.type: definition,
  };
  return requiredTypes
      .map((type) =>
          standardDefinitions[type]?.copyWith(isRequired: true) ??
          _DocumentDefinition(
            type: type,
            displayName: type.replaceAll("_", " "),
            isRequired: true,
          ))
      .toList();
}

const _DocumentDefinition _customDefinition = _DocumentDefinition(
  type: "other",
  displayName: "Custom Document",
  isRequired: false,
);

String _extensionOf(String fileName) {
  final normalized = fileName.trim().toLowerCase();
  final dot = normalized.lastIndexOf(".");
  if (dot == -1 || dot == normalized.length - 1) return "";
  return normalized.substring(dot + 1);
}

String? _contentTypeForExtension(String extension) {
  switch (extension.trim().toLowerCase()) {
    case "jpg":
    case "jpeg":
      return "image/jpeg";
    case "png":
      return "image/png";
    case "pdf":
      return "application/pdf";
    case "doc":
      return "application/msword";
    case "docx":
      return "application/vnd.openxmlformats-officedocument.wordprocessingml.document";
    default:
      return null;
  }
}
