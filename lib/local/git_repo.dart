/// What a failed git call throws, and the ignore-file types of the backend that go with it.
library;

export '../backend/models.dart' show IgnoreAppend, IgnoreFileRef, IgnoreSnapshot;

/// A failure worth showing to the user, with git's own words kept.
class GitException implements Exception {
  GitException(this.message, {this.detail});

  final String message;

  /// The command line and working directory, when the caller knows them.
  final String? detail;

  @override
  String toString() => message;
}
