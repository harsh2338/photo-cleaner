class Thresholds {
  Thresholds._();

  static const double nearCosStrong = 0.95;

  static const double nearCosWithHash = 0.90;
  static const int nearMaxHamming = 10;

  static const double nearCosTightHash = 0.80;
  static const int nearTightHamming = 4;

  static const double nearCosBurst = 0.88;
  static const Duration burstWindow = Duration(seconds: 10);

  static const int videoMaxDurationDiffSec = 1;

  static const double sceneCos = 0.80;
}
