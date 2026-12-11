// lib/core/services/voucher_filter.dart
// Rewards tab > Your vouchers: only vouchers Admin has actually allocated (status "fulfilled") are shown. A pending request is a
// request, not a voucher, so it is never listed (the backend already returns fulfilled only; this keeps the screen correct on its own).
List allocatedVouchersOnly(List raw) => [
      for (final v in raw)
        if (v is Map && '${v['status']}' == 'fulfilled') v,
    ];
