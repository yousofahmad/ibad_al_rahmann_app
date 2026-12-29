import 'package:flutter/material.dart';

import '../../core/theme/app_tokens.dart';

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_qiblah/flutter_qiblah.dart';
import 'package:flutter_compass_v2/flutter_compass_v2.dart';
import 'package:ibad_al_rahmann/core/design/widgets/gold_card.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:vibration/vibration.dart';

import '../../core/helpers/alert_helper.dart';
import '../../core/helpers/cache_helper.dart';
import '../../core/theme/app_styles.dart';

import 'package:ibad_al_rahmann/core/theme/app_images.dart';

import 'custom_compass.dart';
import '../../services/app_logger.dart';

import 'package:ibad_al_rahmann/core/helpers/extensions/theme.dart';

class QiblahCompass extends StatefulWidget {
  const QiblahCompass({super.key});

  @override
  State<QiblahCompass> createState() => _QiblahCompassState();
}

class _QiblahCompassState extends State<QiblahCompass>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  // Instance variables (were incorrectly declared as globals outside the class,
  // causing a stale-reference crash when navigating back then re-entering).
  Animation<double>? animation;
  AnimationController? _animationController;
  double begin = 0.0;

  bool hasPermission = false;
  bool serviceEnabled = true;
  bool permissionPermanentlyDenied = false;
  bool _wasAligned = false;
  static const double _alignmentThreshold = 2.0;

  bool? _deviceSupport;

  // True only after a real compass event with a heading arrived
  // during the last probe — never assumed from permission/support.
  bool _sensorWorking = false;
  bool _probingSensor = false;
  bool _refreshing = false;
  int _streamGeneration = 0;
  Stream<QiblahDirection>? _qiblahStream;
  QiblahDirection? _lastDirection;
  String? _sensorMessage;

  // Accuracy (in degrees) from the raw compass sensor — null = unsupported
  double? _accuracy;
  StreamSubscription<CompassEvent>? _accuracySub;
  StreamSubscription<CompassEvent>? _qiblahCompassSub;
  StreamSubscription<CompassEvent>? _probeSub;
  int _refreshGeneration = 0;
  DateTime? _lastCompassEventAt;

  /// Probe the compass sensor itself: support flag AND a real event
  /// with a heading within 3s. Only then is it "working".
  Future<bool> _probeSensor() async {
    // A refresh tap supersedes any probe already running: cancel its
    // subscription so it cannot keep a stalled native listener alive.
    await _probeSub?.cancel();
    _probeSub = null;
    if (mounted) setState(() => _probingSensor = true);
    try {
      final support = await FlutterQiblah.androidDeviceSensorSupport().timeout(
        const Duration(seconds: 3),
        onTimeout: () => false,
      );
      if (!mounted) return false;
      setState(() => _deviceSupport = support);
      if (support != true) {
        setState(() {
          _sensorWorking = false;
          _sensorMessage = 'حساس البوصلة غير موجود أو غير مدعوم في هذا الجهاز.';
        });
        return false;
      }
      final events = FlutterCompass.events;
      if (events == null) {
        setState(() {
          _sensorWorking = false;
          _sensorMessage = 'حساس البوصلة لا يرسل أي قراءات.';
        });
        return false;
      }
      await _probeSub?.cancel();
      final completer = Completer<CompassEvent>();
      _probeSub = events.listen(
        (e) {
          if (e.heading != null && !completer.isCompleted) {
            completer.complete(e);
          }
        },
        onError: (Object e) {
          if (!completer.isCompleted) completer.completeError(e);
        },
      );
      final probeSub = _probeSub;
      final CompassEvent event;
      try {
        event = await completer.future.timeout(const Duration(seconds: 3));
      } finally {
        await probeSub?.cancel();
        if (identical(_probeSub, probeSub)) _probeSub = null;
      }
      if (!mounted) return false;
      setState(() {
        _sensorWorking = true;
        _sensorMessage = null;
        if (event.accuracy != null && event.accuracy! >= 0) {
          _accuracy = event.accuracy;
        }
      });
      return true;
    } on TimeoutException {
      if (mounted) {
        setState(() {
          _sensorWorking = false;
          _sensorMessage =
              'حساس البوصلة لا يستجيب. حرّك الجهاز بشكل ∞ ثم اضغط تحديث، وإن استمرت المشكلة فالحساس غير متاح.';
        });
      }
      return false;
    } catch (_) {
      if (mounted) {
        setState(() {
          _sensorWorking = false;
          _sensorMessage = 'تعذر قراءة حساس البوصلة.';
        });
      }
      return false;
    } finally {
      if (mounted) {
        setState(() => _probingSensor = false);
      } else {
        _probingSensor = false;
      }
    }
  }

  /// Own qiblah stream. flutter_qiblah's singleton closes its
  /// position stream after the first fix and is never recreated,
  /// so once it stalled the refresh button did nothing. Here every
  /// refresh builds a fresh stream: last-known/saved coordinates
  /// paint immediately, a fresh GPS fix (8s cap) then replaces them.
  Stream<QiblahDirection> _createQiblahStream() {
    late StreamController<QiblahDirection> controller;
    StreamSubscription<CompassEvent>? compassSub;
    double? offset;
    CompassEvent? lastEvent;
    void emit() {
      final event = lastEvent;
      final off = offset;
      if (event?.heading == null || off == null || controller.isClosed) {
        return;
      }
      final direction = QiblahDirection(
        event!.heading! + (360 - off),
        event.heading!,
        off,
      );
      _lastDirection = direction;
      controller.add(direction);
    }

    Future<void> resolvePosition() async {
      void use(double lat, double lng) {
        offset = _offsetFromNorth(lat, lng);
        emit();
      }

      try {
        final last = await Geolocator.getLastKnownPosition().timeout(
          const Duration(seconds: 2),
        );
        if (last != null) use(last.latitude, last.longitude);
      } catch (_) {}
      if (offset == null) {
        try {
          final lat =
              CacheHelper.prefs.getDouble('last_lat') ??
              CacheHelper.prefs.getDouble('latitude');
          final lng =
              CacheHelper.prefs.getDouble('last_lng') ??
              CacheHelper.prefs.getDouble('longitude');
          if (lat != null && lng != null) use(lat, lng);
        } catch (_) {}
      }
      try {
        final pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.medium,
            timeLimit: Duration(seconds: 8),
          ),
        );
        use(pos.latitude, pos.longitude);
      } catch (error) {
        if (offset == null && !controller.isClosed) {
          controller.addError(error);
        }
      }
    }

    controller = StreamController<QiblahDirection>(
      onListen: () {
        final events = FlutterCompass.events;
        if (events == null) {
          AppLogger.logEvent('Qibla', 'sensor_unavailable', {
            'reason': 'compass_event_stream_null',
          });
          controller.addError(StateError('compass unavailable'));
          return;
        }
        compassSub = events.listen(
          (event) {
            lastEvent = event;
            _lastCompassEventAt = DateTime.now();
            emit();
          },
          onError: (Object error, StackTrace stack) {
            AppLogger.logFailure('Qibla', 'sensor_stream_failed', error, stack);
            controller.addError(error, stack);
          },
        );
        _qiblahCompassSub = compassSub;
        unawaited(resolvePosition());
      },
      onCancel: () async {
        await compassSub?.cancel();
        if (identical(_qiblahCompassSub, compassSub)) {
          _qiblahCompassSub = null;
        }
      },
    );
    return controller.stream;
  }

  static double _offsetFromNorth(double lat, double lng) {
    const kaabaLat = 21.422487;
    const kaabaLng = 39.826206;
    double rad(double d) => d * math.pi / 180;
    final la = rad(lat);
    final lo = rad(lng);
    final deLa = rad(kaabaLat);
    final deLo = rad(kaabaLng);
    var deg =
        math.atan(
          math.sin(deLo - lo) /
              (math.cos(la) * math.tan(deLa) -
                  math.sin(la) * math.cos(deLo - lo)),
        ) *
        180 /
        math.pi;
    if (la > deLa) {
      if ((lo > deLo || lo < rad(-180) + deLo) && deg > 0 && deg <= 90) {
        deg += 180;
      } else if (lo <= deLo && lo >= rad(-180) + deLo && deg > -90 && deg < 0) {
        deg += 180;
      }
    }
    if (la < deLa) {
      if ((lo > deLo || lo < rad(-180) + deLo) && deg > 0 && deg < 90) {
        deg += 180;
      }
      if (lo <= deLo && lo >= rad(-180) + deLo && deg > -90 && deg <= 0) {
        deg += 180;
      }
    }
    return deg;
  }

  void _startAccuracySubscription() {
    _accuracySub = FlutterCompass.events?.listen((event) {
      if (!mounted) return;
      _lastCompassEventAt = DateTime.now();
      final acc = event.accuracy;
      final working = event.heading != null;
      final accChanged = acc != null && acc >= 0 && acc != _accuracy;
      if (working != _sensorWorking || accChanged) {
        AppLogger.logEvent('Qibla', 'sensor_state_changed', {
          'working': working,
          'accuracy': acc,
          'previousAccuracy': _accuracy,
          'lastCompassEventAt': _lastCompassEventAt?.toIso8601String(),
        });
      }
      if (!accChanged && working == _sensorWorking && _sensorMessage == null) {
        return;
      }
      setState(() {
        if (working) {
          _sensorWorking = true;
          _sensorMessage = null;
        }
        if (accChanged) _accuracy = acc;
      });
    });
  }

  /// FULL compass reset. FlutterCompass.events is one shared native
  /// EventChannel: while ANY Dart subscription lives (the accuracy
  /// listener never died), cancelling/recreating only the qiblah
  /// stream never unregisters the native sensor listener, so a
  /// stalled compass stayed stalled however often refresh was
  /// tapped. Cancel every compass subscription, wait for the
  /// platform onCancel to unregister the sensor, then resubscribe.
  Future<void> _resetCompassSensor(int generation) async {
    final subs = <StreamSubscription<CompassEvent>?>[
      _accuracySub,
      _qiblahCompassSub,
      _probeSub,
    ];
    _accuracySub = null;
    _qiblahCompassSub = null;
    _probeSub = null;
    for (final sub in subs) {
      try {
        await sub?.cancel();
      } catch (_) {}
    }
    // Let the EventChannel onCancel reach native and unregister the
    // sensor listener before the new listen re-registers it.
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (!mounted || generation != _refreshGeneration) return;
    _startAccuracySubscription();
    setState(() {
      _streamGeneration++;
      _qiblahStream = _createQiblahStream();
    });
    AppLogger.logEvent('Qibla', 'compass_sensor_reset', {
      'generation': generation,
    });
  }

  Future<void> _refreshStatus() async {
    // Every tap resets, even mid-refresh: a hung refresh must never
    // swallow the tap that is supposed to fix it.
    final generation = ++_refreshGeneration;
    AppLogger.logEvent('Qibla', 'refresh_tapped', {
      'generation': generation,
      'lastCompassEventAt': _lastCompassEventAt?.toIso8601String(),
    });
    if (mounted) {
      setState(() {
        _refreshing = true;
        _sensorWorking = false;
        _sensorMessage = null;
      });
    }
    try {
      // Sensor first, immediately — location checks must not delay
      // the compass coming back.
      await _resetCompassSensor(generation);
      if (!mounted || generation != _refreshGeneration) return;
      final service = await Geolocator.isLocationServiceEnabled().timeout(
        const Duration(seconds: 5),
        onTimeout: () => false,
      );
      final permission = await Geolocator.checkPermission().timeout(
        const Duration(seconds: 5),
        onTimeout: () => LocationPermission.denied,
      );
      if (!mounted || generation != _refreshGeneration) return;
      setState(() {
        serviceEnabled = service;
        hasPermission =
            permission == LocationPermission.whileInUse ||
            permission == LocationPermission.always;
        permissionPermanentlyDenied =
            permission == LocationPermission.deniedForever;
      });
      final working = await _probeSensor();
      AppLogger.logEvent('Qibla', 'refresh_finished', {
        'generation': generation,
        'sensorWorking': working,
        'lastCompassEventAt': _lastCompassEventAt?.toIso8601String(),
      });
    } on Exception catch (_) {
      if (!mounted || generation != _refreshGeneration) return;
      setState(() {
        serviceEnabled = false;
        hasPermission = false;
      });
    } finally {
      if (mounted && generation == _refreshGeneration) {
        setState(() => _refreshing = false);
      }
    }
  }

  Future<void> _requestPermission() async {
    if (!mounted) return;

    // Check current permission status using Geolocator
    LocationPermission permission = await Geolocator.checkPermission();

    // If already granted, just refresh
    if (permission == LocationPermission.whileInUse ||
        permission == LocationPermission.always) {
      await _refreshStatus();
      if (mounted) {
        AlertHelper.showSuccessAlert(context, message: 'تم منح صلاحية الموقع.');
      }
      return;
    }

    // If permanently denied, open settings
    if (permission == LocationPermission.deniedForever) {
      if (mounted) {
        await _openAppSettings();
      }
      return;
    }

    // Request permission using Geolocator (more reliable)
    permission = await Geolocator.requestPermission();
    AppLogger.logEvent('Permissions', 'permission_request_result', {
      'permission': 'location',
      'status': permission.name,
      'source': 'qibla',
    });
    await _refreshStatus();

    if (!mounted) return;

    if (permission == LocationPermission.whileInUse ||
        permission == LocationPermission.always) {
      AlertHelper.showSuccessAlert(context, message: 'تم منح صلاحية الموقع.');
    } else if (permission == LocationPermission.deniedForever) {
      setState(() {
        permissionPermanentlyDenied = true;
      });
      AlertHelper.showWarningAlert(
        context,
        message: 'الرجاء تفعيل صلاحية الموقع من الإعدادات.',
      );
    } else if (permission == LocationPermission.denied) {
      // Permission was denied but not permanently
      AlertHelper.showWarningAlert(
        context,
        message: 'تم رفض صلاحية الموقع. لن تعمل ميزة تحديد القبلة.',
      );
    }
  }

  Future<void> _openLocationSettings() async {
    final opened = await Geolocator.openLocationSettings();
    if (!opened) return;
    await _refreshStatus();
  }

  Future<void> _openAppSettings() async {
    final opened = await openAppSettings();
    if (!opened) return;
    await _refreshStatus();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initializePermissions();
    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    );
    animation = Tween(begin: 0.0, end: 0.0).animate(_animationController!);

    _startAccuracySubscription();
  }

  Future<void> _initializePermissions() async {
    _qiblahStream = _createQiblahStream();
    final support = await FlutterQiblah.androidDeviceSensorSupport().timeout(
      const Duration(seconds: 3),
      onTimeout: () => false,
    );
    if (mounted) setState(() => _deviceSupport = support);

    await _refreshStatus();
    // Auto-request permission if not granted and not permanently denied
    if (hasPermission == false &&
        permissionPermanentlyDenied == false &&
        serviceEnabled == true &&
        _deviceSupport == true) {
      await Future.delayed(const Duration(milliseconds: 300));
      if (mounted) {
        await _requestPermission();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _animationController?.dispose();
    _accuracySub?.cancel();
    _qiblahCompassSub?.cancel();
    _probeSub?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshStatus();
    }
    super.didChangeAppLifecycleState(state);
  }

  @override
  Widget build(BuildContext context) {
    return Builder(
      builder: (context) {
        if (_deviceSupport == false) {
          return _PermissionPanel(
            icon: Icons.dangerous,
            title: 'الجهاز غير مدعوم',
            message:
                _sensorMessage ??
                'هذا الجهاز لا يحتوي على مستشعرات البوصلة المطلوبة.',
            primaryLabel: (_refreshing || _probingSensor)
                ? 'جارٍ الفحص…'
                : 'تحديث',
            onPrimaryPressed: _refreshStatus,
          );
        }

        if (!serviceEnabled) {
          return _PermissionPanel(
            icon: Icons.location_disabled,
            title: 'خدمة الموقع متوقفة',
            message:
                'فعّل خدمة الموقع من شريط الإشعارات أو الإعدادات لتحديد اتجاه القبلة.',
            primaryLabel: 'فتح إعدادات الموقع',
            onPrimaryPressed: _openLocationSettings,
            secondaryLabel: 'تحديث الحالة',
            onSecondaryPressed: _refreshStatus,
          );
        }

        if (!hasPermission && permissionPermanentlyDenied) {
          return _PermissionPanel(
            icon: Icons.lock,
            title: 'الصلاحية مرفوضة دائمًا',
            message:
                'لا يمكن للتطبيق العمل دون صلاحية الموقع. افتح الإعدادات ومنح الإذن.',
            primaryLabel: 'فتح إعدادات التطبيق',
            onPrimaryPressed: _openAppSettings,
            secondaryLabel: 'تحديث الحالة',
            onSecondaryPressed: _refreshStatus,
          );
        }

        if (!hasPermission) {
          return _PermissionPanel(
            icon: Icons.location_on,
            title: 'مطلوب صلاحية الموقع',
            message:
                'نستخدم موقعك لحساب اتجاه القبلة. الرجاء منح الإذن للمتابعة.',
            primaryLabel: 'منح الإذن',
            onPrimaryPressed: _requestPermission,
            secondaryLabel: 'متابعة بدون موقع',
            onSecondaryPressed: () => setState(() => hasPermission = true),
          );
        }

        return SafeArea(
          child: StreamBuilder<QiblahDirection>(
            key: ValueKey(_streamGeneration),
            stream: _qiblahStream ??= _createQiblahStream(),
            initialData: _lastDirection,
            builder: (context, snapshot) {
              if (snapshot.hasError || snapshot.data == null) {
                final waiting =
                    !snapshot.hasError &&
                    snapshot.connectionState == ConnectionState.waiting;
                return _PermissionPanel(
                  icon: Icons.explore_off,
                  title: waiting ? 'جارٍ تحديد الاتجاه…' : 'تعذر تحديد الاتجاه',
                  message: waiting
                      ? 'بنحدد موقعك ونقرأ حساس البوصلة، لحظات.'
                      : (_sensorMessage ??
                            'حساس البوصلة لا يرسل قراءات الآن. حرّك الجهاز بشكل ∞ ثم اضغط تحديث.'),
                  primaryLabel: (_refreshing || _probingSensor)
                      ? 'جارٍ الفحص…'
                      : 'تحديث',
                  onPrimaryPressed: _refreshStatus,
                );
              }

              final qiblahDirection = snapshot.data;
              final qiblahAngle = qiblahDirection!.qiblah; // 0-360

              // Align Logic
              double normalizedAngle = qiblahAngle.abs() % 360;
              if (normalizedAngle > 180) {
                normalizedAngle = 360 - normalizedAngle;
              }
              final isAligned = normalizedAngle <= _alignmentThreshold;

              // Vibrate (Side Effect in Builder - handled carefully with postFrame)
              WidgetsBinding.instance.addPostFrameCallback((_) async {
                if (isAligned && !_wasAligned) {
                  if (await Vibration.hasVibrator()) {
                    Vibration.vibrate(duration: 220, amplitude: 110);
                  }
                  if (mounted) setState(() => _wasAligned = true);
                } else if (!isAligned && _wasAligned) {
                  if (mounted) setState(() => _wasAligned = false);
                }
              });

              if (_animationController != null) {
                animation = Tween(
                  begin: begin,
                  end: -qiblahAngle, // Counter-rotate compass
                ).animate(_animationController!);
                begin = -qiblahAngle;
                _animationController!.forward(from: 0);
              }

              return Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Expanded(
                    child: Center(
                      child: Stack(
                        alignment: Alignment.center,
                        clipBehavior: Clip.none,
                        children: [
                          CustomPaint(
                            size: MediaQuery.of(context).size * 0.8,
                            painter: CompassCustomPainter(
                              angle: animation?.value ?? 0,
                              dark:
                                  Theme.of(context).brightness ==
                                  Brightness.dark,
                            ),
                            child: SizedBox(
                              width: 300.w,
                              height: 300.w,
                              child: Center(
                                child: Image.asset(
                                  AppImages.imagesKaaba,
                                  width: 50.w,
                                  height: 50.w,
                                ),
                              ),
                            ),
                          ),

                          // The Needle / Indicator
                          Positioned(
                            top: -40.h,
                            child: Icon(
                              Icons.expand_less_rounded,
                              color: isAligned
                                  ? (Theme.of(context).brightness ==
                                            Brightness.dark
                                        ? AppTokens.goldLight
                                        : AppTokens.goldOnLight)
                                  : (Theme.of(context).brightness ==
                                            Brightness.dark
                                        ? MetallicGold.border
                                        : AppTokens.goldOnLight),
                              size: 50.sp,
                              shadows: isAligned
                                  ? [
                                      const BoxShadow(
                                        color: MetallicGold.glow,
                                        blurRadius: 20,
                                        spreadRadius: 5,
                                      ),
                                    ]
                                  : [],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  // ── Accuracy Indicator ──────────────────────────────────
                  _buildAccuracyBadge(),
                  SizedBox(height: 8.h),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16.w),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          _sensorWorking ? Icons.sensors : Icons.sensors_off,
                          size: 16.sp,
                          color: _sensorWorking
                              ? context.goldText
                              : context.redText,
                        ),
                        SizedBox(width: 6.w),
                        Flexible(
                          child: Text(
                            _probingSensor
                                ? 'جارٍ فحص حساس البوصلة…'
                                : _sensorWorking
                                ? 'حساس البوصلة يعمل'
                                : (_sensorMessage ??
                                      'حساس البوصلة لا يرسل قراءات'),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 12.sp,
                              fontWeight: FontWeight.bold,
                              color:
                                  Theme.of(context).brightness ==
                                      Brightness.dark
                                  ? AppTokens.goldSoft
                                  : AppTokens.goldOnLight,
                            ),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.refresh),
                          tooltip: 'تحديث وفحص الحساس',
                          // Always tappable: tapping during a hung
                          // refresh force-resets the sensor again.
                          onPressed: _refreshStatus,
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: 8.h),
                ],
              );
            },
          ),
        );
      },
    );
  }
}

// ── Accuracy Badge ──────────────────────────────────────────────────────────
extension _AccuracyBadge on _QiblahCompassState {
  /// _accuracy is the sensor's estimated heading error in degrees.
  /// Android returns: 0-15 = high, 15-30 = medium, >30 = low / needs calibration.
  /// null / -1 = unavailable.
  Widget _buildAccuracyBadge() {
    final acc = _accuracy;
    final dark = Theme.of(context).brightness == Brightness.dark;

    final Color color;
    final String label;
    final IconData icon;
    final bool needsCalibration;

    if (acc == null) {
      color = MetallicGold.border;
      label = 'دقة البوصلة: غير متاحة';
      icon = Icons.help_outline;
      needsCalibration = false;
    } else if (acc <= 15) {
      color = AppTokens.goldBright; // metallic gold: strong
      label = 'دقة البوصلة: قوية';
      icon = Icons.gps_fixed;
      needsCalibration = false;
    } else if (acc <= 30) {
      color = AppTokens.goldFrame; // deeper gold: medium
      label = 'دقة البوصلة: معتدلة';
      icon = Icons.gps_not_fixed;
      needsCalibration = true;
    } else {
      color = AppTokens.redSoft; // red
      label = 'دقة البوصلة: ضعيفة — تحتاج معايرة';
      icon = Icons.gps_off;
      needsCalibration = true;
    }

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 16.w),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Accuracy chip
          AnimatedContainer(
            duration: const Duration(milliseconds: 400),
            padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 8.h),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(30.r),
              border: Border.all(
                color: color.withValues(alpha: 0.5),
                width: 1.2,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  color: dark ? color : AppTokens.goldOnLight,
                  size: 16.sp,
                ),
                SizedBox(width: 6.w),
                Text(
                  label,
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 12.sp,
                    color: dark ? color : AppTokens.goldOnLight,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
          // Calibration hint
          if (needsCalibration) ...[
            SizedBox(height: 8.h),
            Container(
              padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 8.h),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.07),
                borderRadius: BorderRadius.circular(12.r),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '∞',
                    style: TextStyle(
                      fontSize: 20.sp,
                      color: dark ? color : AppTokens.goldOnLight,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  SizedBox(width: 8.w),
                  Flexible(
                    child: Text(
                      'حرّك جهازك بشكل ∞ (لا نهاية) في الهواء لمعايرة البوصلة',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 11.sp,
                        color: dark ? color : AppTokens.goldOnLight,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PermissionPanel extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final String primaryLabel;
  final VoidCallback onPrimaryPressed;
  final String? secondaryLabel;
  final VoidCallback? onSecondaryPressed;

  const _PermissionPanel({
    required this.icon,
    required this.title,
    required this.message,
    required this.primaryLabel,
    required this.onPrimaryPressed,
    this.secondaryLabel,
    this.onSecondaryPressed,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return SingleChildScrollView(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: MediaQuery.of(context).size.height * 0.4,
        ),
        child: Center(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 24.w, vertical: 20.h),
            child: GoldCard(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 24.h),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      icon,
                      size: 64,
                      color: dark
                          ? MetallicGold.brightGold
                          : AppTokens.goldOnLight,
                    ),
                    SizedBox(height: 16.h),
                    Text(
                      title,
                      style: AppStyles.style22u.copyWith(
                        color: dark ? MetallicGold.cream : AppTokens.warmBlack,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    SizedBox(height: 8.h),
                    Text(
                      message,
                      style: AppStyles.style16.copyWith(
                        color: dark
                            ? AppTokens.goldSoft
                            : AppTokens.goldOnLight,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    SizedBox(height: 20.h),
                    SizedBox(
                      width: double.infinity,
                      child: MetallicButton(
                        onPressed: onPrimaryPressed,
                        child: Text(primaryLabel, style: AppStyles.style16),
                      ),
                    ),
                    if (secondaryLabel != null &&
                        onSecondaryPressed != null) ...[
                      SizedBox(height: 10.h),
                      SizedBox(
                        width: double.infinity,
                        child: MetallicOutlinedButton(
                          onPressed: onSecondaryPressed,
                          child: Text(
                            secondaryLabel!,
                            style: AppStyles.style16,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
