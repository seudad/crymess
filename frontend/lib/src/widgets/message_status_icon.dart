import 'package:flutter/material.dart';

enum MessageStatus { sending, sent, delivered, read }

class MessageStatusIcon extends StatelessWidget {
  const MessageStatusIcon({
    super.key,
    required this.status,
    this.size = 16,
    this.color,
  });

  final MessageStatus status;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    switch (status) {
      case MessageStatus.sending:
        return Icon(
          Icons.access_time,
          size: size,
          color: color ?? Colors.grey,
        );
      case MessageStatus.sent:
        return Icon(
          Icons.check,
          size: size,
          color: color ?? Colors.grey,
        );
      case MessageStatus.delivered:
        return _DoubleCheck(
          size: size,
          color: color ?? Colors.grey,
        );
      case MessageStatus.read:
        return _DoubleCheck(
          size: size,
          color: color ?? Colors.blue,
        );
    }
  }
}

class _DoubleCheck extends StatelessWidget {
  const _DoubleCheck({
    required this.size,
    required this.color,
  });

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size * 1.3,
      height: size,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            child: Icon(
              Icons.check,
              size: size,
              color: color,
            ),
          ),
          Positioned(
            left: size * 0.35,
            child: Icon(
              Icons.check,
              size: size,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
