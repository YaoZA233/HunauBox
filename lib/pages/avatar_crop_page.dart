import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

/// A simple square cropper. Drag the selection to choose which part is kept.
class AvatarCropPage extends StatefulWidget {
  const AvatarCropPage({super.key, required this.imagePath});

  final String imagePath;

  @override
  State<AvatarCropPage> createState() => _AvatarCropPageState();
}

class _AvatarCropPageState extends State<AvatarCropPage> {
  img.Image? _decoded;
  Size _imageSize = Size.zero;
  Size _displaySize = Size.zero;
  double _cropSize = 0;
  double _zoom = 1;
  Offset _cropPosition = Offset.zero;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _decodeImage();
  }

  Future<void> _decodeImage() async {
    final decoded = await img.decodeImageFile(widget.imagePath);
    if (!mounted) return;
    if (decoded == null) {
      Navigator.pop(context);
      return;
    }
    setState(() {
      _decoded = decoded;
      _imageSize = Size(decoded.width.toDouble(), decoded.height.toDouble());
    });
  }

  void _configureDisplay(Size available) {
    if (_imageSize.isEmpty || available.isEmpty) return;
    final scale = math.min(
      available.width / _imageSize.width,
      available.height / _imageSize.height,
    );
    final nextDisplaySize = Size(
      _imageSize.width * scale,
      _imageSize.height * scale,
    );
    if (_displaySize == nextDisplaySize) return;
    _displaySize = nextDisplaySize;
    _zoom = 1;
    _cropSize = math.min(nextDisplaySize.width, nextDisplaySize.height);
    _cropPosition = Offset(
      (nextDisplaySize.width - _cropSize) / 2,
      (nextDisplaySize.height - _cropSize) / 2,
    );
  }

  Future<void> _saveCrop() async {
    final source = _decoded;
    if (source == null || _saving) return;
    setState(() => _saving = true);
    try {
      final scaleX = source.width / _displaySize.width;
      final scaleY = source.height / _displaySize.height;
      final left = (_cropPosition.dx * scaleX).round().clamp(
        0,
        source.width - 1,
      );
      final top = (_cropPosition.dy * scaleY).round().clamp(
        0,
        source.height - 1,
      );
      final edge = (_cropSize * math.min(scaleX, scaleY))
          .round()
          .clamp(1, math.min(source.width - left, source.height - top))
          .toInt();
      final cropped = img.copyCrop(
        source,
        x: left,
        y: top,
        width: edge,
        height: edge,
      );
      if (!mounted) return;
      Navigator.pop(context, img.encodeJpg(cropped, quality: 92));
    } catch (_) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('图片裁剪失败，请换一张图片再试')));
      }
    }
  }

  void _moveCrop(Offset delta) {
    setState(() {
      _cropPosition = Offset(
        (_cropPosition.dx + delta.dx).clamp(0, _displaySize.width - _cropSize),
        (_cropPosition.dy + delta.dy).clamp(0, _displaySize.height - _cropSize),
      );
    });
  }

  void _setZoom(double zoom) {
    final previousCenter = _cropPosition + Offset(_cropSize / 2, _cropSize / 2);
    final minEdge = math.min(_displaySize.width, _displaySize.height);
    final nextSize = (minEdge / zoom).clamp(minEdge / 4, minEdge);
    setState(() {
      _zoom = zoom;
      _cropSize = nextSize;
      _cropPosition = Offset(
        (previousCenter.dx - nextSize / 2).clamp(
          0,
          _displaySize.width - nextSize,
        ),
        (previousCenter.dy - nextSize / 2).clamp(
          0,
          _displaySize.height - nextSize,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('裁剪头像')),
      body: SafeArea(
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              child: Text('调整头像取景范围'),
            ),
            Expanded(
              child: Center(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final available = Size(
                      constraints.maxWidth,
                      constraints.maxHeight,
                    );
                    _configureDisplay(available);
                    if (_decoded == null) {
                      return const CircularProgressIndicator();
                    }
                    return SizedBox.fromSize(
                      size: _displaySize,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Image.file(File(widget.imagePath), fit: BoxFit.fill),
                          Positioned(
                            left: 0,
                            top: 0,
                            width: _displaySize.width,
                            height: _cropPosition.dy,
                            child: const IgnorePointer(
                              child: ColoredBox(color: Colors.black45),
                            ),
                          ),
                          Positioned(
                            left: 0,
                            top: _cropPosition.dy + _cropSize,
                            width: _displaySize.width,
                            height:
                                _displaySize.height -
                                _cropPosition.dy -
                                _cropSize,
                            child: const IgnorePointer(
                              child: ColoredBox(color: Colors.black45),
                            ),
                          ),
                          Positioned(
                            left: 0,
                            top: _cropPosition.dy,
                            width: _cropPosition.dx,
                            height: _cropSize,
                            child: const IgnorePointer(
                              child: ColoredBox(color: Colors.black45),
                            ),
                          ),
                          Positioned(
                            left: _cropPosition.dx + _cropSize,
                            top: _cropPosition.dy,
                            width:
                                _displaySize.width -
                                _cropPosition.dx -
                                _cropSize,
                            height: _cropSize,
                            child: const IgnorePointer(
                              child: ColoredBox(color: Colors.black45),
                            ),
                          ),
                          Positioned(
                            left: _cropPosition.dx,
                            top: _cropPosition.dy,
                            width: _cropSize,
                            height: _cropSize,
                            child: GestureDetector(
                              onPanUpdate: (details) =>
                                  _moveCrop(details.delta),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  border: Border.all(
                                    color: Colors.white,
                                    width: 2,
                                  ),
                                ),
                                child: CustomPaint(
                                  painter: _CropGridPainter(),
                                  child: const SizedBox.expand(),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
              child: Row(
                children: [
                  const Icon(Icons.zoom_out_rounded, size: 20),
                  Expanded(
                    child: Slider(
                      value: _zoom,
                      min: 1,
                      max: 4,
                      divisions: 12,
                      label: '${_zoom.toStringAsFixed(1)}×',
                      onChanged: _decoded == null || _saving ? null : _setZoom,
                    ),
                  ),
                  const Icon(Icons.zoom_in_rounded, size: 20),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(
                '拖动方框调整位置 · 左右滑动调整缩放',
                style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(20),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _decoded == null || _saving ? null : _saveCrop,
                  icon: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.check_rounded),
                  label: const Text('使用此头像'),
                  style: FilledButton.styleFrom(
                    backgroundColor: colors.primary,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CropGridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: .75)
      ..strokeWidth = .8;
    for (var i = 1; i <= 2; i++) {
      final offset = size.width * i / 3;
      canvas.drawLine(Offset(offset, 0), Offset(offset, size.height), paint);
      canvas.drawLine(Offset(0, offset), Offset(size.width, offset), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _CropGridPainter oldDelegate) => false;
}
