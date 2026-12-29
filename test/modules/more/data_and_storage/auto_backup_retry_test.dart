import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/auto_backup.dart';

void main() {
  test('automatic backup retries sooner after each failure', () {
    expect(autoBackupRetryDelay(1), const Duration(minutes: 1));
    expect(autoBackupRetryDelay(2), const Duration(minutes: 2));
    expect(autoBackupRetryDelay(3), const Duration(minutes: 4));
    expect(autoBackupRetryDelay(4), const Duration(minutes: 8));
    expect(autoBackupRetryDelay(5), const Duration(minutes: 16));
    expect(autoBackupRetryDelay(9), const Duration(minutes: 16));
  });
}
