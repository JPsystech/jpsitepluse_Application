import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter/services.dart';

import 'package:sitepulse_engineer/features/documents/data/services/documents_service.dart';
import 'package:sitepulse_engineer/shared/models/engineer_document_model.dart';
import 'package:sitepulse_engineer/core/storage/offline_sync_store.dart';
import 'package:sitepulse_engineer/core/error/error_handler.dart';

import '../../../../core/network/api_client.dart';

part 'documents_event.dart';
part 'documents_state.dart';

class DocumentsBloc extends Bloc<DocumentsEvent, DocumentsState> {
  static const _downloadsChannel = MethodChannel('com.jpsystech.sitepluse/downloads');
  final DocumentsService _documentService;

  DocumentsBloc({DocumentsService? documentService})
      : _documentService = documentService ?? DocumentsService(),
        super(const DocumentsState()) {
    on<LoadDocumentsRequested>(_onLoadDocumentsRequested);
    on<UploadDocumentRequested>(_onUploadDocumentRequested);
    on<ViewDocumentRequested>(_onViewDocumentRequested);
    on<DownloadDocumentToPhoneRequested>(_onDownloadDocumentToPhoneRequested);
    on<DeleteDocumentRequested>(_onDeleteDocumentRequested);
  }

  String _friendlyUploadError(String message) {
    final lower = message.toLowerCase();
    if (lower.contains("too large")) {
      return "File size too large. Please upload a file smaller than 15 MB.";
    }
    if (lower.contains("unsupported") ||
        lower.contains("only jpg") ||
        lower.contains("only png")) {
      return "Unsupported format. Please select an allowed document format.";
    }
    return message.isEmpty ? "Upload failed. Please try again." : message;
  }

  Future<void> _onLoadDocumentsRequested(
      LoadDocumentsRequested event, Emitter<DocumentsState> emit) async {
    if (event.showLoader) {
      emit(state.copyWith(
          status: DocumentsStatus.loading,
          errorMessage: "",
          clearOneOffs: true));
    }

    try {
      final docs =
          await _documentService.listDocuments(token: event.sessionToken);

      // Merge with offline queue
      final offlineDocs = await OfflineSyncStore.getDocumentQueue();
      for (var offlineDoc in offlineDocs) {
        final docType = offlineDoc['document_type'];
        final index = docs.indexWhere((d) => d.documentType == docType);
        if (index != -1) {
          final existing = docs[index];
          docs[index] = EngineerDocument(
            id: existing.id,
            engineerId: existing.engineerId,
            documentType: existing.documentType,
            documentName: existing.documentName,
            fileUrl: offlineDoc['local_file_path'], // trick UI into using local file path
            originalFilename: offlineDoc['original_filename'],
            contentType: existing.contentType,
            sizeBytes: existing.sizeBytes,
            verificationStatus: "pending",
            adminRemarks: existing.adminRemarks,
            isRequired: existing.isRequired,
            requiredLabel: existing.requiredLabel,
            uploadedAt: existing.uploadedAt,
            updatedAt: existing.updatedAt,
          );
        } else {
          docs.add(EngineerDocument(
            id: "-1",
            engineerId: "",
            documentType: docType,
            documentName: offlineDoc['document_name'] ?? docType,
            fileUrl: offlineDoc['local_file_path'],
            originalFilename: offlineDoc['original_filename'],
            contentType: offlineDoc['content_type'] ?? "application/pdf",
            sizeBytes: offlineDoc['size_bytes'] ?? 0,
            verificationStatus: "pending",
            adminRemarks: null,
            isRequired: false,
            requiredLabel: null,
            uploadedAt: DateTime.now(),
            updatedAt: DateTime.now(),
          ));
        }
      }

      emit(state.copyWith(
        status: DocumentsStatus.loaded,
        documents: docs,
        clearOneOffs: true,
      ));
    } catch (e) {
      final appError = ErrorHandler.handle(e);
      emit(state.copyWith(
        status: DocumentsStatus.error,
        errorMessage: appError.userMessage,
        clearOneOffs: true,
      ));
    }
  }

  Future<void> _onUploadDocumentRequested(
      UploadDocumentRequested event, Emitter<DocumentsState> emit) async {
    if (state.busyKeys.contains(event.busyKey)) return;

    final newBusyKeys = Set<String>.from(state.busyKeys)..add(event.busyKey);
    emit(state.copyWith(busyKeys: newBusyKeys, clearOneOffs: true));

    try {
      final doc = await _documentService.uploadDocumentBytes(
        token: event.sessionToken,
        documentType: event.documentType,
        documentName: event.documentName,
        bytes: event.bytes,
        originalFileName: event.originalFileName,
        contentType: event.contentType,
        sizeBytes: event.sizeBytes,
        fileExtension: event.fileExtension,
        fieldValues: event.fieldValues,
      );

      // Auto-cache the file for offline viewing
      final tempDir = await getTemporaryDirectory();
      final name = doc.effectiveFileName.isEmpty
          ? "document_${doc.id}.pdf"
          : doc.effectiveFileName;
      final safeName = name
          .replaceAll("\\", "_")
          .replaceAll("/", "_")
          .replaceAll(":", "_")
          .replaceAll("*", "_")
          .replaceAll("?", "_")
          .replaceAll("\"", "_")
          .replaceAll("<", "_")
          .replaceAll(">", "_")
          .replaceAll("|", "_");
      final file = File("${tempDir.path}${Platform.pathSeparator}$safeName");
      await file.writeAsBytes(event.bytes, flush: true);

      // Automatically reload documents after success
      final docs =
          await _documentService.listDocuments(token: event.sessionToken);

      final updatedBusyKeys = Set<String>.from(state.busyKeys)
        ..remove(event.busyKey);

      emit(state.copyWith(
        documents: docs,
        busyKeys: updatedBusyKeys,
        snackbarMessage: "Document uploaded successfully",
        isErrorSnackbar: false,
        clearOneOffs: false,
      ));
    } catch (e) {
      final isOffline = ErrorHandler.isOfflineError(e);
      
      final updatedBusyKeys = Set<String>.from(state.busyKeys)
        ..remove(event.busyKey);

      if (isOffline) {
        try {
          // Save file locally
          final tempDir = await getApplicationDocumentsDirectory();
          final safeName = "offline_upload_${DateTime.now().millisecondsSinceEpoch}_${event.originalFileName}";
          final file = File("${tempDir.path}${Platform.pathSeparator}$safeName");
          await file.writeAsBytes(event.bytes, flush: true);

          // Queue upload
          await OfflineSyncStore.queueDocumentUpload({
            "document_type": event.documentType,
            "document_name": event.documentName,
            "original_filename": event.originalFileName,
            "content_type": event.contentType,
            "size_bytes": event.sizeBytes,
            "file_extension": event.fileExtension,
            "field_values": event.fieldValues,
            "local_file_path": file.path,
          });

          emit(state.copyWith(
            busyKeys: updatedBusyKeys,
            snackbarMessage: "Document queued for offline upload",
            isErrorSnackbar: false,
            clearOneOffs: false,
          ));
          return;
        } catch (queueError) {
          // If queueing fails, fallback to standard error handling
        }
      }

      final appError = ErrorHandler.handle(e);
      final msg = _friendlyUploadError(appError.userMessage);

      // Refresh document list in case Admin already uploaded/approved this document
      List<EngineerDocument>? refreshedDocs;
      try {
        refreshedDocs =
            await _documentService.listDocuments(token: event.sessionToken);
      } catch (_) {}

      emit(state.copyWith(
        documents: refreshedDocs ?? state.documents,
        busyKeys: updatedBusyKeys,
        snackbarMessage: msg,
        isErrorSnackbar: true,
        clearOneOffs: false,
      ));
    }
  }

  bool _isImageDocument(EngineerDocument doc) {
    final ct = doc.contentType.trim().toLowerCase();
    if (ct.startsWith("image/")) return true;
    final ext = doc.effectiveFileName.split('.').last.toLowerCase();
    return const {"jpg", "jpeg", "png", "webp", "gif", "bmp"}.contains(ext);
  }

  Future<void> _onViewDocumentRequested(
      ViewDocumentRequested event, Emitter<DocumentsState> emit) async {
    if (state.busyKeys.contains(event.busyKey)) return;

    final newBusyKeys = Set<String>.from(state.busyKeys)..add(event.busyKey);
    emit(state.copyWith(busyKeys: newBusyKeys, clearOneOffs: true));

    try {
      final url = event.document.fileUrl.trim();
      var isImage = _isImageDocument(event.document);
      
      // If it's an offline queued document, the URL is actually a local file path
      if (File(url).existsSync()) {
        final detectedExtension = _extensionFromBytes(await File(url).readAsBytes());
        if (detectedExtension.isNotEmpty) {
          isImage = _isImageExtension(detectedExtension);
        }
        final updatedBusyKeys = Set<String>.from(state.busyKeys)..remove(event.busyKey);
        emit(state.copyWith(
          busyKeys: updatedBusyKeys,
          downloadedFilePath: url,
          isImageDownloaded: isImage,
          clearOneOffs: false,
        ));
        return;
      }

      final tempDir = await getTemporaryDirectory();
      var safeName = event.document.downloadFileName;
      var file = File("${tempDir.path}${Platform.pathSeparator}$safeName");
      
      // If the file already exists locally, use the cached version directly
      if (!(await file.exists())) {
        final dio = await ApiClient.instance.dio;
        String absoluteUrl = url;
        if (!url.startsWith('http')) {
           final baseUrl = dio.options.baseUrl;
           absoluteUrl = "$baseUrl$url";
        }
        
        final response = await dio.get(
          absoluteUrl,
          options: Options(responseType: ResponseType.bytes),
        );
        if (response.statusCode != null && (response.statusCode! < 200 || response.statusCode! >= 300)) {
          throw "Failed to download file";
        }
        await file.writeAsBytes(response.data as List<int>, flush: true);
      }

      final detectedExtension = _extensionFromBytes(await file.readAsBytes());
      if (detectedExtension.isNotEmpty) {
        isImage = _isImageExtension(detectedExtension);
        if (safeName.toLowerCase().endsWith('.bin')) {
          final resolvedName = '${safeName.substring(0, safeName.length - 4)}$detectedExtension';
          final resolvedFile = File("${tempDir.path}${Platform.pathSeparator}$resolvedName");
          if (!await resolvedFile.exists()) await file.copy(resolvedFile.path);
          file = resolvedFile;
        }
      }

      final updatedBusyKeys = Set<String>.from(state.busyKeys)
        ..remove(event.busyKey);

      emit(state.copyWith(
        busyKeys: updatedBusyKeys,
        downloadedFilePath: file.path,
        isImageDownloaded: isImage,
        clearOneOffs: false,
      ));
    } catch (e) {
      final updatedBusyKeys = Set<String>.from(state.busyKeys)
        ..remove(event.busyKey);

      final appError = ErrorHandler.handle(e);
      final msg = _friendlyUploadError(appError.userMessage);
      
      emit(state.copyWith(
        busyKeys: updatedBusyKeys,
        snackbarMessage: "Unable to open file. $msg",
        isErrorSnackbar: true,
        clearOneOffs: false,
      ));
    }
  }

  Future<void> _onDownloadDocumentToPhoneRequested(
      DownloadDocumentToPhoneRequested event, Emitter<DocumentsState> emit) async {
    if (state.busyKeys.contains(event.busyKey)) return;

    final newBusyKeys = Set<String>.from(state.busyKeys)..add(event.busyKey);
    emit(state.copyWith(busyKeys: newBusyKeys, clearOneOffs: true));

    try {
      final url = event.document.fileUrl.trim();
      if (url.isEmpty) {
        throw "File URL is not available.";
      }

      var safeName = event.document.downloadFileName;

      // Check if file is in local cache or offline queue first
      final tempDir = await getTemporaryDirectory();
      final cachedFile = File("${tempDir.path}${Platform.pathSeparator}$safeName");
      late final Uint8List bytes;

      if (File(url).existsSync()) {
        bytes = await File(url).readAsBytes();
      } else if (await cachedFile.exists()) {
        bytes = await cachedFile.readAsBytes();
      } else {
        final dio = await ApiClient.instance.dio;
        String absoluteUrl = url;
        if (!url.startsWith('http')) {
          final baseUrl = dio.options.baseUrl;
          absoluteUrl = "$baseUrl$url";
        }

        final response = await dio.get(
          absoluteUrl,
          options: Options(responseType: ResponseType.bytes),
        );
        if (response.statusCode != null && (response.statusCode! < 200 || response.statusCode! >= 300)) {
          throw "Failed to download file";
        }
        bytes = Uint8List.fromList(List<int>.from(response.data as List<int>));
      }

      if (safeName.toLowerCase().endsWith('.bin')) {
        final detectedExtension = _extensionFromBytes(bytes);
        if (detectedExtension.isNotEmpty) {
          safeName = '${safeName.substring(0, safeName.length - 4)}$detectedExtension';
        }
      }

      final mimeType = event.document.contentType.trim().isEmpty
          ? _mimeTypeForFileName(safeName)
          : event.document.contentType.trim().toLowerCase().split(';').first.trim();
      if (Platform.isAndroid || Platform.isIOS) {
        await _downloadsChannel.invokeMethod<String>('saveFileToDownloads', {
          'fileName': safeName,
          'mimeType': mimeType,
          'bytes': bytes,
        });
      } else {
        final targetDir = await getApplicationDocumentsDirectory();
        await File("${targetDir.path}${Platform.pathSeparator}$safeName")
            .writeAsBytes(bytes, flush: true);
      }

      final updatedBusyKeys = Set<String>.from(state.busyKeys)..remove(event.busyKey);

      emit(state.copyWith(
        busyKeys: updatedBusyKeys,
        snackbarMessage: Platform.isIOS
            ? "Choose a location in Files to save: $safeName"
            : "Saved to Downloads: $safeName",
        isErrorSnackbar: false,
        clearOneOffs: false,
      ));
    } catch (e) {
      final updatedBusyKeys = Set<String>.from(state.busyKeys)..remove(event.busyKey);

      final appError = ErrorHandler.handle(e);
      final msg = _friendlyUploadError(appError.userMessage);

      emit(state.copyWith(
        busyKeys: updatedBusyKeys,
        snackbarMessage: "Failed to download. $msg",
        isErrorSnackbar: true,
        clearOneOffs: false,
      ));
    }
  }

  String _mimeTypeForFileName(String fileName) {
    final ext = fileName.split('.').last.toLowerCase();
    const values = {
      'pdf': 'application/pdf', 'jpg': 'image/jpeg', 'jpeg': 'image/jpeg',
      'png': 'image/png', 'webp': 'image/webp', 'gif': 'image/gif',
      'bmp': 'image/bmp', 'doc': 'application/msword',
      'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    };
    return values[ext] ?? 'application/octet-stream';
  }

  String _extensionFromBytes(Uint8List bytes) {
    if (bytes.length >= 4 && String.fromCharCodes(bytes.take(4)) == '%PDF') return '.pdf';
    if (bytes.length >= 8 && bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4e && bytes[3] == 0x47) return '.png';
    if (bytes.length >= 3 && bytes[0] == 0xff && bytes[1] == 0xd8 && bytes[2] == 0xff) return '.jpg';
    if (bytes.length >= 6 &&
        (String.fromCharCodes(bytes.take(6)) == 'GIF89a' ||
            String.fromCharCodes(bytes.take(6)) == 'GIF87a')) return '.gif';
    if (bytes.length >= 12 && String.fromCharCodes(bytes.take(4)) == 'RIFF' && String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP') return '.webp';
    return '';
  }

  bool _isImageExtension(String extension) =>
      const {'.jpg', '.jpeg', '.png', '.webp', '.gif', '.bmp'}
          .contains(extension.toLowerCase());

  Future<void> _onDeleteDocumentRequested(
      DeleteDocumentRequested event, Emitter<DocumentsState> emit) async {
    final busy = Set<String>.from(state.busyKeys)..add(event.busyKey);
    emit(state.copyWith(busyKeys: busy, clearOneOffs: true));

    try {
      await _documentService.deleteDocument(
        token: event.sessionToken,
        documentId: event.documentId,
      );

      final updatedDocs =
          state.documents.where((d) => d.id != event.documentId).toList();

      final clearedBusy = Set<String>.from(state.busyKeys)
        ..remove(event.busyKey);
      emit(state.copyWith(
        documents: updatedDocs,
        busyKeys: clearedBusy,
        snackbarMessage: "Document deleted successfully",
        isErrorSnackbar: false,
        clearOneOffs: false,
      ));
    } catch (e) {
      final clearedBusy = Set<String>.from(state.busyKeys)
        ..remove(event.busyKey);
      final appError = ErrorHandler.handle(e);
      emit(state.copyWith(
        busyKeys: clearedBusy,
        snackbarMessage: appError.userMessage,
        isErrorSnackbar: true,
        clearOneOffs: false,
      ));
    }
  }
}
