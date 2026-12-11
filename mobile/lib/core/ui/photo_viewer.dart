import 'dart:io';

import 'package:flutter/material.dart';

import 'package:sitelog/core/ui/status_widgets.dart';

/// A photo either on the server (url) or on this phone (file, not yet uploaded).
typedef ViewerPhoto = ({String? url, String? filePath});

/// Full-screen swipeable photo viewer with pinch zoom.
class PhotoViewerScreen extends StatefulWidget {
  const PhotoViewerScreen({super.key, required this.photos, this.initialIndex = 0, this.caption});

  final List<ViewerPhoto> photos;
  final int initialIndex;
  final String? caption;

  static Future<void> open(BuildContext context, List<ViewerPhoto> photos, {int index = 0, String? caption}) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => PhotoViewerScreen(photos: photos, initialIndex: index, caption: caption),
      ),
    );
  }

  @override
  State<PhotoViewerScreen> createState() => _PhotoViewerScreenState();
}

class _PhotoViewerScreenState extends State<PhotoViewerScreen> {
  late final PageController _controller = PageController(initialPage: widget.initialIndex);
  late int _index = widget.initialIndex;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text('${_index + 1} / ${widget.photos.length}'),
      ),
      body: Column(
        children: [
          Expanded(
            child: PageView.builder(
              controller: _controller,
              itemCount: widget.photos.length,
              onPageChanged: (i) => setState(() => _index = i),
              itemBuilder: (_, i) {
                final photo = widget.photos[i];
                return InteractiveViewer(
                  maxScale: 5,
                  child: Center(
                    child: photo.filePath != null
                        ? Image.file(File(photo.filePath!), fit: BoxFit.contain)
                        : NetworkPhoto(photo.url!, fit: BoxFit.contain),
                  ),
                );
              },
            ),
          ),
          if (widget.caption != null && widget.caption!.isNotEmpty)
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(widget.caption!, style: const TextStyle(color: Colors.white)),
              ),
            ),
        ],
      ),
    );
  }
}
