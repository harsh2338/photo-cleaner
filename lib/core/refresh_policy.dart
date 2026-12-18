/// Decides when to re-group while a scan is still running, so the first
/// duplicates show up quickly and later refreshes don't slow the scan down.
class RefreshPolicy {
  RefreshPolicy({this.first = 120, this.growth = 1.5, this.minStep = 200, this.maxStep = 2000});

  /// Items analysed before the first results are shown.
  final int first;

  /// Each refresh waits until the analysed count has grown by this factor
  /// (regrouping gets slower as the library grows), within [minStep]..[maxStep].
  final double growth;
  final int minStep;
  final int maxStep;

  int _last = 0;

  void reset() => _last = 0;

  bool shouldRefresh(int analysed) {
    if (_last == 0) return analysed >= first;
    final step = ((_last * growth) - _last).round().clamp(minStep, maxStep);
    return analysed - _last >= step;
  }

  void refreshed(int analysed) => _last = analysed;
}
