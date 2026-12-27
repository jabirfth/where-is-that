import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/sync/device.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('without the Android channel, nothing may be transferred', () async {
    const device = ChannelDevice();
    expect(await device.isUnmetered(), isFalse);
    expect(await device.freeBytes(), 0);
  });
}
