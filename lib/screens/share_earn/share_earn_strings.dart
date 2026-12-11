// lib/screens/share_earn/share_earn_strings.dart
// Share & Earn text now lives in the app's translation files (lib/l10n/app_en.arb + app_ar.arb, keys `shareEarn*`), so an administrator
// can change the Arabic wording in Translation Management without a new build. This file only holds small helpers that combine keys.
import '../../l10n/gen/app_localizations.dart';

extension ShareEarnL10n on AppLocalizations {
  /// "Earn 1 point for every successful referral." / "Earn 50 points ..." (the points number is the Admin-configured value of the country).
  String shareEarnEarn(int points) =>
      shareEarnEarnLine('$points ${points == 1 ? shareEarnPointSingular : shareEarnPointsWord}');
}
