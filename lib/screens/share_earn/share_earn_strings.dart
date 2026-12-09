// lib/screens/share_earn/share_earn_strings.dart
// Share & Earn / Rewards-tab text. Kept in one self-contained class (English) so the generated l10n files do not change in this phase.
// The campaign's points, limit, share message and terms come from the Admin Dashboard per country, not from here.
class ShareEarnStrings {
  static const heading = 'Share & Earn';
  static const badge = 'SHARE & EARN';
  static const cardAction = 'Share & earn';
  static const shared = 'Shared';
  static const registered = 'Registered';
  static const pointsUnit = 'points';
  static const perReferral = 'per successful referral';
  static const limitReached = 'Reward limit reached';
  static const limitReachedHint = 'You have earned the maximum rewards for this campaign.';
  static const shareButton = 'Share on WhatsApp';
  static const shareFailed = 'Could not open sharing. Please try again.';
  static const howItWorksTitle = 'How it works';
  static const step1 = 'Share your link with friends who are new to OffrO.';
  static const step2 = 'Your friend installs OffrO and registers with their mobile number.';
  static const step3 = 'They verify their mobile number with an OTP.';
  static String earnLine(int points) => 'Earn $points ${points == 1 ? 'point' : 'points'} for every successful referral.';
  static const termsTitle = 'Terms and conditions';
  static const yourCode = 'Your referral code';
  static const activityTitle = 'Share & Earn reward';
  static const profileNote = 'Your referrals and rewards';
  static const activityScreenTitle = 'Share & Earn activity';
  static const activityCreditsTitle = 'Reward credits';
  static const activityNone = 'No Share & Earn rewards yet.';
  static const activityOff = 'Share & Earn is not available right now.';
  static const activityLoadFailed = 'Could not load your Share & Earn activity.';
  static const pointsEarned = 'Points earned';

  // Share image
  static const shareImageHeadline = 'Invite friends to OffrO';
  static const shareImageCode = 'Referral code';

  // Rewards tab
  static const howRewardsWork = 'How rewards work';
  static const vouchersEmptyTitle = 'No vouchers yet';
  static const vouchersEmptyNote = 'Vouchers you redeem will appear here once they are allocated to you.';
  static const voucherAllocated = 'Allocated';
  static const voucherCode = 'Voucher code';
}
