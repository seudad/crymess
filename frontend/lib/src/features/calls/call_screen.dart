import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../../core/webrtc_service.dart';

class CallScreen extends StatefulWidget {
  const CallScreen({
    super.key,
    required this.webrtc,
    required this.peerName,
    required this.isVideo,
    required this.isIncoming,
  });

  final WebRTCService webrtc;
  final String peerName;
  final bool isVideo;
  final bool isIncoming;

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> {
  final RTCVideoRenderer _localRenderer = RTCVideoRenderer();
  final RTCVideoRenderer _remoteRenderer = RTCVideoRenderer();

  bool _isMuted = false;
  bool _isSpeaker = false;
  bool _isVideoEnabled = true;
  CallState _callState = CallState.idle;
  Duration _callDuration = Duration.zero;
  Timer? _durationTimer;

  StreamSubscription<CallState>? _stateSubscription;
  StreamSubscription<MediaStream?>? _localStreamSubscription;
  StreamSubscription<MediaStream?>? _remoteStreamSubscription;

  @override
  void initState() {
    super.initState();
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
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          children: [
            if (widget.isVideo) ...[
              Positioned.fill(
                child: RTCVideoView(
                  _remoteRenderer,
                  objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                ),
              ),
              Positioned(
                top: 16,
                right: 16,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    width: 120,
                    height: 160,
                    child: RTCVideoView(
                      _localRenderer,
                      mirror: true,
                      objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                    ),
                  ),
                ),
              ),
            ],
            if (!widget.isVideo)
              Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    CircleAvatar(
                      radius: 60,
                      backgroundColor: Theme.of(context).colorScheme.primaryContainer,
                      child: Text(
                        widget.peerName.isNotEmpty ? widget.peerName[0].toUpperCase() : '?',
                        style: TextStyle(
                          fontSize: 48,
                          fontWeight: FontWeight.bold,
                          color: Theme.of(context).colorScheme.onPrimaryContainer,
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    Text(
                      widget.peerName,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 28,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _getStatusText(),
                      style: TextStyle(
                        color: Colors.white.withOpacity(0.7),
                        fontSize: 16,
                      ),
                    ),
                  ],
                ),
              ),
            if (widget.isVideo)
              Positioned(
                top: 16,
                left: 16,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.peerName,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      _getStatusText(),
                      style: TextStyle(
                        color: Colors.white.withOpacity(0.7),
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              ),
            Positioned(
              bottom: 48,
              left: 0,
              right: 0,
              child: _buildControls(),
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
          color: _isMuted ? Colors.red : Colors.white.withOpacity(0.3),
          label: _isMuted ? 'Unmute' : 'Mute',
          onPressed: () {
            widget.webrtc.toggleMute();
            setState(() => _isMuted = !_isMuted);
          },
        ),
        if (widget.isVideo)
          _CallButton(
            icon: _isVideoEnabled ? Icons.videocam : Icons.videocam_off,
            color: _isVideoEnabled ? Colors.white.withOpacity(0.3) : Colors.red,
            label: _isVideoEnabled ? 'Video Off' : 'Video On',
            onPressed: () {
              widget.webrtc.toggleVideo();
              setState(() => _isVideoEnabled = !_isVideoEnabled);
            },
          ),
        _CallButton(
          icon: _isSpeaker ? Icons.volume_up : Icons.volume_down,
          color: _isSpeaker ? Colors.blue : Colors.white.withOpacity(0.3),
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
  });

  final IconData icon;
  final Color color;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: color,
          shape: const CircleBorder(),
          child: InkWell(
            onTap: onPressed,
            customBorder: const CircleBorder(),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Icon(icon, color: Colors.white, size: 28),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          label,
          style: TextStyle(
            color: Colors.white.withOpacity(0.7),
            fontSize: 12,
          ),
        ),
      ],
    );
  }
}
