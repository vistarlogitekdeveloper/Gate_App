import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/gate_entry_repository_impl.dart';
import '../../domain/models/attachment.dart';

const _tileSize = 140.0;

/// The photos of a gate entry, to look at full size when tapped. A PDF is
/// named, and opens outside the app.
class EntryPhotos extends StatelessWidget {
  const EntryPhotos({super.key, required this.entryId, required this.photos});

  final String entryId;
  final List<AttachmentInfo> photos;

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.centerLeft,
        child: Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final photo in photos)
              if (_isPhoto(photo.fileName))
                _PhotoTile(
                    key: ValueKey(photo.id), entryId: entryId, photo: photo)
              else
                _FileTile(entryId: entryId, file: photo),
          ],
        ),
      );
}

bool _isPhoto(String fileName) =>
    RegExp(r'\.(jpe?g|png|webp|bmp)$', caseSensitive: false).hasMatch(fileName);

/// A link to the file. It works for ten minutes, so ask when it is needed.
Future<String> _link(WidgetRef ref, String entryId, String id) async {
  final response = await ref
      .read(gateEntryRepositoryProvider)
      .getAttachmentUrl(entryId, id);
  return response.data ?? (throw Exception(response.message));
}

Future<void> _openOutside(BuildContext context, WidgetRef ref, String entryId,
    AttachmentInfo file) async {
  var opened = false;
  try {
    opened = await launchUrl(Uri.parse(await _link(ref, entryId, file.id)),
        mode: LaunchMode.externalApplication);
  } catch (_) {
    // Said below.
  }
  if (opened || !context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${file.fileName} could not be opened.')));
}

class _PhotoTile extends ConsumerStatefulWidget {
  const _PhotoTile({super.key, required this.entryId, required this.photo});

  final String entryId;
  final AttachmentInfo photo;

  @override
  ConsumerState<_PhotoTile> createState() => _PhotoTileState();
}

class _PhotoTileState extends ConsumerState<_PhotoTile> {
  ImageProvider? _image;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    ImageProvider? image;
    try {
      final link = await _link(ref, widget.entryId, widget.photo.id);
      // A server without file storage of its own sends the file in the link.
      final inLink = Uri.parse(link).data;
      image = ResizeImage(
        inLink == null
            ? NetworkImage(link)
            : MemoryImage(inLink.contentAsBytes()) as ImageProvider,
        // An old 12-megapixel photo would take 48 MB of a phone's memory.
        width: 2000,
        height: 2000,
        policy: ResizeImagePolicy.fit,
      );
    } catch (_) {
      // Said on the tile.
    }
    if (!mounted) return;
    setState(() {
      _image = image;
      _failed = image == null;
    });
  }

  void _retry() {
    setState(() {
      _image = null;
      _failed = false;
    });
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;
    const loading = Center(
      child: SizedBox.square(
          dimension: 24, child: CircularProgressIndicator(strokeWidth: 2)),
    );
    if (_failed) {
      return _Tile(
        tooltip: 'Try again',
        onTap: _retry,
        child: const _Label(Icons.broken_image_outlined,
            'Not loaded.\nTap to try again'),
      );
    }
    return _Tile(
      tooltip: 'Open ${widget.photo.fileName}',
      onTap: image == null ? null : () => _show(image),
      child: image == null
          ? loading
          : Image(
              image: image,
              fit: BoxFit.cover,
              frameBuilder: (_, child, frame, now) =>
                  now || frame != null ? child : loading,
              errorBuilder: (_, __, ___) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) setState(() => _failed = true);
                });
                return loading;
              },
            ),
    );
  }

  void _show(ImageProvider image) => showDialog<void>(
        context: context,
        builder: (dialog) => Dialog.fullscreen(
          child: Scaffold(
            appBar: AppBar(
              leading: const CloseButton(),
              title: Text(widget.photo.fileName),
              actions: [
                Builder(
                  builder: (inside) => IconButton(
                    tooltip: 'Open in browser',
                    icon: const Icon(Icons.open_in_new),
                    onPressed: () => _openOutside(
                        inside, ref, widget.entryId, widget.photo),
                  ),
                ),
              ],
            ),
            body: InteractiveViewer(
              maxScale: 6,
              child: Center(child: Image(image: image)),
            ),
          ),
        ),
      );
}

class _FileTile extends ConsumerWidget {
  const _FileTile({required this.entryId, required this.file});

  final String entryId;
  final AttachmentInfo file;

  @override
  Widget build(BuildContext context, WidgetRef ref) => _Tile(
        tooltip: 'Open ${file.fileName}',
        onTap: () => _openOutside(context, ref, entryId, file),
        child: _Label(Icons.description_outlined, file.fileName),
      );
}

class _Tile extends StatelessWidget {
  const _Tile({required this.tooltip, required this.onTap, required this.child});

  final String tooltip;
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: colors.surfaceContainerHighest.withValues(alpha: 0.4),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.5)),
        ),
        child: SizedBox.square(
          dimension: _tileSize,
          child: Stack(
            fit: StackFit.expand,
            children: [child, InkWell(onTap: onTap)],
          ),
        ),
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.icon, this.text);

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, color: color),
          const SizedBox(height: 8),
          Text(text,
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: color)),
        ],
      ),
    );
  }
}
