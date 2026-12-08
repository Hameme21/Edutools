import 'dart:math' as math;
import 'package:flutter/material.dart';

bool get _isAutomatedWidgetTest =>
    WidgetsBinding.instance.runtimeType.toString().contains('TestWidgetsFlutterBinding');

/// Ambient background combining the Blender 5.3 rendered educational scene
/// (`assets/3d/edutools_3d_bg.png`) with real-time 3D perspective wireframe
/// educational objects (curling book, atom orbits, polyhedra) in background depth.
class Educational3DBackground extends StatefulWidget {
  final double opacity;

  const Educational3DBackground({super.key, this.opacity = 0.22});

  @override
  State<Educational3DBackground> createState() => _Educational3DBackgroundState();
}

class _Educational3DBackgroundState extends State<Educational3DBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 24),
    );
    if (!_isAutomatedWidgetTest) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final disableAnim =
        _isAutomatedWidgetTest ||
        (MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    if (disableAnim && _controller.isAnimating) {
      _controller.stop();
    } else if (!disableAnim && !_controller.isAnimating) {
      _controller.repeat();
    }

    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          Opacity(
            opacity: isDark ? widget.opacity + 0.06 : widget.opacity,
            child: Image.asset(
              'assets/3d/edutools_3d_bg.png',
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => const SizedBox.shrink(),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: isDark
                    ? [
                        const Color(0xFF0B1120).withValues(alpha: 0.72),
                        const Color(0xFF0F172A).withValues(alpha: 0.86),
                      ]
                    : [
                        const Color(0xFFF8FAFC).withValues(alpha: 0.78),
                        const Color(0xFFEEF2FF).withValues(alpha: 0.88),
                      ],
              ),
            ),
          ),
          AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              return CustomPaint(
                painter: _FloatingEducational3DPainter(
                  phase: _controller.value * math.pi * 2,
                  isDark: isDark,
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _FloatingEducational3DPainter extends CustomPainter {
  final double phase;
  final bool isDark;

  _FloatingEducational3DPainter({required this.phase, required this.isDark});

  Offset _project(
    double x,
    double y,
    double z,
    Offset center,
    double rx,
    double ry,
    double depth,
  ) {
    final y1 = y * math.cos(rx) - z * math.sin(rx);
    final z1 = y * math.sin(rx) + z * math.cos(rx);
    final x2 = x * math.cos(ry) + z1 * math.sin(ry);
    final z2 = -x * math.sin(ry) + z1 * math.cos(ry);

    const fov = 380.0;
    final scale = fov / (fov + depth + z2);
    return Offset(center.dx + x2 * scale, center.dy + y1 * scale);
  }

  void _drawOctahedron(
    Canvas canvas,
    Offset center,
    double radius,
    double rx,
    double ry,
    Paint paint,
  ) {
    final raw = [
      [radius, 0.0, 0.0],
      [-radius, 0.0, 0.0],
      [0.0, radius, 0.0],
      [0.0, -radius, 0.0],
      [0.0, 0.0, radius],
      [0.0, 0.0, -radius],
    ];
    const edges = [
      [0, 2],
      [0, 3],
      [0, 4],
      [0, 5],
      [1, 2],
      [1, 3],
      [1, 4],
      [1, 5],
      [2, 4],
      [4, 3],
      [3, 5],
      [5, 2],
    ];
    final pts = raw
        .map((p) => _project(p[0], p[1], p[2], center, rx, ry, 240))
        .toList();
    for (final e in edges) {
      canvas.drawLine(pts[e[0]], pts[e[1]], paint);
    }
  }

  void _drawCurlingBook(
    Canvas canvas,
    Offset center,
    double size,
    double rx,
    double ry,
    double curlPhase,
    Paint paint,
  ) {
    final c = math.sin(curlPhase) * size * 0.45;
    final raw = [
      [0.0, -size * 0.75, 0.0],
      [0.0, size * 0.75, 0.0],
      [-size, -size * 0.75, size * 0.25],
      [-size, size * 0.75, size * 0.25],
      [size, -size * 0.75, size * 0.25],
      [size, size * 0.75, size * 0.25],
      [size * 0.55, -size * 0.7, size * 0.72 + c],
      [size * 0.55, size * 0.7, size * 0.72 + c],
    ];
    const edges = [
      [0, 1],
      [0, 2],
      [1, 3],
      [2, 3],
      [0, 4],
      [1, 5],
      [4, 5],
      [0, 6],
      [1, 7],
      [6, 7],
    ];
    final pts = raw
        .map((p) => _project(p[0], p[1], p[2], center, rx, ry, 280))
        .toList();
    for (final e in edges) {
      canvas.drawLine(pts[e[0]], pts[e[1]], paint);
    }
  }

  void _drawAtomRings(
    Canvas canvas,
    Offset center,
    double radius,
    double rx,
    double ry,
    Paint paint,
  ) {
    for (int r = 0; r < 3; r++) {
      final path = Path();
      final tilt = (r * math.pi) / 3;
      const steps = 28;
      for (int s = 0; s <= steps; s++) {
        final ang = (s / steps) * math.pi * 2;
        final px = math.cos(ang) * radius;
        final py = math.sin(ang) * radius * 0.42;
        final tx = px * math.cos(tilt) - py * math.sin(tilt);
        final ty = px * math.sin(tilt) + py * math.cos(tilt);
        final pt = _project(tx, ty, math.sin(ang) * 10, center, rx, ry, 260);
        if (s == 0) {
          path.moveTo(pt.dx, pt.dy);
        } else {
          path.lineTo(pt.dx, pt.dy);
        }
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final alpha = isDark ? 0.26 : 0.18;
    final bluePaint = Paint()
      ..color = const Color(0xFF3B82F6).withValues(alpha: alpha)
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final violetPaint = Paint()
      ..color = const Color(0xFF8B5CF6).withValues(alpha: alpha)
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final tealPaint = Paint()
      ..color = const Color(0xFF14B8A6).withValues(alpha: alpha)
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    _drawCurlingBook(
      canvas,
      Offset(size.width * 0.15, size.height * 0.22 + math.sin(phase) * 10),
      30,
      0.55 + math.sin(phase) * 0.15,
      0.35 + phase * 0.5,
      phase * 2,
      bluePaint,
    );
    _drawOctahedron(
      canvas,
      Offset(size.width * 0.85, size.height * 0.20 + math.cos(phase) * 10),
      28,
      phase * 0.6,
      phase * 0.9,
      violetPaint,
    );
    _drawAtomRings(
      canvas,
      Offset(size.width * 0.82, size.height * 0.78 + math.sin(phase + 1) * 8),
      34,
      0.65 + math.sin(phase) * 0.2,
      phase * 0.8,
      tealPaint,
    );
    _drawCurlingBook(
      canvas,
      Offset(size.width * 0.16, size.height * 0.80 + math.cos(phase + 2) * 8),
      24,
      0.45,
      -phase * 0.4,
      phase * 2 + 1.2,
      violetPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _FloatingEducational3DPainter oldDelegate) {
    return oldDelegate.phase != phase || oldDelegate.isDark != isDark;
  }
}

/// Switches between child views with a 3D page-curling perspective transition
/// paired with an iridescent organic oil-paint fluid wipe across the screen.
class OilTransitionSwitcher extends StatefulWidget {
  final Widget child;
  final Duration duration;

  const OilTransitionSwitcher({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 520),
  });

  @override
  State<OilTransitionSwitcher> createState() => _OilTransitionSwitcherState();
}

class _OilTransitionSwitcherState extends State<OilTransitionSwitcher>
    with SingleTickerProviderStateMixin {
  late final AnimationController _wipeController;
  late Widget _displayedChild;

  @override
  void initState() {
    super.initState();
    _displayedChild = widget.child;
    _wipeController = AnimationController(
      vsync: this,
      duration: widget.duration,
    );
  }

  @override
  void didUpdateWidget(covariant OilTransitionSwitcher oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.child.key != oldWidget.child.key) {
      _displayedChild = widget.child;
      final disableAnim = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      if (!disableAnim) {
        _wipeController.forward(from: 0.0);
      }
    } else {
      _displayedChild = widget.child;
    }
  }

  @override
  void dispose() {
    _wipeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        AnimatedBuilder(
          animation: _wipeController,
          builder: (context, child) {
            final t = _wipeController.value;
            if (!_wipeController.isAnimating || t == 0 || t == 1) {
              return child!;
            }
            final curlProgress = Curves.easeOutCubic.transform(t);
            final rotateY = (1.0 - curlProgress) * -0.22;
            final rotateX = (1.0 - curlProgress) * 0.08;
            final scale = 0.96 + 0.04 * curlProgress;
            final matrix = Matrix4.identity()
              ..setEntry(3, 2, 0.0011)
              ..rotateY(rotateY)
              ..rotateX(rotateX);
            return Transform(
              alignment: Alignment.centerLeft,
              transform: matrix,
              child: Transform.scale(
                scale: scale,
                child: Opacity(
                  opacity: curlProgress.clamp(0.0, 1.0),
                  child: child,
                ),
              ),
            );
          },
          child: _displayedChild,
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _wipeController,
              builder: (context, _) {
                if (!_wipeController.isAnimating ||
                    _wipeController.value == 0 ||
                    _wipeController.value == 1) {
                  return const SizedBox.shrink();
                }
                return CustomPaint(
                  painter: _OilWaveTransitionPainter(
                    progress: _wipeController.value,
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _OilWaveTransitionPainter extends CustomPainter {
  final double progress;

  _OilWaveTransitionPainter({required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    final alpha = math.sin(progress * math.pi).clamp(0.0, 1.0);
    if (alpha <= 0.01) return;

    final sweep = progress < 0.5 ? progress * 2 : (1.0 - (progress - 0.5) * 2);
    final frontX = size.width * (sweep * 1.28).clamp(0.0, 1.15);

    final path = Path()..moveTo(0, 0);
    const steps = 28;
    for (int i = 0; i <= steps; i++) {
      final t = i / steps;
      final y = t * size.height;
      final ripple =
          math.sin(t * math.pi * 5 + progress * 9.0) * 34.0 * alpha;
      path.lineTo((frontX + ripple).clamp(0.0, size.width + 40), y);
    }
    path.lineTo(0, size.height);
    path.close();

    final paint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          const Color(0xFF0F172A).withValues(alpha: 0.72 * alpha),
          const Color(0xFF2563EB).withValues(alpha: 0.74 * alpha),
          const Color(0xFF8B5CF6).withValues(alpha: 0.72 * alpha),
          const Color(0xFF14B8A6).withValues(alpha: 0.65 * alpha),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _OilWaveTransitionPainter oldDelegate) {
    return oldDelegate.progress != progress;
  }
}

/// Interactive 3D curling card wrapper adding subtle 3D perspective tilt on
/// touch/press and a realistic curled top-right paper corner flap.
class PageCurlCard extends StatefulWidget {
  final Widget child;
  final EdgeInsetsGeometry? margin;

  const PageCurlCard({super.key, required this.child, this.margin});

  @override
  State<PageCurlCard> createState() => _PageCurlCardState();
}

class _PageCurlCardState extends State<PageCurlCard> {
  bool _curled = false;

  @override
  Widget build(BuildContext context) {
    final matrix = Matrix4.identity()
      ..setEntry(3, 2, 0.001)
      ..rotateX(_curled ? 0.025 : 0.0)
      ..rotateY(_curled ? -0.03 : 0.0);

    return Listener(
      onPointerDown: (_) => setState(() => _curled = true),
      onPointerUp: (_) => setState(() => _curled = false),
      onPointerCancel: (_) => setState(() => _curled = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        margin: widget.margin,
        transformAlignment: Alignment.center,
        transform: matrix,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            widget.child,
            Positioned(
              top: 0,
              right: 0,
              child: IgnorePointer(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  width: _curled ? 24 : 14,
                  height: _curled ? 24 : 14,
                  child: CustomPaint(
                    painter: _CornerCurlPainter(
                      isDark: Theme.of(context).brightness == Brightness.dark,
                    ),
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

class _CornerCurlPainter extends CustomPainter {
  final bool isDark;

  _CornerCurlPainter({required this.isDark});

  @override
  void paint(Canvas canvas, Size size) {
    final flap = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height)
      ..close();

    final fold = Path()
      ..moveTo(0, 0)
      ..lineTo(0, size.height)
      ..lineTo(size.width, size.height)
      ..close();

    canvas.drawPath(
      flap,
      Paint()
        ..color = isDark
            ? const Color(0xFF0B1120).withValues(alpha: 0.42)
            : const Color(0xFFE2E8F0).withValues(alpha: 0.75),
    );
    canvas.drawPath(
      fold,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [
            const Color(0xFF3B82F6).withValues(alpha: 0.35),
            const Color(0xFF8B5CF6).withValues(alpha: 0.22),
          ],
        ).createShader(Rect.fromLTWH(0, 0, size.width, size.height)),
    );
  }

  @override
  bool shouldRepaint(covariant _CornerCurlPainter oldDelegate) {
    return oldDelegate.isDark != isDark;
  }
}

/// Studio card displaying the Blender 5.3 educational 3D animation loop
/// with interactive Oil Transition & Page Curl preview pulse.
class Blender3DShowcaseBanner extends StatefulWidget {
  const Blender3DShowcaseBanner({super.key});

  @override
  State<Blender3DShowcaseBanner> createState() =>
      _Blender3DShowcaseBannerState();
}

class _Blender3DShowcaseBannerState extends State<Blender3DShowcaseBanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _oilPulse;

  @override
  void initState() {
    super.initState();
    _oilPulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
    );
  }

  @override
  void dispose() {
    _oilPulse.dispose();
    super.dispose();
  }

  void _playOilWave() {
    _oilPulse.forward(from: 0.0);
  }

  @override
  Widget build(BuildContext context) {
    return PageCurlCard(
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFF0F172A),
              Color(0xFF1E3A8A),
              Color(0xFF4C1D95),
            ],
          ),
          border: Border.all(
            color: const Color(0xFF60A5FA).withValues(alpha: 0.35),
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF1D4ED8).withValues(alpha: 0.22),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < 460;
            final preview = ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Stack(
                children: [
                  AspectRatio(
                    aspectRatio: 16 / 9,
                    child: Image.asset(
                      _isAutomatedWidgetTest
                          ? 'assets/3d/edutools_3d_bg.png'
                          : 'assets/3d/edutools_3d_animation.webp',
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Container(
                        color: const Color(0xFF1E293B),
                        alignment: Alignment.center,
                        child: const Icon(
                          Icons.view_in_ar_rounded,
                          color: Colors.white70,
                          size: 36,
                        ),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: IgnorePointer(
                      child: AnimatedBuilder(
                        animation: _oilPulse,
                        builder: (context, _) {
                          if (!_oilPulse.isAnimating) {
                            return const SizedBox.shrink();
                          }
                          return CustomPaint(
                            painter: _OilWaveTransitionPainter(
                              progress: _oilPulse.value,
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ],
              ),
            );

            final infoColumn = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF38BDF8).withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: const Color(0xFF38BDF8).withValues(alpha: 0.4),
                    ),
                  ),
                  child: const Text(
                    'BLENDER 3D STUDY STUDIO',
                    style: TextStyle(
                      color: Color(0xFF7DD3FC),
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.6,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Interactive 3D Routine & Curling',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Curling pages, diploma scroll, atom & oil transitions.',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.78),
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    InkWell(
                      onTap: _playOilWave,
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.24),
                          ),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.water_drop_rounded,
                              size: 14,
                              color: Color(0xFF7DD3FC),
                            ),
                            SizedBox(width: 5),
                            Text(
                              'Oil Transition',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            );

            if (compact) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  preview,
                  const SizedBox(height: 12),
                  infoColumn,
                ],
              );
            }
            return Row(
              children: [
                Expanded(flex: 5, child: infoColumn),
                const SizedBox(width: 14),
                Expanded(flex: 6, child: preview),
              ],
            );
          },
        ),
      ),
    );
  }
}
