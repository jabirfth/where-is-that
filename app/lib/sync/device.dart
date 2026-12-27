import 'package:flutter/services.dart';

/// What photo backup needs to know about the phone.
abstract interface class Device {
  /// True on an unmetered network, such as home Wi-Fi; false on mobile
  /// data, a phone hotspot, or no network.
  Future<bool> isUnmetered();

  /// Free space for the app's files, in bytes.
  Future<int> freeBytes();
}

/// Asks Android through `MainActivity`. Where the channel does not exist
/// (iOS, until increment 7), the phone counts as metered and full, so no
/// photo is ever moved there.
class ChannelDevice implements Device {
  const ChannelDevice();

  static const _channel = MethodChannel('com.ilfaitout.whereisthat/device');

  @override
  Future<bool> isUnmetered() async {
    try {
      return await _channel.invokeMethod<bool>('isUnmetered') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<int> freeBytes() async {
    try {
      return await _channel.invokeMethod<int>('freeBytes') ?? 0;
    } on MissingPluginException {
      return 0;
    } on PlatformException {
      return 0;
    }
  }
}
