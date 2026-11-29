import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:pocketbase/pocketbase.dart';
import 'package:record/record.dart';

import 'attachment_io.dart'
    if (dart.library.js_interop) 'attachment_web.dart'
    as attachments;
import 'two_controller.dart';
import 'two_motion.dart';
import 'two_ai_pages.dart' show composerActionStyle, composerVisualHeight;
import 'two_phone_chrome.dart' show ComposerGlass;

String voiceDurationLabel(Duration duration) {
  final seconds = duration.inSeconds;
  final minutes = seconds ~/ 60;
  return '${minutes.toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';
}

class VoiceRecordButton extends StatefulWidget {
  const VoiceRecordButton({
    super.key,
    required this.owner,
    required this.space,
    required this.active,
    required this.onRecorded,
    this.compact = false,
    this.floating = false,
    this.beforeRecord,
    this.controlsKey,
  });

  final String owner;
  final String space;
  final bool active;
  final bool compact;
  final bool floating;
  final Future<void> Function(Map<String, dynamic> file) onRecorded;
  final FutureOr<void> Function()? beforeRecord;
  final GlobalKey? controlsKey;

  @override
  State<VoiceRecordButton> createState() => _VoiceRecordButtonState();
}

class _VoiceRecordButtonState extends State<VoiceRecordButton>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  AudioRecorder? _recorder;
  StreamSubscription<RecordState>? _state;
  Timer? _timer;
  final _clock = Stopwatch();
  final _waveform = <double>[];
  final _live = <double>[];
  OverlayEntry? _overlay;
  final _surfaceKey = GlobalKey();
  late final AnimationController _motion;
  bool _preparing = false;
  bool _recording = false;
  bool _finishing = false;
  bool _sampling = false;
  bool _permissionKnown = false;
  bool _awake = false;
  bool _held = false;
  Offset? _origin;
  int _session = 0;
  int? _pointer;
  String? _path;

  bool get _enabled =>
      widget.active && widget.owner.isNotEmpty && widget.space.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _motion = AnimationController(vsync: this);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didUpdateWidget(VoiceRecordButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.active ||
        oldWidget.owner != widget.owner ||
        oldWidget.space != widget.space) {
      unawaited(_cancel());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && (_recording || _preparing)) {
      unawaited(_cancel(interrupted: true));
    }
  }

  void _toast(String text, {bool error = false}) {
    if (mounted) TwoMotion.toast(context, text, error: error);
  }

  void _redraw() {
    if (mounted) setState(() {});
    _overlay?.markNeedsBuild();
  }

  Future<void> _begin() async {
    if (!_enabled || _preparing || _recording || _finishing) return;
    final session = ++_session;
    _preparing = true;
    _redraw();
    final recorder = _recorder ??= AudioRecorder();
    try {
      if (!_permissionKnown) {
        final granted = kIsWeb
            ? await attachments.voicePermission()
            : await recorder.hasPermission(request: false);
        if (!granted) {
          final allowed = kIsWeb
              ? await attachments.voicePermission(request: true)
              : await recorder.hasPermission();
          _permissionKnown = allowed;
          if (mounted && session == _session) {
            _toast(allowed ? '已允许麦克风，请重新按住说话' : '请允许麦克风权限后重试', error: !allowed);
          }
          return;
        }
        _permissionKnown = true;
      }
      if (!mounted || session != _session || !_held || !_enabled) return;
      await widget.beforeRecord?.call();
      FocusManager.instance.primaryFocus?.unfocus();
      final ios = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
      final aac =
          !ios && attachments.voiceAacContainerSupported() &&
          await recorder.isEncoderSupported(AudioEncoder.aacLc);
      if (!aac && !kIsWeb && !ios) throw StateError('AAC unavailable');
      final extension = aac ? 'm4a' : 'wav';
      final id = newRequestId();
      final path = await attachments.voiceRecordingPath(id, extension);
      _path = path;
      if (!mounted || session != _session || !_held || !_enabled) {
        await attachments.discardVoiceRecording(path);
        _path = null;
        return;
      }
      _state ??= recorder.onStateChanged().listen((state) {
        if (_recording && state != RecordState.record) {
          unawaited(_cancel(interrupted: true));
        }
      }, onError: (Object _) => unawaited(_cancel(interrupted: true)));
      await recorder.start(
        RecordConfig(
          encoder: aac ? AudioEncoder.aacLc : AudioEncoder.wav,
          sampleRate: 16000,
          bitRate: 64000,
          numChannels: 1,
          audioInterruption: AudioInterruptionMode.pause,
        ),
        path: path,
      );
      if (!mounted || session != _session || !_held || !_enabled) {
        await recorder.cancel();
        _path = null;
        return;
      }
      _path = path;
      _waveform.clear();
      _live.clear();
      _clock
        ..reset()
        ..start();
      _recording = true;
      _awake = true;
      await attachments.setVoiceAwake(true);
      if (!mounted || session != _session || !_recording) return;
      _showOverlay();
      _timer = Timer.periodic(const Duration(milliseconds: 100), (_) async {
        _overlay?.markNeedsBuild();
        if (_sampling || !_recording) return;
        _sampling = true;
        try {
          final value = (await recorder.getAmplitude()).current;
          if (!_recording || session != _session) return;
          final amplitude = value.isFinite
              ? math.pow(10, value / 40).toDouble().clamp(0.0, 1.0)
              : 0.0;
          _live.add(amplitude);
          if (_live.length > 32) _live.removeAt(0);
          if (_waveform.length == 64) {
            final compact = <double>[
              for (var i = 0; i < 64; i += 2)
                (_waveform[i] + _waveform[i + 1]) / 2,
            ];
            _waveform
              ..clear()
              ..addAll(compact);
          }
          _waveform.add(amplitude);
          _overlay?.markNeedsBuild();
        } catch (_) {
          unawaited(_cancel(interrupted: true));
        } finally {
          _sampling = false;
        }
      });
    } catch (_) {
      _recording = false;
      _clock.stop();
      try {
        await recorder.cancel();
      } catch (_) {}
      await _releaseAwake();
      if (_overlay != null) await _hideOverlay();
      if (mounted && session == _session) _toast('无法开始录音，请检查麦克风', error: true);
      final path = _path;
      _path = null;
      if (path != null) await attachments.discardVoiceRecording(path);
    } finally {
      _preparing = false;
      _redraw();
    }
  }

  Future<void> _finish() async {
    _held = false;
    _pointer = null;
    if (!_recording || _finishing) {
      if (_preparing && _permissionKnown && !_finishing) {
        _toast('录音时长过短', error: true);
      }
      _redraw();
      return;
    }
    _recording = false;
    _finishing = true;
    _redraw();
    _timer?.cancel();
    _clock.stop();
    final elapsed = _clock.elapsed;
    final session = _session;
    final original = _path;
    _path = null;
    String? result;
    Map<String, dynamic>? staged;
    try {
      result = await _recorder!.stop();
      await _releaseAwake();
      await _hideOverlay();
      if (!mounted || session != _session || !_enabled) {
        if (result != null) await attachments.discardVoiceRecording(result);
        return;
      }
      if (elapsed < const Duration(seconds: 1)) {
        if (result != null) await attachments.discardVoiceRecording(result);
        _toast('录音时长过短', error: true);
        return;
      }
      if (result == null) throw StateError('Recording unavailable');
      final extension = original?.endsWith('.wav') == true ? 'wav' : 'm4a';
      final id = newRequestId();
      staged = await attachments.stageVoiceRecording(id, result, extension);
      staged['voice_duration_ms'] = elapsed.inMilliseconds;
      staged['voice_waveform'] = jsonEncode(
        _waveform.isEmpty ? <double>[0] : _waveform,
      );
      if (!mounted || session != _session || !_enabled) {
        await attachments.removeAttachment(staged);
        return;
      }
      await widget.onRecorded(staged);
    } catch (_) {
      if (staged != null) {
        await attachments.removeAttachment(staged);
      } else if (result != null) {
        await attachments.discardVoiceRecording(result);
      } else if (original != null) {
        await attachments.discardVoiceRecording(original);
      }
      _toast('语音未能加入待发，请重试', error: true);
    } finally {
      await _releaseAwake();
      if (_overlay != null) await _hideOverlay();
      _finishing = false;
      _redraw();
    }
  }

  Future<void> _cancel({bool interrupted = false}) async {
    final wasRecording = _recording;
    _held = false;
    _pointer = null;
    _session++;
    _recording = false;
    _redraw();
    _clock.stop();
    _timer?.cancel();
    final hiding = _hideOverlay();
    final path = _path;
    _path = null;
    try {
      if (wasRecording) await _recorder?.cancel();
      if (path != null) await attachments.discardVoiceRecording(path);
    } catch (_) {
      // The platform may already have removed an interrupted recording.
    } finally {
      await _releaseAwake();
      if (mounted) {
        await hiding;
        _redraw();
        if (interrupted && wasRecording) _toast('录音已中断，未发送');
      }
    }
  }

  Future<void> _releaseAwake() async {
    if (!_awake) return;
    _awake = false;
    await attachments.setVoiceAwake(false);
  }

  void _showOverlay() {
    final overlay = Overlay.of(context, rootOverlay: true);
    final reduce = MediaQuery.disableAnimationsOf(context);
    _motion.duration = Duration(milliseconds: reduce ? 80 : 180);
    _motion.reverseDuration = Duration(milliseconds: reduce ? 80 : 140);
    if (_overlay != null) {
      _overlay!.markNeedsBuild();
      _motion.forward();
      return;
    }
    _motion.value = 0;
    _overlay = OverlayEntry(
      builder: (_) {
        final overlayBox = overlay.context.findRenderObject()! as RenderBox;
        final screen = overlayBox.size;
        final watch = widget.compact;
        Rect bounds(GlobalKey key) {
          final box = key.currentContext!.findRenderObject()! as RenderBox;
          return MatrixUtils.transformRect(
            box.getTransformTo(overlayBox),
            Offset.zero & box.size,
          );
        }

        final button = bounds(_surfaceKey);
        final controls = widget.controlsKey?.currentContext == null
            ? button
            : bounds(widget.controlsKey!);
        final labelStyle = Theme.of(context).textTheme.labelLarge!;
        final label = TextPainter(
          text: TextSpan(
            text: voiceDurationLabel(_clock.elapsed),
            style: labelStyle,
          ),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        final padding = watch ? 8.0 : 16.0;
        final height = (watch ? 24 : 40) + 8 + label.height + padding * 2;
        label.dispose();
        final width = watch ? screen.width * .64 : 200.0;
        final top = math.max(
          8.0,
          math.min(
            (screen.height - height) / 2,
            watch ? controls.top - 8 - height : screen.height,
          ),
        );
        final bubble = FadeTransition(
          key: const ValueKey('voice-recording-fade'),
          opacity: _motion.drive(CurveTween(curve: TwoMotion.fade)),
          child: ScaleTransition(
            key: const ValueKey('voice-recording-scale'),
            scale: _motion.drive(
              Tween(
                begin: reduce ? 1.0 : .96,
                end: 1.0,
              ).chain(CurveTween(curve: TwoMotion.curve)),
            ),
            child: Material(
              key: const ValueKey('voice-recording-bubble'),
              color: Theme.of(context).colorScheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(20),
              child: SizedBox(
                width: width,
                child: Padding(
                  padding: EdgeInsets.all(padding),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        height: watch ? 24 : 40,
                        width: double.infinity,
                        child: CustomPaint(
                          painter: VoiceWaveformPainter(
                            List.of(_live),
                            Theme.of(context).colorScheme.primary,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          voiceDurationLabel(_clock.elapsed),
                          maxLines: 1,
                          textAlign: TextAlign.center,
                          style: labelStyle,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        return IgnorePointer(
          child: Stack(
            children: [
              Positioned.fill(
                child: FadeTransition(
                  opacity: _motion.drive(CurveTween(curve: TwoMotion.fade)),
                  child: CustomPaint(
                    key: const ValueKey('voice-recording-scrim'),
                    painter: VoiceRecordingScrimPainter(button),
                  ),
                ),
              ),
              Positioned(
                left: (screen.width - width) / 2,
                top: top,
                child: bubble,
              ),
            ],
          ),
        );
      },
    );
    final entry = _overlay!;
    overlay.insert(entry);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _overlay == entry && _recording) _motion.forward();
    });
  }

  Future<void> _hideOverlay() async {
    final overlay = _overlay;
    if (overlay == null) return;
    try {
      await _motion.reverse().orCancel;
    } on TickerCanceled {
      return;
    }
    if (_overlay == overlay) {
      overlay.remove();
      overlay.dispose();
      _overlay = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final style = composerActionStyle(
      context,
      compact: widget.compact,
      floating: widget.floating,
    );
    final states = <WidgetState>{
      if (!_enabled) WidgetState.disabled,
      if (_enabled && (_held || _recording)) WidgetState.pressed,
    };
    final height = composerVisualHeight(context, compact: widget.compact);
    Widget surface = AnimatedContainer(
      key: _surfaceKey,
      duration: style.animationDuration!,
      curve: TwoMotion.curve,
      width: height,
      height: height,
      alignment: Alignment.center,
      decoration: ShapeDecoration(
        color: style.backgroundColor!.resolve(states),
        shape: StadiumBorder(side: style.side!.resolve(states)!),
      ),
      child: AnimatedSwitcher(
        duration: style.animationDuration!,
        child: _preparing
            ? SizedBox.square(
                key: ValueKey(('preparing-voice', _session)),
                dimension: 16,
                child: const CircularProgressIndicator(strokeWidth: 2),
              )
            : Icon(
                key: ValueKey((_session, _recording)),
                _recording ? Icons.mic_rounded : Icons.mic_none_rounded,
                size: 20,
                color: style.foregroundColor!.resolve(states),
              ),
      ),
    );
    if (widget.floating) {
      surface = ComposerGlass(emphasized: _held || _recording, child: surface);
    }
    return Tooltip(
      message: '按住说话',
      triggerMode: TooltipTriggerMode.manual,
      child: Semantics(
        button: true,
        label: '按住说话，松开发送',
        enabled: _enabled && !_finishing,
        child: Listener(
          onPointerDown: (event) {
            if (!_enabled || _pointer != null || _finishing) return;
            _pointer = event.pointer;
            _origin = event.position;
            _held = true;
            unawaited(_begin());
          },
          onPointerMove: (event) {
            if (event.pointer == _pointer &&
                _origin != null &&
                (event.position - _origin!).distance > 40) {
              unawaited(_cancel());
            }
          },
          onPointerUp: (event) {
            if (event.pointer == _pointer) unawaited(_finish());
          },
          onPointerCancel: (event) {
            if (event.pointer == _pointer) unawaited(_cancel());
          },
          child: PressMotion(
            enabled: _enabled && !_finishing,
            child: SizedBox.square(
              dimension: height < 48 ? 48 : height,
              child: Center(child: surface),
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _session++;
    _held = false;
    _recording = false;
    _timer?.cancel();
    _state?.cancel();
    _overlay?.remove();
    _overlay?.dispose();
    _overlay = null;
    _motion.dispose();
    final recorder = _recorder;
    if (recorder != null) {
      unawaited(
        recorder
            .cancel()
            .catchError((Object _) {})
            .whenComplete(recorder.dispose),
      );
    }
    unawaited(_releaseAwake());
    super.dispose();
  }
}

class VoiceRecordingScrimPainter extends CustomPainter {
  VoiceRecordingScrimPainter(this.buttonRect);
  final Rect buttonRect;

  Path path(Size size) => Path()
    ..fillType = PathFillType.evenOdd
    ..addRect(Offset.zero & size)
    ..addOval(buttonRect);

  @override
  void paint(Canvas canvas, Size size) =>
      canvas.drawPath(path(size), Paint()..color = Colors.black54);

  @override
  bool shouldRepaint(VoiceRecordingScrimPainter oldDelegate) =>
      oldDelegate.buttonRect != buttonRect;
}

class VoicePlaybackController extends ChangeNotifier
    with WidgetsBindingObserver {
  VoicePlaybackController(this.model) {
    model.addListener(_changed);
    WidgetsBinding.instance.addObserver(this);
  }

  final TwoController model;
  AudioPlayer? _player;
  StreamSubscription<PlayerState>? _state;
  StreamSubscription<Duration>? _position;
  String id = '';
  bool loading = false;
  bool playing = false;
  Duration position = Duration.zero;
  String? _source;
  String _owner = '';
  String _space = '';
  int _request = 0;
  bool _closed = false;

  void _notify() {
    if (!_closed) notifyListeners();
  }

  void _changed() {
    if (id.isEmpty) return;
    final row = model.messages.where((row) => row.id == id).firstOrNull;
    if (_owner != model.userId ||
        _space != model.space ||
        row == null ||
        row.get<bool>('recalled') ||
        row.get<bool>('hidden') ||
        row.get<bool>('attachment_expired')) {
      unawaited(stop());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) unawaited(stop());
  }

  Future<void> toggle(RecordModel row) async {
    if (_closed) return;
    if (id == row.id && !loading && _player != null) {
      if (_player!.playing) {
        await _player!.pause();
      } else {
        unawaited(
          _player!.play().catchError((Object _) {
            model.report('语音播放失败，请重试', error: true);
            unawaited(stop());
          }),
        );
      }
      return;
    }
    await stop();
    final request = ++_request;
    _owner = model.userId;
    _space = model.space;
    if (_owner.isEmpty ||
        _space.isEmpty ||
        row.get<bool>('recalled') ||
        row.get<bool>('attachment_expired')) {
      return;
    }
    id = row.id;
    loading = true;
    _notify();
    String? source;
    try {
      final token = await model.api.files.getToken();
      final url = model.api.files.getURL(
        row,
        row.get<String>('attachment'),
        token: token,
      );
      final extension = row.get<String>('attachment_name').endsWith('.wav')
          ? 'wav'
          : 'm4a';
      if (_closed ||
          request != _request ||
          _owner != model.userId ||
          _space != model.space) {
        return;
      }
      source = await attachments.voicePlaybackSource(
        url,
        _owner,
        _space,
        '${row.id}-$request',
        extension,
      );
      if (_closed ||
          request != _request ||
          _owner != model.userId ||
          _space != model.space) {
        await attachments.releaseVoicePlayback(source);
        return;
      }
      _source = source;
      final player = _player ??= AudioPlayer();
      _state ??= player.playerStateStream.listen((value) {
        if (_closed) return;
        playing = value.playing;
        if (value.processingState == ProcessingState.completed) {
          unawaited(stop());
        } else {
          _notify();
        }
      });
      _position ??= player.positionStream.listen((value) {
        position = value;
        _notify();
      });
      if (kIsWeb) {
        await player.setUrl(source);
      } else {
        await player.setFilePath(source);
      }
      if (_closed || request != _request) return;
      loading = false;
      _notify();
      unawaited(
        player.play().catchError((Object _) {
          if (!_closed && request == _request) {
            model.report('语音播放失败，请重试', error: true);
            unawaited(stop());
          }
        }),
      );
    } catch (_) {
      if (!_closed && request == _request) {
        model.report('语音无法播放，请重试', error: true);
        await stop();
      } else if (source != null && source != _source) {
        await attachments.releaseVoicePlayback(source);
      }
    }
  }

  Future<void> stop() async {
    _request++;
    id = '';
    loading = playing = false;
    position = Duration.zero;
    final source = _source;
    _source = null;
    _notify();
    try {
      await _player?.stop();
    } finally {
      if (source != null) await attachments.releaseVoicePlayback(source);
    }
  }

  @override
  void dispose() {
    _closed = true;
    _request++;
    model.removeListener(_changed);
    WidgetsBinding.instance.removeObserver(this);
    _state?.cancel();
    _position?.cancel();
    final player = _player;
    final source = _source;
    _source = null;
    if (player != null) {
      unawaited(
        player.dispose().whenComplete(() async {
          if (source != null) await attachments.releaseVoicePlayback(source);
        }),
      );
    } else if (source != null) {
      unawaited(attachments.releaseVoicePlayback(source));
    }
    super.dispose();
  }
}

class VoiceMessageButton extends StatelessWidget {
  const VoiceMessageButton({
    super.key,
    required this.row,
    required this.playback,
    this.pending = false,
  });
  final RecordModel row;
  final VoicePlaybackController playback;
  final bool pending;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: playback,
    builder: (context, _) {
      final selected = row.id == playback.id;
      final busy = selected && playback.loading;
      final playing = selected && playback.playing;
      final duration = Duration(
        milliseconds: (row.data['voice_duration_ms'] as num?)?.toInt() ?? 0,
      );
      final color = Theme.of(context).colorScheme.onSurface;
      return Semantics(
        button: true,
        label: '${playing ? '暂停' : '播放'}语音 ${voiceDurationLabel(duration)}',
        enabled: !pending,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: pending || busy ? null : () => playback.toggle(row),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 72),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (busy)
                  const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  Icon(
                    playing ? Icons.pause_rounded : Icons.volume_up_rounded,
                    size: 22,
                    color: color,
                  ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    voiceDurationLabel(
                      selected && playback.position > Duration.zero
                          ? playback.position
                          : duration,
                    ),
                    maxLines: 1,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class VoiceWaveformPainter extends CustomPainter {
  VoiceWaveformPainter(this.values, this.color);
  final List<double> values;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    final samples = values.isEmpty ? <double>[0] : values;
    final step = size.width / 32;
    final start = (size.width - (samples.length - 1) * step) / 2;
    for (var i = 0; i < samples.length; i++) {
      final height = math.max(2.0, samples[i] * size.height);
      final x = start + step * i;
      canvas.drawLine(
        Offset(x, (size.height - height) / 2),
        Offset(x, (size.height + height) / 2),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(VoiceWaveformPainter oldDelegate) => true;
}
