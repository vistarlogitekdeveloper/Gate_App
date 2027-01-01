import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/network/api_exceptions.dart';
import '../../../../core/platform/photo_shrink.dart';
import '../../../approvals/data/approvals_repository.dart';
import '../../data/gate_entry_repository_impl.dart';
import '../../domain/usecases/upload_gate_entry_attachment_usecase.dart';
import 'attachment_cache_controller.dart';

/// A photo or document waiting to follow its gate entry.
class UnsentPhoto {
  UnsentPhoto(this.gateEntryId, this.fileName,
      {this.path, this.bytes, required this.isNew, this.tried = false});

  final String gateEntryId;

  /// Its gate entry was just created, so it has no other photo.
  final bool isNew;
  String fileName;
  String? path;
  List<int>? bytes;

  /// It was sent at least once, with no good answer.
  bool tried;

  Future<void> shrink() async {
    final whole = bytes;
    if (whole == null) return;
    final small = await shrinkPhoto(fileName, whole);
    if (small == null) return;
    fileName = small.name;
    bytes = small.bytes;
    path = null;
  }
}

/// [why]: the server's reason, if it gave one. [refused]: sending it again is no
/// use.
typedef PhotoAnswer = ({bool arrived, bool refused, String why});

const PhotoAnswer _arrivedAnswer = (arrived: true, refused: false, why: '');

final entryPhotoSenderProvider = Provider(EntryPhotoSender.new);

class EntryPhotoSender {
  EntryPhotoSender(this.ref);

  final Ref ref;

  /// The second time it is first looked up: the photo may have arrived and only
  /// the answer been lost.
  Future<PhotoAnswer> send(UnsentPhoto photo) async {
    try {
      if (photo.tried && await _arrived(photo)) return _arrivedAnswer;
      if (!photo.tried) await photo.shrink();
      photo.tried = true;
      final response =
          await ref.read(uploadGateEntryAttachmentUseCaseProvider).execute(
                photo.gateEntryId,
                fileName: photo.fileName,
                filePath: photo.path,
                bytes: photo.bytes,
              );
      if (!response.success) {
        return (arrived: false, refused: isRefusal(response.statusCode, null), why: response.message);
      }
      if (response.data != null) {
        ref
            .read(attachmentCacheProvider.notifier)
            .addAttachment(photo.gateEntryId, response.data!);
      }
      return _arrivedAnswer;
    } catch (_) {
      return (arrived: false, refused: false, why: '');
    }
  }

  /// The photo of an entry held for the admin, once it is known to be held.
  Future<PhotoAnswer> sendToHeld(String heldEntryId, String fileName, {String? path, List<int>? bytes}) async {
    try {
      final small = bytes == null ? null : await shrinkPhoto(fileName, bytes);
      await ref.read(approvalsRepositoryProvider).uploadAttachment(heldEntryId,
          fileName: small?.name ?? fileName,
          filePath: small == null ? path : null,
          bytes: small?.bytes ?? bytes);
      return _arrivedAnswer;
    } on RefusedException catch (e) {
      return (arrived: false, refused: isRefusal(e.statusCode, null), why: e.message);
    } catch (_) {
      return (arrived: false, refused: false, why: '');
    }
  }

  Future<bool> _arrived(UnsentPhoto photo) async {
    // An older entry may have had a photo of this name all along.
    if (!photo.isNew) return false;
    try {
      final there = await ref
          .read(gateEntryRepositoryProvider)
          .getAttachments(photo.gateEntryId)
          .timeout(const Duration(seconds: 5));
      // Any photo is this one; the server stores it under a name of its own.
      return there.data?.isNotEmpty ?? false;
    } catch (_) {
      return false;
    }
  }
}
