import 'package:flutter_test/flutter_test.dart';
import 'package:gramix/data/library/library.dart';
import 'package:gramix/ui/features/library/sorting.dart';

void main() {
  test('an artist keeps the order you chose', () {
    const eminem = Within(artist: 'Eminem');
    expect(orderKey(eminem), orderKey(const Within(artist: 'EMINEM')));
    expect(savedOrder({orderKey(eminem): 'views'}, eminem), SongOrder.views);
    expect(savedOrder(const {}, eminem), isNull);
  });
}
