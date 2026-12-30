import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../services/image_memory_cache.dart';

class CachedMemoryImage extends StatefulWidget {
  final String url;
  final BoxFit fit;

  const CachedMemoryImage({
    super.key,
    required this.url,
    this.fit = BoxFit.cover,
  });

  @override
  State<CachedMemoryImage> createState() => _CachedMemoryImageState();
}

class _CachedMemoryImageState extends State<CachedMemoryImage> {
  ui.Image? _image;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    // ⭐ Синхронно: если уже в кэше — сразу, без setState ⭐
    _image = ImageMemoryCache.getIfAvailable(widget.url);
    if (_image == null) {
      _load();
    }
  }

  @override
  void didUpdateWidget(covariant CachedMemoryImage old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) {
      _image = ImageMemoryCache.getIfAvailable(widget.url);
      if (_image == null) {
        _load();
      } else {
        setState(() {});
      }
    }
  }

  void _load() async {
    if (_loading) return;
    _loading = true;
    final img = await ImageMemoryCache.get(widget.url);
    if (!mounted) return;
    setState(() {
      _image = img;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    // ⭐ СИНХРОННО: если в кэше — рисуем сразу ⭐
    final cachedNow = _image ?? ImageMemoryCache.getIfAvailable(widget.url);
    if (cachedNow != null) {
      return RawImage(
        image: cachedNow,
        fit: widget.fit,
        filterQuality: FilterQuality.medium,
      );
    }
    return Container(
      color: Colors.grey.shade100,
      child: const Center(
        child: SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      ),
    );
  }
}