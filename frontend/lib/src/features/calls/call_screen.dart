import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../../core/webrtc_service.dart';
import '../../widgets/user_avatar.dart';

class CallScreen extends StatefulWidget {
  const CallScreen({
    super.key,
    required this.webrtc,
    required this.peerName,
    this.peerAvatarUrl,
    required this.isVideo,
    required this.isIncoming,
  });

  final WebRTCService webrtc;
  final String peerName;
  final String? peerAvatarUrl;
  final bool isVideo;
  final bool isIncoming;

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> with SingleTickerProviderStateMixin {
  final RTCVideoRenderer _localRenderer = RTCVideoRenderer();
  final RTCVideoRenderer _remoteRenderer = RTCVideoRenderer();

  bool _isMuted = false;
  bool _isSpeaker = false;
  bool _isVideoEnabled = true;
  CallState _callState = CallState.idle;
  Duration _callDuration = Duration.zero;
  Timer? _durationTimer;
  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;

  StreamSubscription<CallState>? _stateSubscription;
  StreamSubscription<MediaStream?>? _localStreamSubscription;
  StreamSubscription<MediaStream?>? _remoteStreamSubscription;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);
    _pulseAnimation = Tween<double>(begin: 1.0, end: 1.15).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
    _initRenderers();
    _subscribeToStreams();
  }

  Future<void> _initRenderers() async {
    await _localRenderer.initialize();
    await _remoteRenderer.initialize();
  }

  void _subscribeToStreams() {
    _stateSubscription = widget.webrtc.callState.listen((state) {
      setState(() => _callState = state);

      if (state == CallState.connected) {
        _startDurationTimer();
        _pulseController.stop();
      } else if (state == CallState.ended || state == CallState.idle) {
        _stopDurationTimer();
        if (state == CallState.ended) {
          Future.delayed(const Duration(seconds: 1), () {
            if (mounted) Navigator.of(context).pop();
          });
        }
      }
    });

    _localStreamSubscription = widget.webrtc.localStream.listen((stream) {
      setState(() {
        _localRenderer.srcObject = stream;
      });
    });

    _remoteStreamSubscription = widget.webrtc.remoteStream.listen((stream) {
      setState(() {
        _remoteRenderer.srcObject = stream;
      });
    });
  }

  void _startDurationTimer() {
    _durationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      setState(() {
        _callDuration += const Duration(seconds: 1);
      });
    });
  }

  void _stopDurationTimer() {
    _durationTimer?.cancel();
    _durationTimer = null;
  }

  @override
  void dispose() {
    _stateSubscription?.cancel();
    _localStreamSubscription?.cancel();
    _remoteStreamSubscription?.cancel();
    _stopDurationTimer();
    _pulseController.dispose();
    _localRenderer.dispose();
    _remoteRenderer.dispose();
    super.dispose();
  }

  String _formatDuration(Duration d) {
    final minutes = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (d.inHours > 0) {
      return '${d.inHours}:$minutes:$seconds';
    }
    return '$minutes:$seconds';
  }

  String _getStatusText() {
    switch (_callState) {
      case CallState.calling:
        return 'Calling...';
      case CallState.ringing:
        return 'Incoming call';
      case CallState.connected:
        return _formatDuration(_callDuration);
      case CallState.ended:
        return 'Call ended';
      case CallState.idle:
        return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF1A1A2E),
      body: SafeArea(
        child: Stack(
          children: [
            Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0xFF1A1A2E),
                    Color(0xFF16213E),
                  ],
                ),
              ),
            ),
            if (widget.isVideo && _callState == CallState.connected) ...[
              Positioned.fill(
                child: RTCVideoView(
                  _remoteRenderer,
                  objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                ),
              ),
              Positioned(
                top: 16,
                right: 16,
                child: GestureDetector(
                  onTap: () {
                    // TODO: Swap cameras
                  },
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withAlpha(77),
                          blurRadius: 10,
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: SizedBox(
                        width: 100,
                        height: 140,
                        child: RTCVideoView(
                          _localRenderer,
                          mirror: true,
                          objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
            if (!widget.isVideo || _callState != CallState.connected)
              Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    AnimatedBuilder(
                      animation: _pulseAnimation,
                      builder: (context, child) {
                        return Transform.scale(
                          scale: _callState == CallState.connected ? 1.0 : _pulseAnimation.value,
                          child: Container(
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.white.withAlpha(51),
                                width: 2,
                              ),
                            ),
                            child: UserAvatar(
                              name: widget.peerName,
                              avatarUrl: widget.peerAvatarUrl,
                              radius: 60,
                            ),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 32),
                    Text(
                      widget.peerName,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 28,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.white.withAlpha(25),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_callState == CallState.connected)
                            Container(
                              width: 8,
                              height: 8,
                              margin: const EdgeInsets.only(right: 8),
                              decoration: const BoxDecoration(
                                color: Colors.green,
                                shape: BoxShape.circle,
                              ),
                            ),
                          Text(
                            _getStatusText(),
                            style: TextStyle(
                              color: Colors.white.withAlpha(204),
                              fontSize: 16,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (widget.isVideo && _callState != CallState.connected) ...[
                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.videocam,
                            color: Colors.white.withAlpha(153),
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'Video Call',
                            style: TextStyle(
                              color: Colors.white.withAlpha(153),
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            if (widget.isVideo && _callState == CallState.connected)
              Positioned(
                top: 16,
                left: 16,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.black.withAlpha(128),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        margin: const EdgeInsets.only(right: 8),
                        decoration: const BoxDecoration(
                          color: Colors.green,
                          shape: BoxShape.circle,
                        ),
                      ),
                      Text(
                        _getStatusText(),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            Positioned(
              top: 16,
              left: widget.isVideo && _callState == CallState.connected ? null : 16,
              right: widget.isVideo && _callState == CallState.connected ? null : null,
              child: IconButton(
                icon: const Icon(Icons.arrow_back, color: Colors.white),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: Container(
                padding: const EdgeInsets.only(top: 24, bottom: 48),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      Colors.black.withAlpha(179),
                    ],
                  ),
                ),
                child: _buildControls(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildControls() {
    if (_callState == CallState.ringing && widget.isIncoming) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _CallButton(
            icon: Icons.call_end,
            color: Colors.red,
            label: 'Decline',
            size: 64,
            onPressed: () {
              final data = widget.webrtc.incomingCallData;
              if (data != null) {
                widget.webrtc.declineCall(
                  data['dialog_id'] as int,
                  data['caller_id'] as int,
                );
              }
              Navigator.of(context).pop();
            },
          ),
          _CallButton(
            icon: Icons.call,
            color: Colors.green,
            label: 'Accept',
            size: 64,
            onPressed: () async {
              final data = widget.webrtc.incomingCallData;
              if (data != null) {
                await widget.webrtc.answerCall(
                  data['dialog_id'] as int,
                  data['caller_id'] as int,
                  data,
                );
              }
            },
          ),
        ],
      );
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        _CallButton(
          icon: _isMuted ? Icons.mic_off : Icons.mic,
          color: _isMuted ? Colors.red : Colors.white.withAlpha(51),
          label: _isMuted ? 'Unmute' : 'Mute',
          onPressed: () {
            widget.webrtc.toggleMute();
            setState(() => _isMuted = !_isMuted);
          },
        ),
        if (widget.isVideo)
          _CallButton(
            icon: _isVideoEnabled ? Icons.videocam : Icons.videocam_off,
            color: _isVideoEnabled ? Colors.white.withAlpha(51) : Colors.red,
            label: _isVideoEnabled ? 'Camera Off' : 'Camera On',
            onPressed: () {
              widget.webrtc.toggleVideo();
              setState(() => _isVideoEnabled = !_isVideoEnabled);
            },
          ),
        _CallButton(
          icon: _isSpeaker ? Icons.volume_up : Icons.volume_down,
          color: _isSpeaker ? Colors.blue : Colors.white.withAlpha(51),
          label: 'Speaker',
          onPressed: () {
            widget.webrtc.toggleSpeaker();
            setState(() => _isSpeaker = !_isSpeaker);
          },
        ),
        _CallButton(
          icon: Icons.call_end,
          color: Colors.red,
          label: 'End',
          onPressed: () {
            widget.webrtc.hangUp();
          },
        ),
      ],
    );
  }
}

class _CallButton extends StatelessWidget {
  const _CallButton({
    required this.icon,
    required this.color,
    required this.label,
    required this.onPressed,
    this.size = 56,
  });

  final IconData icon;
  final Color color;
  final String label;
  final VoidCallback onPressed;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: color,
          shape: const CircleBorder(),
          elevation: 4,
          shadowColor: color.withAlpha(128),
          child: InkWell(
            onTap: onPressed,
            customBorder: const CircleBorder(),
            child: SizedBox(
              width: size,
              height: size,
              child: Icon(
                icon,
                color: Colors.white,
                size: size * 0.45,
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          label,
          style: TextStyle(
            color: Colors.white.withAlpha(179),
            fontSize: 12,
          ),
        ),
      ],
    );
  }
}
