import 'package:flutter/material.dart';

/// Animated skeleton loading placeholder
class Skeleton extends StatefulWidget {
  final double? width;
  final double height;
  final double borderRadius;
  final bool circle;

  const Skeleton({
    super.key,
    this.width,
    this.height = 16,
    this.borderRadius = 4,
    this.circle = false,
  });

  /// Create a text-like skeleton
  const Skeleton.text({
    super.key,
    this.width = 100,
    this.height = 14,
  })  : borderRadius = 4,
        circle = false;

  /// Create a circular skeleton (for avatars)
  const Skeleton.circle({
    super.key,
    double size = 40,
  })  : width = size,
        height = size,
        borderRadius = 0,
        circle = true;

  /// Create a rectangular skeleton (for cards/images)
  const Skeleton.rect({
    super.key,
    this.width,
    this.height = 100,
    this.borderRadius = 8,
  }) : circle = false;

  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton> with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _animation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(milliseconds: 1500),
      vsync: this,
    )..repeat();

    _animation = Tween<double>(begin: -1.0, end: 2.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final baseColor = isDark ? Colors.grey[800]! : Colors.grey[300]!;
    final highlightColor = isDark ? Colors.grey[700]! : Colors.grey[100]!;

    return AnimatedBuilder(
      animation: _animation,
      builder: (context, child) {
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            borderRadius: widget.circle
                ? null
                : BorderRadius.circular(widget.borderRadius),
            shape: widget.circle ? BoxShape.circle : BoxShape.rectangle,
            gradient: LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: [baseColor, highlightColor, baseColor],
              stops: [
                (_animation.value - 0.3).clamp(0.0, 1.0),
                _animation.value.clamp(0.0, 1.0),
                (_animation.value + 0.3).clamp(0.0, 1.0),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Skeleton for a table row
class SkeletonTableRow extends StatelessWidget {
  final int columns;
  final double height;

  const SkeletonTableRow({
    super.key,
    this.columns = 4,
    this.height = 48,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: List.generate(columns, (index) {
          return Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Skeleton.text(
                width: index == 0 ? 120 : 80,
              ),
            ),
          );
        }),
      ),
    );
  }
}

/// Skeleton for a list item
class SkeletonListItem extends StatelessWidget {
  final bool hasAvatar;
  final bool hasSubtitle;
  final bool hasTrailing;

  const SkeletonListItem({
    super.key,
    this.hasAvatar = true,
    this.hasSubtitle = true,
    this.hasTrailing = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          if (hasAvatar) ...[
            const Skeleton.circle(size: 40),
            const SizedBox(width: 16),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Skeleton.text(width: 150),
                if (hasSubtitle) ...[
                  const SizedBox(height: 8),
                  const Skeleton.text(width: 100, height: 12),
                ],
              ],
            ),
          ),
          if (hasTrailing) const Skeleton.text(width: 60),
        ],
      ),
    );
  }
}

/// Skeleton for a stat card
class SkeletonStatCard extends StatelessWidget {
  const SkeletonStatCard({super.key});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Skeleton.circle(size: 36),
                const Spacer(),
                Skeleton.text(width: 50, height: 20),
              ],
            ),
            const SizedBox(height: 16),
            const Skeleton.text(width: 80, height: 12),
            const SizedBox(height: 8),
            const Skeleton.text(width: 120, height: 32),
          ],
        ),
      ),
    );
  }
}

/// Skeleton for a chart
class SkeletonChart extends StatelessWidget {
  final double height;

  const SkeletonChart({
    super.key,
    this.height = 200,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Skeleton.text(width: 150, height: 18),
            const SizedBox(height: 20),
            Skeleton.rect(height: height - 58),
          ],
        ),
      ),
    );
  }
}

/// Skeleton for tenant detail
class SkeletonTenantDetail extends StatelessWidget {
  const SkeletonTenantDetail({super.key});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Row(
            children: [
              const Skeleton.circle(size: 48),
              const SizedBox(width: 16),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: const [
                  Skeleton.text(width: 200, height: 24),
                  SizedBox(height: 8),
                  Skeleton.text(width: 120, height: 14),
                ],
              ),
            ],
          ),
          const SizedBox(height: 32),

          // Tabs
          Row(
            children: List.generate(4, (index) {
              return Padding(
                padding: const EdgeInsets.only(right: 24),
                child: Skeleton.text(width: 80, height: 16),
              );
            }),
          ),
          const SizedBox(height: 24),

          // Content cards
          ...List.generate(3, (index) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Skeleton.text(width: 120, height: 16),
                      const SizedBox(height: 16),
                      ...List.generate(3, (i) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Row(
                            children: const [
                              Skeleton.text(width: 100),
                              Spacer(),
                              Skeleton.text(width: 150),
                            ],
                          ),
                        );
                      }),
                    ],
                  ),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}

/// Skeleton for dashboard
class SkeletonDashboard extends StatelessWidget {
  const SkeletonDashboard({super.key});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Welcome header
          const Skeleton.text(width: 250, height: 28),
          const SizedBox(height: 8),
          const Skeleton.text(width: 180, height: 14),
          const SizedBox(height: 32),

          // Stat cards
          Row(
            children: List.generate(4, (index) {
              return Expanded(
                child: Padding(
                  padding: EdgeInsets.only(
                    left: index == 0 ? 0 : 8,
                    right: index == 3 ? 0 : 8,
                  ),
                  child: const SkeletonStatCard(),
                ),
              );
            }),
          ),
          const SizedBox(height: 24),

          // Charts
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: const [
              Expanded(flex: 2, child: SkeletonChart(height: 250)),
              SizedBox(width: 16),
              Expanded(child: SkeletonChart(height: 250)),
            ],
          ),
        ],
      ),
    );
  }
}
