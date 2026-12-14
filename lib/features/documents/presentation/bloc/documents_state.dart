part of 'documents_bloc.dart';

enum DocumentsStatus { initial, loading, loaded, error }

class DocumentsState extends Equatable {
  final DocumentsStatus status;
  final List<EngineerDocument> documents;
  final Set<String> busyKeys;
  final String errorMessage;
  final bool isBulkProcessing;
  final String? bulkProgressMessage;

  // For one-off events
  final String? downloadedFilePath;
  final bool isImageDownloaded;
  final List<String>? shareFilePaths;
  final bool clearSelection;
  final String? snackbarMessage;
  final bool isErrorSnackbar;

  const DocumentsState({
    this.status = DocumentsStatus.initial,
    this.documents = const [],
    this.busyKeys = const {},
    this.errorMessage = "",
    this.isBulkProcessing = false,
    this.bulkProgressMessage,
    this.downloadedFilePath,
    this.isImageDownloaded = false,
    this.shareFilePaths,
    this.clearSelection = false,
    this.snackbarMessage,
    this.isErrorSnackbar = false,
  });

  DocumentsState copyWith({
    DocumentsStatus? status,
    List<EngineerDocument>? documents,
    Set<String>? busyKeys,
    String? errorMessage,
    bool? isBulkProcessing,
    String? bulkProgressMessage,
    bool clearBulkProgress = false,
    String? downloadedFilePath,
    bool? isImageDownloaded,
    List<String>? shareFilePaths,
    bool? clearSelection,
    String? snackbarMessage,
    bool? isErrorSnackbar,
    bool clearOneOffs = false,
  }) {
    return DocumentsState(
      status: status ?? this.status,
      documents: documents ?? this.documents,
      busyKeys: busyKeys ?? this.busyKeys,
      errorMessage: errorMessage ?? this.errorMessage,
      isBulkProcessing: isBulkProcessing ?? this.isBulkProcessing,
      bulkProgressMessage: clearBulkProgress
          ? null
          : (bulkProgressMessage ?? this.bulkProgressMessage),
      downloadedFilePath:
          clearOneOffs ? null : (downloadedFilePath ?? this.downloadedFilePath),
      isImageDownloaded:
          clearOneOffs ? false : (isImageDownloaded ?? this.isImageDownloaded),
      shareFilePaths:
          clearOneOffs ? null : (shareFilePaths ?? this.shareFilePaths),
      clearSelection:
          clearOneOffs ? false : (clearSelection ?? this.clearSelection),
      snackbarMessage:
          clearOneOffs ? null : (snackbarMessage ?? this.snackbarMessage),
      isErrorSnackbar:
          clearOneOffs ? false : (isErrorSnackbar ?? this.isErrorSnackbar),
    );
  }

  @override
  List<Object?> get props => [
        status,
        documents,
        busyKeys,
        errorMessage,
        isBulkProcessing,
        bulkProgressMessage,
        downloadedFilePath,
        isImageDownloaded,
        shareFilePaths,
        clearSelection,
        snackbarMessage,
        isErrorSnackbar,
      ];
}
