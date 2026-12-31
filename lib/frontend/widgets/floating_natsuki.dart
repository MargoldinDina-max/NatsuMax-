import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Маленькая Нацуки, которую можно перетаскивать поверх интерфейса.
class FloatingNatsuki {
  static const _key = 'natsumax_floating_natsuki_enabled';
  static final ValueNotifier<bool> enabled = ValueNotifier<bool>(true);

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    enabled.value = prefs.getBool(_key) ?? true;
  }

  static Future<void> setEnabled(bool value) async {
    enabled.value = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_key, value);
  }
}

class FloatingNatsukiLayer extends StatefulWidget {
  const FloatingNatsukiLayer({super.key});

  @override
  State<FloatingNatsukiLayer> createState() => _FloatingNatsukiLayerState();
}

class _FloatingNatsukiLayerState extends State<FloatingNatsukiLayer>
    with SingleTickerProviderStateMixin {
  static const _size = Size(82, 98);
  Offset _position = Offset.zero;
  bool _positionReady = false;
  bool _angry = false;
  bool _jumping = false;
  Timer? _jumpTimer;
  Timer? _moodTimer;
  late final AnimationController _bounce = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
    lowerBound: 0,
    upperBound: 1,
  );

  @override
  void initState() {
    super.initState();
    _jumpTimer = Timer.periodic(const Duration(seconds: 6), (_) => _jump());
  }

  void _jump() {
    if (!mounted || _angry) return;
    setState(() => _jumping = true);
    _bounce.forward(from: 0);
    Future<void>.delayed(const Duration(milliseconds: 650), () {
      if (mounted) setState(() => _jumping = false);
    });
  }

  void _tap() {
    _moodTimer?.cancel();
    setState(() => _angry = true);
    _moodTimer = Timer(const Duration(milliseconds: 1100), () {
      if (mounted) setState(() => _angry = false);
    });
  }

  Offset _clamp(Offset value, Size bounds) {
    return Offset(
      value.dx.clamp(0.0, math.max(0.0, bounds.width - _size.width)).toDouble(),
      value.dy.clamp(0.0, math.max(0.0, bounds.height - _size.height)).toDouble(),
    );
  }

  @override
  void dispose() {
    _jumpTimer?.cancel();
    _moodTimer?.cancel();
    _bounce.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: FloatingNatsuki.enabled,
      builder: (context, enabled, _) {
        if (!enabled) return const SizedBox.shrink();
        return Positioned.fill(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final bounds = Size(constraints.maxWidth, constraints.maxHeight);
              if (!_positionReady && bounds.width > 0 && bounds.height > 0) {
                _position = _clamp(
                  Offset(bounds.width - _size.width - 12,
                      bounds.height - _size.height - 112),
                  bounds,
                );
                _positionReady = true;
              } else {
                _position = _clamp(_position, bounds);
              }
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: _position.dx,
                    top: _position.dy,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _tap,
                      onPanUpdate: (details) {
                        setState(() {
                          _position = _clamp(
                            _position + details.delta,
                            bounds,
                          );
                        });
                      },
                      child: AnimatedBuilder(
                        animation: _bounce,
                        builder: (context, child) {
                          final lift = _jumping
                              ? math.sin(_bounce.value * math.pi) * 17
                              : 0.0;
                          return Transform.translate(
                            offset: Offset(0, -lift),
                            child: child,
                          );
                        },
                        child: SizedBox(
                          width: _size.width,
                          height: _size.height,
                          child: Stack(
                            alignment: Alignment.center,
                            clipBehavior: Clip.none,
                            children: [
                              Image.asset(
                                'assets/natsuki_idle.png',
                                width: _size.width,
                                height: _size.height,
                                fit: BoxFit.contain,
                                filterQuality: FilterQuality.medium,
                              ),
                              if (_angry)
                                const Positioned(
                                  right: 0,
                                  top: 2,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: Color(0xFFFFE3EF),
                                      shape: BoxShape.circle,
                                      boxShadow: [
                                        BoxShadow(
                                          color: Color(0x55E91E63),
                                          blurRadius: 10,
                                        ),
                                      ],
                                    ),
                                    child: Padding(
                                      padding: EdgeInsets.all(5),
                                      child: Icon(
                                        Icons.priority_high_rounded,
                                        color: Color(0xFFE91E63),
                                        size: 18,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }
}
