import 'package:flutter/material.dart';

class CampusBusRoutePage extends StatefulWidget {
  const CampusBusRoutePage({super.key});

  @override
  State<CampusBusRoutePage> createState() => _CampusBusRoutePageState();
}

class _CampusBusRoutePageState extends State<CampusBusRoutePage> {
  final TransformationController _transformController =
      TransformationController();

  @override
  void dispose() {
    _transformController.dispose();
    super.dispose();
  }

  void _resetMap() {
    _transformController.value = Matrix4.identity();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('校内公交路线'),
        actions: [
          IconButton(
            tooltip: '重置地图缩放',
            onPressed: _resetMap,
            icon: const Icon(Icons.center_focus_weak_rounded),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.secondaryContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    color: colors.onSecondaryContainer,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '线路图用于查看线路走向和站点位置。线路或站点如有调整，请以学校现场公告为准。',
                      style: TextStyle(color: colors.onSecondaryContainer),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) => InteractiveViewer(
                transformationController: _transformController,
                minScale: 0.75,
                maxScale: 5,
                boundaryMargin: const EdgeInsets.all(100),
                child: SizedBox(
                  width: constraints.maxWidth,
                  child: ColoredBox(
                    color: Colors.white,
                    child: Image.asset(
                      'assets/images/campus_bus_map.webp',
                      fit: BoxFit.contain,
                      alignment: Alignment.topCenter,
                    ),
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Text(
                '双指缩放并拖动查看；点击右上角可恢复初始视图。',
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
