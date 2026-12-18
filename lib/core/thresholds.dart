/// All similarity thresholds in one place (see design spec, "Matching").
class Thresholds {
  Thresholds._();

  /// Near copies: cosine alone strong enough.
  static const double nearCosStrong = 0.95;

  /// Near copies: cosine plus a close visual fingerprint.
  static const double nearCosWithHash = 0.90;
  static const int nearMaxHamming = 10;

  /// Near copies: resized / re-compressed copies keep an almost identical
  /// fingerprint even when the model's score drops (measured down to 0.855).
  static const double nearCosTightHash = 0.80;
  static const int nearTightHamming = 4;

  /// Near copies: bursts taken within [burstWindow].
  static const double nearCosBurst = 0.88;
  static const Duration burstWindow = Duration(seconds: 10);

  /// Videos: lengths must be this close to count as copies.
  static const int videoMaxDurationDiffSec = 1;

  /// Same scene: similarity to the group's leader photo.
  static const double sceneCos = 0.80;
}
