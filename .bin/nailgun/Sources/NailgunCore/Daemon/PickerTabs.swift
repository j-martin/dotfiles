/// The tabs of a picker, switched with the arrow keys.
public enum PickerTabs {
  /// Returns the tab `offset` tabs away from `index` among `count` tabs, wrapping around at both ends.
  public static func index(_ index: Int, movedBy offset: Int, count: Int) -> Int {
    guard count > 0 else {
      return 0
    }
    return ((index + offset) % count + count) % count
  }
}
