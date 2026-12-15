// lib/core/services/api_service.dart
// OFFRO — All API calls (extracted from main.dart)

import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../constants/app_constants.dart';
import '../l10n/category_names.dart';
import '../l10n/language_policy.dart';
import '../l10n/locale_controller.dart';
import '../l10n/phone/phone_country.dart';
import '../pricing/country_money.dart';
import 'country_query.dart';
import 'otp_proof.dart';

class Api {
  /// Legal / information documents (Terms, Privacy, Refund, KYC, About Us, Merchant Terms): the app asks for the document in the
  /// language it is showing. English (and anything unknown) keeps the request EXACTLY as it always was (no `lang`). For another
  /// language the server answers with that language's PUBLISHED translation, or with the English text when there is none, so the
  /// customer never sees an empty page. The server also validates the code; nothing here can reach another environment.
  static String withDocLang(String path, String lang) {
    final code = lang.trim().toLowerCase();
    if (code.isEmpty || code == 'en' || !RegExp(r'^[a-z]{2,3}$').hasMatch(code)) return path;
    return path.contains('?') ? '$path&lang=$code' : '$path?lang=$code';
  }
  static String _docPath(String path) => withDocLang(path, LocaleController.instance.locale.languageCode);

  static Map<String,String> _h(String? token) => {
    "Content-Type": "application/json",
    if (token != null) "Authorization": "Bearer $token",
  };

  static Future<Map<String,dynamic>> _post(String path, Map body, {String? token, Duration timeout = const Duration(seconds: 20),
      Map<String,String>? headers}) async {
    http.Response r;
    try {
      r = await http.post(Uri.parse("$kBaseUrl$path"), headers: {..._h(token), if (headers != null) ...headers}, body: json.encode(body)).timeout(timeout);
    } catch (e) {
      // Round 9: normalize network/timeout/TLS failures (SocketException,
      // TimeoutException, HandshakeException, certificate errors) into a
      // plain Exception carrying the original classifiable text, so they
      // always reach the caller the same way regardless of the underlying
      // exception type. Screens map this through error_mapper.dart's
      // friendlyError() before showing anything to the customer.
      throw Exception(e.toString());
    }
    // FIX: guard against non-JSON error responses. Round 9: never surface
    // the raw response body (which may be an HTML error page, a stack
    // trace, or other server-internal text) — always a safe, generic
    // message instead; friendlyError() classifies it as "temporarily
    // unavailable" via the "Invalid server response" marker.
    Map<String, dynamic> d;
    try {
      d = Map<String, dynamic>.from(json.decode(r.body) as Map);
    } catch (_) {
      throw Exception("Invalid server response (HTTP ${r.statusCode})");
    }
    if (r.statusCode >= 400) {
      final code = apiDetailCode(d["detail"]);
      final msg = apiDetailText(d["detail"], fallback: "Error ${r.statusCode}");
      if (code != null) throw ApiException(msg, code: code, status: r.statusCode);
      throw Exception(msg);
    }
    return d;
  }

  static Future<dynamic> _get(String path, {String? token}) async {
    http.Response r;
    try {
      // FIX 5: Increased timeout to 30s for Railway cold starts
      r = await http.get(Uri.parse("$kBaseUrl$path"), headers: _h(token))
          .timeout(const Duration(seconds: 30));
    } catch (e) {
      // Round 9: see _post — normalize network/timeout/TLS failures so they
      // never escape this helper as a different, unclassifiable type.
      throw Exception(e.toString());
    }
    if (r.statusCode >= 400) {
      // Round 9 FIX: the previous version's catch block discarded the
      // parsed `detail` on ANY exception thrown while decoding — including
      // the `throw Exception(d["detail"] ...)` it had just thrown itself,
      // since that throw happens *inside* the try. That meant a clean
      // backend {"detail": "..."} message was replaced by the raw response
      // body (or a generic "HTTP <code>") almost every time. Decode first,
      // outside of a catch that could swallow our own throw, so a clean
      // `detail` always reaches the caller.
      String? detail;
      String? detailCode;
      try {
        final d = json.decode(r.body);
        if (d is Map && d["detail"] != null) {
          detail = apiDetailText(d["detail"], fallback: "");   // {"code","message"} -> the message, never a raw Map
          detailCode = apiDetailCode(d["detail"]);
        }
      } catch (_) {
        detail = null; // non-JSON error body — fall through to a safe message below
      }
      if (detail != null && detail.isNotEmpty) {
        if (detailCode != null) throw ApiException(detail, code: detailCode, status: r.statusCode);
        throw Exception(detail);
      }
      throw Exception("HTTP ${r.statusCode}");
    }
    try {
      return json.decode(r.body);
    } catch (_) {
      throw Exception("Invalid server response");
    }
  }

  /// Public GET wrapper — used by screens that need ad-hoc requests (e.g. _AllDealsScreen)
  static Future<dynamic> get(String path, {String? token}) => _get(path, token: token);

  // ── API Response Cache (30-second TTL) ──
  static final Map<String, dynamic> _apiCache = {};
  static final Map<String, DateTime> _apiCacheTime = {};
  static const _cacheTTL = const Duration(minutes: 3);

  static bool _isCacheValid(String key) {
    final t = _apiCacheTime[key];
    return t != null && DateTime.now().difference(t) < _cacheTTL;
  }

  static void clearCache() {
    _apiCache.clear();
    _apiCacheTime.clear();
  }

  /// Clear cache for a specific category so next fetch always hits the backend
  static void clearCategoryCache(String categoryName) {
    final catLower = categoryName.toLowerCase().trim();
    final keysToRemove = _apiCache.keys.where((k) => k.contains(':$catLower')).toList();
    for (final k in keysToRemove) {
      _apiCache.remove(k);
      _apiCacheTime.remove(k);
    }
    if (kDebugMode) debugPrint("[OFFRO] clearCategoryCache: removed cache for '$categoryName'");
  }

  /// Clear the categories list cache so the next fetchCategories() hits the backend fresh.
  /// Call this before opening the All Categories screen to always show latest admin categories.
  static void clearCategoriesListCache() {
    _apiCache.remove("categories");
    _apiCache.remove("categories_auth");
    _apiCacheTime.remove("categories");
    _apiCacheTime.remove("categories_auth");
    if (kDebugMode) debugPrint("[OFFRO] clearCategoriesListCache: categories cache cleared");
  }

  static Future<dynamic> _put(String path, Map body, {String? token}) async {
    http.Response r;
    try {
      r = await http.put(Uri.parse("$kBaseUrl$path"), headers: _h(token), body: json.encode(body)).timeout(const Duration(seconds: 20));
    } catch (e) {
      // Round 9: see _post — normalize network/timeout/TLS failures.
      throw Exception(e.toString());
    }
    // FIX: guard against non-JSON error responses (Starlette returns plain text
    // "Internal Server Error" on unhandled 500s, which crashes json.decode).
    // Round 9: never surface the raw response body to the caller.
    Map<String, dynamic> d;
    try {
      d = Map<String, dynamic>.from(json.decode(r.body) as Map);
    } catch (_) {
      throw Exception("Invalid server response (HTTP ${r.statusCode})");
    }
    if (r.statusCode >= 400) throw Exception(apiDetailText(d["detail"], fallback: "Error (${r.statusCode})"));
    return d;
  }

  static Future<Map<String,dynamic>> _delete(String path, {String? token}) async {
    http.Response r;
    try {
      r = await http.delete(Uri.parse("$kBaseUrl$path"), headers: _h(token)).timeout(const Duration(seconds: 20));
    } catch (e) {
      // Round 9: see _post — normalize network/timeout/TLS failures.
      throw Exception(e.toString());
    }
    Map<String, dynamic> d;
    try {
      d = Map<String, dynamic>.from(json.decode(r.body) as Map);
    } catch (_) {
      throw Exception("Invalid server response (HTTP ${r.statusCode})");
    }
    if (r.statusCode >= 400) throw Exception(apiDetailText(d["detail"], fallback: "Error (${r.statusCode})"));
    return d;
  }

  // ── User ──
  /// D2: login never sends a phone on its own. It carries the OTP proof (taken once from OtpProofStore) or, for switch-mode / session
  /// restore, the existing session token. The server rejects anything else (401 / 426).
  static Future<Map<String,dynamic>> _login(String path, String phone, String? country, Map<String,dynamic>? otpProof, String? sessionToken) {
    final proof = otpProof ?? OtpProofStore.take();
    return _post(path, {
      "phone": phone,
      if (country != null) "country": country,
      if (proof != null) "otp_proof": proof,
    }, token: proof == null ? sessionToken : null);
  }

  static Future<Map<String,dynamic>> loginUser(String phone, {String? country, Map<String,dynamic>? otpProof, String? sessionToken}) =>
      _login("/user/account-login", phone, country, otpProof, sessionToken);

  /// Unified account login — checks users + merchants, returns one token + is_merchant flag
  static Future<Map<String,dynamic>> loginAccount(String phone, {String? country, Map<String,dynamic>? otpProof, String? sessionToken}) =>
      _login("/user/account-login", phone, country, otpProof, sessionToken);
  /// Version id of the registration checkbox wording. MUST match
  /// REGISTRATION_CONSENT_VERSION in the backend (services/wa_consent.py).
  static const String registrationConsentVersion = "reg-wa-2026-11-18";
  static Future<Map<String,dynamic>> registerUser(String name, String phone,
          {bool consent = false, bool whatsappConsent = false, String? country, String? referralClaimId}) =>
      _post("/user/register", {
        "name": name, "phone": phone, "city": "",
        if (country != null) "country": country,
        // Share & Earn: the claim captured automatically from a referral link (never typed). The backend decides whether it qualifies.
        if (referralClaimId != null && referralClaimId.isNotEmpty) "referral_claim_id": referralClaimId,
        if (consent) "consent": true,
        if (consent && whatsappConsent) ...{
          "whatsapp_consent": true,
          "consent_version": registrationConsentVersion,
        },
      });
  /// Check if phone is already registered as a user.
  /// Round 9 FIX: previously swallowed EVERY failure (including a network
  /// drop, a timeout, or a malformed server response) into `false`, which
  /// the login screen then showed as "Number not registered. Please
  /// register first." — a wrong and misleading message when the real cause
  /// was connectivity, not registration status. Now a genuine network/
  /// server-availability failure is rethrown so the caller can show a
  /// proper connection/server error instead; only a real, successful
  /// "not registered" response from the backend returns false.
  static Future<bool> checkUserPhone(String phone, {String? country}) async {
    try {
      final d = await _post("/user/check-phone", {"phone": phone, if (country != null) "country": country});
      return d["registered"] == true;
    } catch (e) {
      final s = e.toString();
      final isConnectivityOrServerIssue = s.contains('SocketException') ||
          s.contains('HandshakeException') ||
          s.contains('CERTIFICATE') ||
          s.contains('Certificate') ||
          s.contains('TimeoutException') ||
          s.contains('timed out') ||
          s.contains('ClientException') ||
          s.contains('Failed host lookup') ||
          s.contains('Invalid server response');
      if (isConnectivityOrServerIssue) rethrow;
      return false;
    }
  }

  /// Check phone in BOTH users + merchants collections.
  /// Returns {"registered": bool, "role": "user"|"merchant"|"both"|"none"}
  static Future<Map<String, dynamic>> checkPhoneFull(String phone, {String? country}) async {
    try {
      final d = await _post("/user/check-phone", {"phone": phone, if (country != null) "country": country});
      return {
        "registered": d["registered"] == true,
        "role": d["role"]?.toString() ?? (d["registered"] == true ? "user" : "none"),
      };
    } catch (_) {
      return {"registered": false, "role": "none"};
    }
  }
  // ── MSG91 Widget OTP flow ──
  // OTP send + verify is handled entirely by sendotp_flutter_sdk (OTPWidget).
  // After OTPWidget.verifyOTP() succeeds on device, call loginUser(phone)
  // to get the OFFRO session token from our backend.
  // loginUser() below validates phone exists → issues token → sets cookie.


  static Future<void> updateCity(String token, String city, {String? state}) async {
    try {
      final body = <String, dynamic>{"city": city};
      if (state != null && state.isNotEmpty) body["state"] = state;
      await _put("/user/city", body, token: token);
    } catch (_) { if (kDebugMode) debugPrint('[Offro] suppressed error'); }
  }
  static Future<Map<String,dynamic>> getWallet(String token) async {
    try { return Map<String,dynamic>.from(await _get("/user/wallet", token: token)); } catch (_) { return {}; }
  }
  static Future<Map<String,dynamic>> withdraw(String token, int amount) async =>
      Map<String,dynamic>.from(await _post("/user/wallet/withdraw", {"amount": amount}, token: token));
  // ── Share & Earn (Phase 1): all decisions are made by the backend ──
  static Future<Map<String,dynamic>> shareEarnInfo(String token) async =>
      Map<String,dynamic>.from(await _get("/user/share-earn", token: token) as Map);
  static Future<Map<String,dynamic>> shareEarnClaim(String code, String installId, int? openedAtSeconds) =>
      _post("/share-earn/claim", {"code": code, "install_id": installId, if (openedAtSeconds != null) "opened_at": openedAtSeconds});
  static Future<Map<String,dynamic>> shareEarnActivity(String token) async =>
      Map<String,dynamic>.from(await _get("/user/share-earn/activity", token: token) as Map);
  /// The existing Rewards ledger (`point_transactions`); used for Recent Activity entries of store subscriptions paid with points.
  static Future<List> walletHistory(String token) async {
    try { return List.from(await _get("/user/wallet/history", token: token) as List); } catch (_) { return []; }
  }
  static Future<List> walletVouchers(String token) async {
    try { return List.from(await _get("/user/wallet/vouchers", token: token) as List); } catch (_) { return []; }
  }
  static Future<Map<String,dynamic>> shareEarnRecordShare(String token, String shareId) =>
      _post("/user/share-earn/share", {"share_id": shareId}, token: token);
  static Future<List> getRedemptions(String token) async {
    try { return await _get("/user/redemptions", token: token); } catch (_) { return []; }
  }
  static Future<Map<String,dynamic>> redeemQR(String storeId, String token) async =>
      Map<String,dynamic>.from(await _post("/user/redeem", {"store_id": storeId, "user_token": token}));

  // ── Merchant ──
  static Future<Map<String,dynamic>?> getMerchantMe(String token) async {
    try {
      return await _get("/merchant/me", token: token);
    } on Exception catch (e) {
      final msg = e.toString();
      if (msg.contains("401") || msg.contains("403") || msg.contains("Unauthorized") || msg.contains("Forbidden")) {
        return null;
      }
      rethrow;
    }
  }
  static Future<Map<String,dynamic>> loginMerchant(String phone, {String? country, Map<String,dynamic>? otpProof, String? sessionToken}) =>
      _login("/merchant/login", phone, country, otpProof, sessionToken);
  /// Unified login — same OTP flow, returns merchant token via /user/merchant-login
  static Future<Map<String,dynamic>> loginMerchantUnified(String phone, {String? country, Map<String,dynamic>? otpProof, String? sessionToken}) =>
      _login("/merchant/login", phone, country, otpProof, sessionToken);
  static Future<Map<String,dynamic>> registerMerchant(String name, String phone, String city, String area, {String? country}) =>
      _post("/merchant/register", {"name": name, "phone": phone, "city": city, "area": area, if (country != null) "country": country});
  static Future<List> getMerchantStores(String token) async {
    try { return await _get("/merchant/stores", token: token); } catch (_) { return []; }
  }
  static Future<Map<String,dynamic>?> getMerchantStoreDetail(String token, String storeId) async {
    try {
      final d = await _get("/merchant/stores/$storeId", token: token);
      return d is Map ? Map<String,dynamic>.from(d) : null;
    } catch (_) { return null; }
  }

  /// The app language for geocoded place details: 'ar' when the app is in Arabic, otherwise 'en' (the server accepts only these two).
  static String _geoLang() => LocaleController.instance.locale.languageCode.toLowerCase() == 'ar' ? 'ar' : 'en';

  static Future<Map<String,dynamic>> resolveMapsLink(String url) async {
    try {
      final encoded = Uri.encodeQueryComponent(url);
      final r = await http.get(
        Uri.parse("$kBaseUrl/resolve-maps-link?url=$encoded&lang=${_geoLang()}"),
      ).timeout(const Duration(seconds: 15));
      final d = json.decode(r.body);
      if (d is Map) return Map<String,dynamic>.from(d);
      return {"error": "Unexpected response from server."};
    } catch (e) {
      return {"error": "Network error. Please check your connection and try again."};
    }
  }

  /// Store location picker: place suggestions for [query] (server-side Google Places; the app holds no Places key). Throws on a network /
  /// server failure so the picker can say so; an empty list means "no places found".
  static Future<List<Map<String,dynamic>>> placesAutocomplete(String token, String query,
      {required String session, String? country, double? lat, double? lng}) async {
    final qs = StringBuffer("q=${Uri.encodeQueryComponent(query)}&session=${Uri.encodeQueryComponent(session)}&lang=${_geoLang()}");
    if (country != null && country.trim().isNotEmpty) qs.write("&country=${Uri.encodeQueryComponent(country.trim())}");
    if (lat != null && lng != null) qs.write("&lat=$lat&lng=$lng");
    final d = await _get("/places/autocomplete?$qs", token: token);
    final list = (d is Map ? d["predictions"] : null);
    return list is List ? [for (final e in list) if (e is Map) Map<String,dynamic>.from(e)] : <Map<String,dynamic>>[];
  }

  /// Store location picker: coordinates + address parts of one suggestion. Throws when the place cannot be read.
  static Future<Map<String,dynamic>> placeDetails(String token, String placeId, {required String session}) async {
    final d = await _get("/places/details?place_id=${Uri.encodeQueryComponent(placeId)}&session=${Uri.encodeQueryComponent(session)}&lang=${_geoLang()}", token: token);
    if (d is! Map) throw Exception("Invalid server response");
    return Map<String,dynamic>.from(d);
  }

  static Future<Map<String,dynamic>> reverseGeocode(double lat, double lng) async {
    try {
      final r = await http.get(
        Uri.parse("$kBaseUrl/reverse-geocode?lat=$lat&lng=$lng&lang=${_geoLang()}"),
      ).timeout(const Duration(seconds: 10));
      final d = json.decode(r.body);
      if (d is Map) return Map<String,dynamic>.from(d);
      return {"error": "Unexpected response."};
    } catch (e) {
      return {"error": "Network error."};
    }
  }

  static Future<Map<String,dynamic>> createMerchantStore(String token, Map<String,dynamic> data) =>
      _post("/merchant/stores", data, token: token);
  static Future<Map<String,dynamic>> updateMerchantStore(String token, String sid, Map<String,dynamic> data) async {
    http.Response r;
    try {
      r = await http.put(Uri.parse("$kBaseUrl/merchant/stores/$sid"), headers: _h(token), body: json.encode(data)).timeout(const Duration(seconds: 20));
    } catch (e) {
      // Round 9: see _post — normalize network/timeout/TLS failures.
      throw Exception(e.toString());
    }
    // Round 9 FIX: json.decode(r.body) was unguarded — a non-JSON response
    // (e.g. an unhandled 500's plain-text "Internal Server Error" page)
    // would throw a raw FormatException straight out of this method instead
    // of a clean, classifiable Exception.
    dynamic d;
    try {
      d = json.decode(r.body);
    } catch (_) {
      throw Exception("Invalid server response (HTTP ${r.statusCode})");
    }
    if (r.statusCode >= 400) {
      throw Exception(d is Map ? apiDetailText(d["detail"], fallback: "Error") : "Error");
    }
    return Map<String,dynamic>.from(d as Map);
  }
  /// The last country-pricing error the server returned (pricing / tax / price not configured, country inactive), or null. The pricing
  /// screens show it instead of any price, so a country without configured pricing never sees India's numbers.
  static String? pricingError;
  static void _notePricing(Object e) {
    pricingError = (e is ApiException && e.code != null) ? pricingErrorText(e.code, e.message) : null;
  }

  static Future<List> getPlans(String token) async {
    pricingError = null;
    try { return await _get("/merchant/plans", token: token); } catch (e) { _notePricing(e); return []; }
  }
  static Future<Map<String,dynamic>> initiateSubscription(String token, Map body) =>
      _post("/merchant/subscribe", body, token: token);
  static Future<Map<String,dynamic>> verifyPayment(String token, Map body) =>
      _post("/merchant/subscribe/verify", body, token: token);
  // Razorpay UPI AutoPay (India / INR). Pay Once above is unchanged.
  static Future<Map<String,dynamic>> autopayEligibility(String token) async {
    try { return Map<String,dynamic>.from(await _get("/merchant/autopay/eligibility", token: token) as Map); } catch (_) { return {"available": false}; }
  }
  static Future<Map<String,dynamic>> autopaySubscribe(String token, Map body) => _post("/merchant/autopay/subscribe", body, token: token);
  static Future<Map<String,dynamic>> autopayVerify(String token, Map body) => _post("/merchant/autopay/verify", body, token: token);
  static Future<Map<String,dynamic>> autopayCancel(String token, String storeId) => _post("/merchant/autopay/cancel", {"store_id": storeId}, token: token);
  static Future<Map<String,dynamic>> autopayStatus(String token, String storeId) async {
    try { return Map<String,dynamic>.from(await _get("/merchant/autopay/status?store_id=$storeId", token: token) as Map); } catch (_) { return {"autopay": null}; }
  }
  // Pay by Reward Points (Store subscriptions only): the server validates, redeems from the existing Rewards balance and activates.
  static Future<Map<String,dynamic>> subscribeWithPoints(String token, Map body) =>
      _post("/merchant/subscribe/points", body, token: token);
  static Future<Map<String,dynamic>> activateFreeSubscription(String token, Map body) =>
      _post("/merchant/subscribe/free", body, token: token);
  static Future<List> getInvoices(String token) async {
    try { return await _get("/merchant/invoices/full", token: token); } catch (_) { return []; }
  }
  static Future<List> getMerchantTransactions(String token) async {
    try { return await _get("/merchant/transactions", token: token); } catch (_) { return []; }
  }
  static Future<String> getMerchantTerms() async {
    try { final d = await _get(_docPath("/merchant/terms")); return d["content"] ?? ""; } catch (_) { return ""; }
  }
  static Future<Map<String,dynamic>?> acceptMerchantTerms(String token) async {
    try { return Map<String,dynamic>.from(await _post("/merchant/accept-terms", {"version": "1.0"}, token: token)); } catch (_) { return null; }
  }
  static Future<List> getMerchantDeals(String token) async {
    try { return await _get("/merchant/deals", token: token); } catch (_) { return []; }
  }
  static Future<Map<String,dynamic>> addDeal(String token, Map<String,dynamic> data) =>
      _post("/merchant/deals", data, token: token);
  static Future<void> updateDeal(String token, String dealId, Map<String,dynamic> data) async {
    try {
      final r = await http.put(Uri.parse("$kBaseUrl/merchant/deals/$dealId"),
          headers: {..._h(token), 'Content-Type': 'application/json'},
          body: jsonEncode(data)).timeout(const Duration(seconds: 20));
      if (r.statusCode >= 400) {
        final body = jsonDecode(r.body);
        throw Exception(body['detail'] ?? 'Failed to update deal');
      }
    } catch (e) {
      if (e is Exception) rethrow;
      throw Exception('Failed to update deal: $e');
    }
  }

  static Future<void> deleteDeal(String token, String dealId) async {
    try {
      final r = await http.delete(Uri.parse("$kBaseUrl/merchant/deals/$dealId"), headers: _h(token)).timeout(const Duration(seconds: 20));
      if (r.statusCode >= 400) { final d = jsonDecode(r.body); throw Exception(d["detail"] ?? "Error"); }
    } catch (_) { if (kDebugMode) debugPrint('[Offro] suppressed error'); }
  }

  // ── Public ──
  static Future<Map<String,dynamic>> fetchStoreDetail(String storeId) async =>
      Map<String,dynamic>.from(await _get("/stores/$storeId"));

  static Future<List> fetchStores({String? city, String? category, int limit=100, int skip=0}) async {
    final p = <String>[];
    p.add("limit=$limit");
    p.add("skip=$skip");
    // FIX 1: Always send city to backend for DB-level filtering
    final String? cleanCity = (city != null && city.trim().isNotEmpty && city != "Detecting...") ? city.trim() : null;
    if (cleanCity != null) p.add("city=${Uri.encodeComponent(cleanCity)}");
    if (category != null && category != "All") p.add("category=${Uri.encodeComponent(category)}");
    final _cq = countryQueryValue(customerCountry);
    if (_cq.isNotEmpty) p.add("country=$_cq");
    final url = "/stores?" + p.join("&");
    // FIX: category must be in cache key — without it all categories return the same cached list
    final String _catSfx = (category != null && category != 'All' && category!.isNotEmpty)
        ? ':${category!.toLowerCase()}' : '';
    final cacheKey = "stores:${cleanCity?.toLowerCase() ?? 'all'}$_catSfx${countryCacheSuffix(customerCountry)}";
    if (kDebugMode) debugPrint("[OFFRO] fetchStores URL: $kBaseUrl$url");
    if (kDebugMode) debugPrint("[OFFRO] city param: $cleanCity | cacheKey: $cacheKey");
    if (_isCacheValid(cacheKey)) {
      final cached = List.from(_apiCache[cacheKey]);
      if (kDebugMode) debugPrint("[OFFRO] fetchStores: returning ${cached.length} stores from cache");
      return cached;
    }
    // FIX 2: Do NOT catch here — throw errors so _loadAll can set correct error state
    final raw = await _get(url);
    final List result;
    if (raw is List) {
      result = raw;
    } else if (raw is Map && raw.containsKey('stores')) {
      result = raw['stores'] as List;
    } else {
      result = [];
    }
    if (kDebugMode) debugPrint("[OFFRO] fetchStores: got ${result.length} stores from API");
    // FIX 3: NEVER cache empty results — empty may be a transient failure
    if (result.isNotEmpty) {
      _apiCache[cacheKey] = result;
      _apiCacheTime[cacheKey] = DateTime.now();
    }
    return result;
  }
  static Future<List<dynamic>> fetchCategories({String? token}) async {
    final cacheKey = token != null ? "categories_auth" : "categories";
    // Only use cache if it has actual data (not empty)
    if (_isCacheValid(cacheKey)) {
      final cached = List<dynamic>.from(_apiCache[cacheKey]);
      if (cached.isNotEmpty) { CategoryNames.register(cached); return cached; }
    }
    // Try authenticated merchant endpoint first (if token provided), then public fallbacks
    final paths = token != null
        ? ["/merchant/categories", "/public/categories", "/public-categories"]
        : ["/public/categories", "/public-categories"];
    for (final path in paths) {
      try {
        final raw = await _get(path, token: token).timeout(const Duration(seconds: 10));
        List<dynamic> result = [];
        if (raw is List) {
          result = raw.map((e) {
            if (e is Map) return Map<String,dynamic>.from(e);
            return <String,dynamic>{"name":e.toString(),"icon":"🏪","image_url":"","subtitle":""};
          }).toList();
        }
        if (result.isNotEmpty) {
          CategoryNames.register(result);   // translations for the category names shown anywhere in the app
          _apiCache[cacheKey] = result;
          _apiCacheTime[cacheKey] = DateTime.now();
          return result;
        }
      } catch (_) { continue; }
    }
    return _defaultCategories();
  }

  static List<Map<String,dynamic>> _defaultCategories() => [
    {"name":"Grocery","icon":"🛒","image_url":"","subtitle":"Fresh & daily"},
    {"name":"Restaurant","icon":"🍽️","image_url":"","subtitle":"500+ places"},
    {"name":"Pharmacy","icon":"💊","image_url":"","subtitle":"Health essentials"},
    {"name":"Electronics","icon":"📱","image_url":"","subtitle":"Trending gadgets"},
    {"name":"Fashion","icon":"👗","image_url":"","subtitle":"New arrivals"},
    {"name":"Bakery","icon":"🎂","image_url":"","subtitle":"Fresh baked daily"},
    {"name":"Salon","icon":"💇","image_url":"","subtitle":"Look your best"},
    {"name":"Cafe","icon":"☕","image_url":"","subtitle":"Coffee & snacks"},
    {"name":"Fitness","icon":"🏋️","image_url":"","subtitle":"Gyms & wellness"},
    {"name":"Stationery","icon":"📚","image_url":"","subtitle":"Books & supplies"},
  ];

  /// Fetch predefined areas for a given city from /areas
  static Future<List<String>> fetchAreas(String city) async {
    if (city.trim().isEmpty) return [];
    try {
      final raw = await _get("/areas?city=${Uri.encodeComponent(city.trim())}");
      final areas = (raw["areas"] as List? ?? []).map((e) => e.toString()).toList();
      return areas;
    } catch (e) {
      if (kDebugMode) debugPrint("[OFFRO] fetchAreas error: $e");
      return [];
    }
  }
  static Future<String> fetchTerms(String type) async {
    try { final d = await _get(_docPath("/terms/$type")); return d["content"] ?? ""; } catch (_) { return ""; }
  }
  static Future<String> fetchPolicy(String type) async {
    try { final d = await _get(_docPath("/policy/$type")); return d["content"] ?? ""; } catch (_) { return ""; }
  }
  /// The Disclaimer (Administrator > Content & Settings > Disclaimer) in the language the app shows: the published translation, else English.
  /// "" when no text has been entered yet (the server answers 404), when it is empty, or on any network error: the caller then shows nothing.
  static Future<String> getDisclaimer() async {
    try {
      final d = await _get(_docPath("/legal/disclaimer"));
      final c = d is Map ? d["content"] : null;
      return c is String ? c.trim() : "";
    } catch (_) { return ""; }
  }
  /// Path of the social-links request: plain "/social" (exactly what older apps sent) when the country is unknown.
  static String socialPath([String? country]) => withCountryQuery("/social", country ?? customerCountry);
  /// The customer's country's social links (instagram / facebook / youtube / tiktok) + the ONE global WhatsApp number. A link the
  /// admin has not set comes back empty and is simply not shown.
  static Future<Map<String,dynamic>> getSocialLinks({String? country}) async {
    try { return Map<String,dynamic>.from(await _get(socialPath(country))); } catch(_){ return {}; }
  }

  /// Profile > Contact OffrO: the WhatsApp number (digits) of the OffrO Associate assigned to this CITY + COUNTRY, or '' when there is none
  /// (no country-only match, no global fallback: the server answers {available:false}). Nothing else about the associate is returned.
  static Future<String> getSupportAssociateWhatsapp({required String city, String? country}) async {
    final c = city.trim();
    final iso = (country ?? customerCountry ?? '').trim();
    if (c.isEmpty || iso.isEmpty) return '';
    try {
      final r = Map<String,dynamic>.from(await _get('/support/associate?country=${Uri.encodeQueryComponent(iso)}&city=${Uri.encodeQueryComponent(c)}').timeout(const Duration(seconds: 8)));
      if (r['available'] != true) return '';
      final d = (r['whatsapp'] ?? '').toString().replaceAll(RegExp(r'[^0-9]'), '');
      return (d.length >= 7 && d.length <= 15) ? d : '';
    } catch (_) { return ''; }
  }

  static Future<Map<String,dynamic>> requestDeleteAccount(String token, String reason, {String feedback = ""}) async {
    return _post("/user/request-delete", {"reason": reason, "feedback": feedback}, token: token);
  }
  static Future<Map<String,dynamic>?> getMe(String token) async {
    try {
      return Map<String,dynamic>.from(await _get("/user/me", token: token));
    } on Exception catch (e) {
      // Only return null for auth errors (401/403) — rethrow network/timeout errors
      final msg = e.toString();
      if (msg.contains("401") || msg.contains("403") || msg.contains("Unauthorized") || msg.contains("Forbidden")) {
        return null; // Token invalid → splash will clear + go to login
      }
      rethrow; // Network error → splash catches and uses saved session
    }
  }

  static Future<Map<String,dynamic>> updateUserProfile(String token, Map<String,dynamic> data) async {
    try { return Map<String,dynamic>.from(await _put("/user/profile", data, token: token)); } catch(e) { throw Exception(e.toString().replaceAll("Exception: ","")); }
  }
  static Future<Map<String,dynamic>> updateMerchantProfile(String token, Map<String,dynamic> data) async {
    try { return Map<String,dynamic>.from(await _put("/merchant/profile", data, token: token)); } catch(e) { throw Exception(e.toString().replaceAll("Exception: ","")); }
  }

  static Future<Map<String,dynamic>?> getMerchantProfile(String token) async {
    try { return Map<String,dynamic>.from(await _get("/merchant/me", token: token)); } catch(_) { return null; }
  }
  static Future<String> getAboutUs() async {
    try { final d = await _get(_docPath("/about")); return d["content"] ?? ""; } catch (_) { return ""; }
  }
  // ── Public Products ──
  static Future<List> getPublicProducts({String city = ''}) async {
    // Reads from Admin Dashboard → Products module (gift_vouchers + products collections)
    final cityParam = city.trim().isNotEmpty ? "?city=${Uri.encodeComponent(city.trim())}" : "";
    try {
      final raw = await _get(withCountryQuery("/products-public$cityParam", customerCountry)).timeout(const Duration(seconds: 10));
      if (raw is List) return raw;
    } catch (_) {}
    return [];
  }

  static Future<List> getInfluencers({required String city}) async {
    // Public City Influencers endpoint — same call shape/error-swallowing
    // convention as getPublicProducts above. Returns [] on any failure so a
    // network hiccup degrades to "no influencers shown" rather than a
    // visible error on the Home Screen.
    final cityParam = city.trim().isNotEmpty ? "?city=${Uri.encodeComponent(city.trim())}" : "";
    try {
      final raw = await _get(withCountryQuery("/influencers$cityParam", customerCountry)).timeout(const Duration(seconds: 10));
      if (raw is List) return raw;
    } catch (_) {}
    return [];
  }

  static Future<Map<String,dynamic>?> getInfluencerProfile(String id) async {
    try {
      final raw = await _get("/influencers/$id").timeout(const Duration(seconds: 10));
      if (raw is Map) return Map<String,dynamic>.from(raw);
    } catch (_) {}
    return null;
  }

  static Future<List<Map<String,dynamic>>> fetchPublicProducts({String city = ''}) async {
    // Reads from Admin Dashboard → Products module (gift_vouchers + products collections)
    final cacheKey = "public_products_${city.trim().toLowerCase()}${countryCacheSuffix(customerCountry)}";
    if (_isCacheValid(cacheKey)) {
      final cached = _apiCache[cacheKey];
      if (cached is List && cached.isNotEmpty) return List<Map<String,dynamic>>.from(cached);
    }
    final cityParam = city.trim().isNotEmpty ? "?city=${Uri.encodeComponent(city.trim())}" : "";
    try {
      final raw = await _get(withCountryQuery("/products-public$cityParam", customerCountry)).timeout(const Duration(seconds: 10));
      List items = raw is List ? raw : [];
      if (items.isNotEmpty) {
        final result = items
            .map((e) => e is Map ? Map<String,dynamic>.from(e) : <String,dynamic>{})
            .where((e) => e.isNotEmpty)
            .toList();
        _apiCache[cacheKey] = result;
        _apiCacheTime[cacheKey] = DateTime.now();
        return result;
      }
    } catch (_) {}
    return [];
  }

  static Future<List> getSliders() async {
    try { return await _get(withCountryQuery("/promo-sliders", customerCountry)); } catch(_) { return []; }
  }

  /// Path of the cities request. With no arguments it is the plain "/cities" every older build used. [country] (the signed-in account's ISO
  /// country) makes the SERVER return only that country's cities; [lang] asks for translated display names (the app also translates locally).
  static String citiesPath({String? country, String? lang}) {
    final q = <String>[];
    final c = (country ?? '').trim().toUpperCase();
    final l = (lang ?? '').trim();
    if (c.isNotEmpty) q.add('country=${Uri.encodeQueryComponent(c)}');
    if (l.isNotEmpty) q.add('lang=${Uri.encodeQueryComponent(l)}');
    return q.isEmpty ? '/cities' : '/cities?${q.join('&')}';
  }

  static Future<List> getCities({String? country, String? lang}) async {
    try { return await getCitiesStrict(country: country, lang: lang); } catch(_) { return []; }
  }

  /// Same request, but a failure is thrown instead of being turned into [] - so the Location screen can tell "the server has no cities
  /// for this country" (an empty list) from "the request failed" (an error).
  static Future<List> getCitiesStrict({String? country, String? lang}) async {
    final r = await _get(citiesPath(country: country, lang: lang));
    if (r is! List) throw Exception('Invalid server response');
    return r;
  }

  /// Fetch default fallback images — tries /admin/default-images then /default-images
  /// Returns a map with keys: city_image_url, store_image_url, product_image_url, etc.
  // ── Early /default-images prefetch (hero startup) ──
  static Future<Map<String,dynamic>>? _prefetchedDefaults;
  static DateTime? _prefetchedAt;
  /// Last session's /default-images payload (loaded from Prefs in main()).
  static Map<String,dynamic> cachedHeroDefaults = {};
  /// The signed-in customer's country (ISO, derived from the account phone). Sent to /default-images so the server returns the
  /// images mapped to that country. Unknown (guest / not signed in) -> nothing is sent -> the server returns the unmapped
  /// (All countries) images, i.e. exactly what older apps always received.
  static String? customerCountry;
  static void setCustomerCountryFromPhone(String? phone) {
    customerCountry = countryIsoForPhone(phone);
    // The same country drives the language policy (Customer, Merchant and Influencer share this phone), see language_policy.dart.
    ActiveCountry.instance.setAccount(customerCountry);
  }
  /// A GUEST has no account phone, so the country of the place the guest is in (detected on Continue as Guest, or of the city picked)
  /// plays the account's role for the marketplace: stores, products, cities and the rest are requested for that country. Only a
  /// supported country is accepted; anything else leaves the guest without a country (the long-standing unfiltered behaviour).
  /// A signed-in account's country is never touched here - it is set from the phone by [setCustomerCountryFromPhone].
  static void setGuestCountry(String? iso) {
    final c = phoneCountryByIso(iso);
    if (c != null) customerCountry = c.iso;
  }
  /// Path of the default-images request for [country]: plain "/default-images" when the country is unknown.
  static String defaultImagesPath([String? country]) {
    final iso = (country ?? customerCountry ?? '').trim().toUpperCase();
    return iso.isEmpty ? "/default-images" : "/default-images?country=${Uri.encodeQueryComponent(iso)}";
  }
  /// Is [city] inside OffrO's service area (an active city of the account's country)? true / false from the server, null when it could not
  /// be determined (network, old server) - the caller then treats it as "not known", never as "supported".
  static Future<bool?> cityInServiceArea(String city, {String? country}) async {
    final iso = (country ?? customerCountry ?? '').trim().toUpperCase();
    final path = "/city-status?city=${Uri.encodeQueryComponent(city.trim())}${iso.isEmpty ? '' : '&country=${Uri.encodeQueryComponent(iso)}'}";
    // One retry: a single slow/failed call must not turn a served city into "No Service Area".
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final raw = await _get(path).timeout(const Duration(seconds: 6));
        if (raw is Map && raw['supported'] is bool) return raw['supported'] as bool;
      } catch (_) {}
    }
    return null;
  }
  static String _prefetchedCountry = '';
  static void prefetchDefaultImages() {
    _prefetchedAt = DateTime.now();
    _prefetchedCountry = (customerCountry ?? '').trim().toUpperCase();
    _prefetchedDefaults = getDefaultImages();
  }
  @visibleForTesting
  static void debugSetPrefetchedDefaults(Future<Map<String,dynamic>> f, {String country = ''}) {
    _prefetchedDefaults = f; _prefetchedAt = DateTime.now(); _prefetchedCountry = country;
  }
  /// One-shot: returns the prefetched request if it is recent, else null. When [country] is given, a prefetch that was made for a
  /// DIFFERENT country is not handed out (it would hold another country's images).
  static Future<Map<String,dynamic>>? takePrefetchedDefaults({String? country}) {
    final f = _prefetchedDefaults, t = _prefetchedAt;
    _prefetchedDefaults = null; _prefetchedAt = null;
    if (f == null || t == null || DateTime.now().difference(t) > const Duration(minutes: 2)) return null;
    if (country != null && country.trim().toUpperCase() != _prefetchedCountry) return null;
    return f;
  }

  static Future<Map<String,dynamic>> getDefaultImages({String? country}) async {
    for (final path in [defaultImagesPath(country)]) {
      try {
        final raw = await _get(path).timeout(const Duration(seconds: 8));
        if (raw is Map && raw.isNotEmpty) {
          if (kDebugMode) debugPrint("[OFFRO] getDefaultImages from $path: ${raw.keys.toList()}");
          return Map<String,dynamic>.from(raw);
        }
      } catch (_) { continue; }
    }
    if (kDebugMode) debugPrint("[OFFRO] getDefaultImages: all endpoints failed");
    return {};
  }

  static Future<List<Map<String,dynamic>>> getAdminBanners() async {
    // Reads from Admin Dashboard → Banners module (db.banners collection)
    try {
      final raw = await _get(withCountryQuery("/admin-banners", customerCountry)).timeout(const Duration(seconds: 15));
      if (raw is List) return (raw as List).map((e) => Map<String,dynamic>.from(e as Map)).toList();
    } catch (e) { if (kDebugMode) debugPrint("[OFFRO] getAdminBanners error: $e"); }
    return [];
  }

  static Future<Map<String,dynamic>> validateDiscount(String code, {String? scope}) =>
      _post("/discount/validate", {"code": code, if (scope != null) "checkout_scope": scope});

  // Merchant-authenticated discount code validation (Item 6)
  /// [preTax] = the pre-discount, pre-tax amount on screen: lets the server refuse (at Apply) a code that would leave a payable amount
  /// below the minimum for a non-India merchant. Order creation re-checks it authoritatively.
  static Future<Map<String,dynamic>> validateDiscountCode(String token, String code, {String? scope, double? preTax}) =>
      _post("/merchant/discounts/validate", {"code": code, if (scope != null) "checkout_scope": scope, if (preTax != null && preTax > 0) "pre_tax_amount": preTax}, token: token);

  // Check merchant phone registered before sending OTP (Item 8)
  static Future<bool> checkMerchantPhone(String phone, {String? country}) async {
    try {
      final d = await _post("/merchant/check-phone", {"phone": phone, if (country != null) "country": country});
      return d["ok"] == true;
    } catch (_) { return false; }
  }

  // ── Ratings ──
  static Future<Map<String,dynamic>> rateStore(String token, String storeId, double rating) =>
      _post("/stores/$storeId/rate", {"rating": rating}, token: token);
  static Future<Map<String,dynamic>?> getUserRating(String token, String storeId) async {
    try { return Map<String,dynamic>.from(await _get("/stores/$storeId/my-rating", token: token)); } catch(_) { return null; }
  }

  // FIX 7: FCM token registration — call after login to enable push notifications
  static Future<void> registerFcmToken(String fcmToken, {String phone="", String userId=""}) async {
    try {
      final resp = await http.post(
        Uri.parse("$kBaseUrl/register-fcm-token"),
        headers:{"Content-Type":"application/json"},
        body:json.encode({"token":fcmToken,"phone":phone,"user_id":userId,"language":LocaleController.normalize(LocaleController.instance.locale.languageCode)}),
      ).timeout(const Duration(seconds: 10));
      if (kDebugMode) debugPrint('[FCM] registerFcmToken → ${resp.statusCode}: ${resp.body}');
      if (resp.statusCode == 200) {
        if (kDebugMode) debugPrint('[FCM] ✅ Token saved in DB for phone=$phone userId=$userId');
      } else {
        if (kDebugMode) debugPrint('[FCM] ⚠️ Token registration failed: ${resp.statusCode} ${resp.body}');
      }
    } catch(e) {
      if (kDebugMode) debugPrint('[FCM] ⚠️ registerFcmToken error: $e');
    }  // silent fail — never block login flow
  }


  // ── Reviews ──
  static Future<Map<String,dynamic>> submitReview(
      String token, String storeId, double rating, String text, {String userName = ""}) async {
    try {
      return Map<String,dynamic>.from(await _post(
        "/stores/$storeId/review",
        {"rating": rating, "text": text, "user_name": userName},
        token: token,
      ));
    } catch (e) {
      throw Exception(e.toString().replaceAll("Exception: ", ""));
    }
  }

  static Future<Map<String,dynamic>> getReviews(String storeId, {int limit = 10, int skip = 0}) async {
    try {
      final d = await _get("/stores/$storeId/reviews?limit=$limit&skip=$skip");
      return d is Map ? Map<String,dynamic>.from(d) : {"reviews": [], "total": 0};
    } catch (_) {
      return {"reviews": [], "total": 0};
    }
  }

  // ── Product Reviews ──
  // FIX: this used to swallow every error (auth failure, validation error,
  // network timeout) and return a plain {"error": ...} map that most callers
  // never checked — so the UI could show "Thanks for your review!" even when
  // nothing was actually saved. Now it rethrows so callers can react to real
  // failures instead of silently lying to the user.
  static Future<Map<String,dynamic>> submitProductReview(
      String token, String productId, double rating, String text, {String userName = ""}) async {
    return Map<String,dynamic>.from(await _post(
      "/products/$productId/review",
      {"rating": rating, "text": text, "user_name": userName},
      token: token));
  }

  static Future<Map<String,dynamic>> getMyProductReview(String token, String productId) async {
    try {
      final d = await _get("/products/$productId/my-review", token: token);
      return d is Map ? Map<String,dynamic>.from(d) : {};
    } catch (_) { return {}; }
  }

  // ── Influencer Reviews (Item 4 — real persistence, mirrors Product Reviews exactly) ──
  static Future<Map<String,dynamic>> submitInfluencerReview(
      String token, String influencerId, double rating, String text) async {
    return Map<String,dynamic>.from(await _post(
      "/influencers/$influencerId/review",
      {"rating": rating, "text": text},
      token: token));
  }

  static Future<Map<String,dynamic>> getMyInfluencerReview(String token, String influencerId) async {
    try {
      final d = await _get("/influencers/$influencerId/my-review", token: token);
      return d is Map ? Map<String,dynamic>.from(d) : {};
    } catch (_) { return {}; }
  }

  static Future<Map<String,dynamic>> getInfluencerReviews(String influencerId, {int limit = 10, int skip = 0}) async {
    try {
      final d = await _get("/influencers/$influencerId/reviews?limit=$limit&skip=$skip");
      return d is Map ? Map<String,dynamic>.from(d) : {"reviews": [], "total": 0};
    } catch (_) {
      return {"reviews": [], "total": 0};
    }
  }

  // ── C2: My Influencer Profile (authenticated, owner-only) ──
  // These deliberately do NOT swallow exceptions into a default value the
  // way getMyInfluencerReview above does — the caller needs to tell "no
  // profile exists yet" (a real, valid {} response from the backend) apart
  // from "the request itself failed" (a thrown exception), since those two
  // cases must show completely different UI (create-profile empty state vs
  // a friendly connection-error message with retry).
  static Future<Map<String,dynamic>> getMyInfluencerProfile(String token) async {
    final d = await _get("/user/influencer-profile", token: token);
    return d is Map ? Map<String,dynamic>.from(d) : {};
  }

  static Future<Map<String,dynamic>> createInfluencerProfile(String token, Map<String,dynamic> data) async {
    return Map<String,dynamic>.from(await _post("/user/influencer-profile", data, token: token));
  }

  static Future<Map<String,dynamic>> updateMyInfluencerProfile(String token, Map<String,dynamic> data) async {
    return Map<String,dynamic>.from(await _put("/user/influencer-profile", data, token: token));
  }

  // ── Influencer Subscription Fee + Payment + Publish ──
  // Same non-swallowing pattern as the profile methods above — a failed
  // pricing lookup or payment call must surface as a real exception so the
  // Save & Publish UI can show a proper error rather than silently doing
  // nothing. The server is always the source of truth for the fee/GST/total
  // and for whether payment has actually been verified; nothing here computes
  // or assumes an amount.
  static Future<Map<String,dynamic>> getInfluencerSubscriptionPricing(String token) async {
    final d = await _get("/user/influencer-profile/subscription-pricing", token: token);
    return d is Map ? Map<String,dynamic>.from(d) : {};
  }

  /// `profileData` may carry the same editable profile fields as
  /// updateMyInfluencerProfile — the backend saves them first (the
  /// "validate/save" step of Save & Publish) before deciding whether payment
  /// is required. Pass {} if the profile was already saved separately.
  static Future<Map<String,dynamic>> publishInfluencerProfile(String token, Map<String,dynamic> profileData) async {
    return Map<String,dynamic>.from(await _post("/user/influencer-profile/publish", profileData, token: token));
  }

  static Future<Map<String,dynamic>> verifyInfluencerPayment(String token, {
    required String razorpayOrderId,
    required String razorpayPaymentId,
    required String razorpaySignature,
  }) async {
    return Map<String,dynamic>.from(await _post("/user/influencer-profile/verify-payment", {
      "razorpay_order_id": razorpayOrderId,
      "razorpay_payment_id": razorpayPaymentId,
      "razorpay_signature": razorpaySignature,
    }, token: token));
  }

  static Future<Map<String,dynamic>> deleteInfluencerProfile(String token) async {
    return await _delete("/user/influencer-profile", token: token);
  }

  /// Preview-only discount check for the Influencer Subscription — mirrors
  /// validateDiscountCode's merchant-scoped counterpart. Throws on
  /// invalid/expired/disabled/wrong-scope codes (same non-swallowing
  /// pattern as the other influencer methods above), so the UI can show a
  /// friendly error and must never proceed with a discounted amount itself;
  /// the backend independently re-validates and computes the real amount
  /// again at Save & Publish time regardless of this preview call's result.
  static Future<Map<String,dynamic>> validateInfluencerDiscountCode(String token, String code) async {
    return Map<String,dynamic>.from(await _post("/user/influencer-profile/validate-discount", {"code": code}, token: token));
  }

  // ── Product Favorites ──
  static Future<List<String>> getProductFavorites(String token) async {
    try {
      final d = await _get("/user/product-favorites", token: token);
      if (d is List) return d.map((e) => e.toString()).toList();
      return [];
    } catch (_) { return []; }
  }

  // FIX: this used to swallow every error, which meant existing try/catch
  // revert blocks elsewhere in the app for the favorite heart could NEVER
  // fire (there was never an exception to catch) — a failed save looked
  // identical to a successful one until the next screen visit exposed the
  // real, unsaved state. Now it throws on failure and returns the server's
  // DB-verified is_favorite state on success.
  static Future<bool> toggleProductFavorite(String token, String productId) async {
    final d = await _post("/user/product-favorites/$productId", {}, token: token);
    return d["is_favorite"] == true;
  }

  static Future<bool> isProductFavorite(String token, String productId) async {
    try {
      final d = await _get("/user/product-favorites/$productId/check", token: token);
      return d["is_favorite"] == true;
    } catch (_) { return false; }
  }

  // ── Influencer Favorites (public profile heart — same architecture as
  // Product Favorites above: same request shapes, same backend collection
  // pattern, no separate/duplicate favorites system) ──
  static Future<List<String>> getInfluencerFavorites(String token) async {
    try {
      final d = await _get("/user/influencer-favorites", token: token);
      if (d is List) return d.map((e) => e.toString()).toList();
      return [];
    } catch (_) { return []; }
  }

  static Future<bool> toggleInfluencerFavorite(String token, String influencerId) async {
    final d = await _post("/user/influencer-favorites/$influencerId", {}, token: token);
    return d["is_favorite"] == true;
  }

  static Future<bool> isInfluencerFavorite(String token, String influencerId) async {
    try {
      final d = await _get("/user/influencer-favorites/$influencerId/check", token: token);
      return d["is_favorite"] == true;
    } catch (_) { return false; }
  }

  // ── Favorites ──
  /// Toggles the store favourite on the server and returns the server-confirmed
  /// state (`is_favorite`). Errors are NOT swallowed: on failure this throws so
  /// the caller can restore the previous state.
  static Future<bool> toggleFavorite(String token, String storeId) async {
    final d = await _post("/user/favorites/$storeId", {}, token: token);
    return d["is_favorite"] == true;
  }
  static Future<List> getFavorites(String token) async {
    try { return await _get("/user/favorites", token: token); } catch(_) { return []; }
  }
  /// Like [isFavorite] but returns null when the check itself failed, so callers
  /// never treat a failed request as "not a favourite".
  static Future<bool?> checkFavorite(String token, String storeId) async {
    try { final d = await _get("/user/favorites/$storeId/check", token: token); return d["is_favorite"]==true; } catch(_) { return null; }
  }
  static Future<bool> isFavorite(String token, String storeId) async {
    try { final d = await _get("/user/favorites/$storeId/check", token: token); return d["is_favorite"]==true; } catch(_) { return false; }
  }
  /// Regenerate QR code for a store
  static Future<Map<String,dynamic>> resetStoreQr(String storeId, String token) async {
    return await _post("/merchant/stores/$storeId/reset-qr", {}, token: token);
  }


  // ══════════════════════════════════════════════
  // MERCHANT BANNERS
  // ══════════════════════════════════════════════

  static Future<List> getMerchantBanners(String token) async {
    try {
      final r = await _get("/merchant/banners", token: token);
      return r is List ? r : [];
    } catch(_) { return []; }
  }

  static Future<Map<String,dynamic>> getBannerPricing(String token) async {
    pricingError = null;
    try {
      return Map<String,dynamic>.from(await _get("/merchant/banners/pricing", token: token));
    } catch (e) { _notePricing(e); rethrow; }
  }

  /// Uploads a banner video (data:video/mp4;base64,…) to the CDN before payment;
  /// returns {url, media_type, thumb}. Longer timeout than other calls (up to 10 MB).
  static Future<Map<String,dynamic>> uploadBannerVideo(String token, String dataUri) =>
    _post("/merchant/banners/upload-video", {"video": dataUri}, token: token, timeout: const Duration(seconds: 150));

  static Future<Map<String,dynamic>> createBannerOrder(String token, Map body) =>
    _post("/merchant/banners/order", body, token: token);

  static Future<Map<String,dynamic>> verifyBannerPayment(String token, Map body) =>
    _post("/merchant/banners/verify", body, token: token);

  static Future<Map<String,dynamic>> activateFreeBanner(String token, Map body) =>
    _post("/merchant/banners/activate-free", body, token: token);



  static Future<Map<String,dynamic>> updateMerchantBanner(String token, String bannerId, Map<String,dynamic> data) async {
    try { return Map<String,dynamic>.from(await _put("/merchant/banners/$bannerId", data, token: token)); }
    catch(e) { throw Exception(e.toString().replaceAll("Exception: ","")); }
  }

  static Future<Map<String,dynamic>> toggleMerchantBanner(String token, String bannerId) async {
    try { return Map<String,dynamic>.from(await _put("/merchant/banners/" + bannerId + "/toggle", {}, token: token)); }
    catch(e) { throw Exception(e.toString().replaceAll("Exception: ","")); }
  }

  // ══════════════════════════════════════════════
  // FULL INVOICES (banner + product + store)
  // ══════════════════════════════════════════════

  static Future<List> getFullInvoices(String token) async {
    try {
      final r = await _get("/merchant/invoices/full", token: token);
      return r is List ? r : [];
    } catch(_) { return []; }
  }

  // ── Product/Merchant methods ──────────────────────────────────────

  static Future<List> getMerchantProducts(String token) async {
    try {
      final r = await _get("/merchant/products", token: token);
      return r is List ? r : [];
    } catch(_) { return []; }
  }

  static Future<Map<String,dynamic>> updateMerchantProduct(String token, String productId, Map<String,dynamic> data) async {
    try { return Map<String,dynamic>.from(await _put("/merchant/products/$productId", data, token: token)); }
    catch(e) { throw Exception(e.toString().replaceAll("Exception: ","")); }
  }

  /// Free-slot usage and the current additional-product price. The values are a
  /// display estimate - the backend re-decides free vs paid on save / renew.
  /// [excludeId] previews the renewal of that product. Null when unavailable.
  /// The free quota is PER STORE: pass [storeId] for that store's numbers, or [excludeId]
  /// (renewal - the store is taken from that product). With neither, the backend returns a
  /// combined overview of the merchant's stores.
  static Future<Map<String,dynamic>?> getProductSlots(String token, {String? excludeId, String? storeId}) async {
    try {
      final qp = <String>[
        if (excludeId != null && excludeId.isNotEmpty) "exclude_id=${Uri.encodeComponent(excludeId)}",
        if (storeId != null && storeId.isNotEmpty) "store_id=${Uri.encodeComponent(storeId)}",
      ];
      final q = qp.isEmpty ? "" : "?${qp.join('&')}";
      pricingError = null;
      return Map<String,dynamic>.from(await _get("/merchant/products/slots$q", token: token));
    } catch (e) { _notePricing(e); return null; }
  }

  // ── Creator Collaborations ──────────────────────────────────────────────
  static Future<Map<String,dynamic>> collabOptions(String token) async =>
    Map<String,dynamic>.from(await _get("/merchant/collab/options", token: token));
  static Future<Map<String,dynamic>> collabCreateCampaign(String token, Map body) =>
    _post("/merchant/collab/campaigns", body, token: token);
  static Future<Map<String,dynamic>> collabCampaigns(String token) async =>
    Map<String,dynamic>.from(await _get("/merchant/collab/campaigns", token: token));
  static Future<Map<String,dynamic>> collabProposals(String token, String id) async =>
    Map<String,dynamic>.from(await _get("/merchant/collab/campaigns/$id/proposals", token: token));
  static Future<dynamic> collabClose(String token, String id) =>
    _put("/merchant/collab/campaigns/$id/close", {}, token: token);
  static Future<Map<String,dynamic>> influencerOpportunities(String token) async =>
    Map<String,dynamic>.from(await _get("/influencer/opportunities", token: token));
  static Future<Map<String,dynamic>> influencerOpportunity(String token, String id) async =>
    Map<String,dynamic>.from(await _get("/influencer/opportunities/$id", token: token));
  static Future<Map<String,dynamic>> influencerRespond(String token, String id, bool accept) =>
    _post("/influencer/opportunities/$id/${accept ? 'accept' : 'decline'}", {}, token: token);

  static Future<Map<String,dynamic>> createProductOrder(String token, Map body) =>
    _post("/merchant/products/order", body, token: token);

  static Future<Map<String,dynamic>> activateFreeProduct(String token, Map body) =>
    _post("/merchant/products/activate-free", body, token: token);

  static Future<Map<String,dynamic>> verifyProductPayment(String token, Map body) =>
    _post("/merchant/products/verify", body, token: token);

  static Future<Map<String,dynamic>> getProductLimit(String token) async {
    // Slot usage + limit come from the backend (Admin-configured). No local fallback number.
    try { return Map<String,dynamic>.from(await _get("/merchant/products/slots", token: token)); }
    catch(_) { return <String,dynamic>{}; }
  }

  static Future<void> deleteMerchantProduct(String token, String productId) async {
    final uri = Uri.parse("$kBaseUrl/merchant/products/$productId");
    final r = await http.delete(uri, headers: {"Authorization": "Bearer $token"})
        .timeout(const Duration(seconds: 20));
    if (r.statusCode >= 400) {
      throw Exception("Could not delete the product. Please try again.");
    }
  }

  static Future<List> getProductCards({String city = ''}) async {
    // FIX: use fetchPublicProducts (cached) instead of getPublicProducts (uncached)
    // — getPublicProducts silently swallows errors and returns [], which would
    // cause ProductViewAllPage to overwrite its initial product list with an empty list.
    return fetchPublicProducts(city: city);
  }

  static Future<Map<String,dynamic>> getUserReview(String token, String storeId) async {
    try {
      final d = await _get("/stores/$storeId/user-review", token: token);
      return d is Map ? Map<String,dynamic>.from(d) : {"review": null};
    } catch (_) {
      return {"review": null};
    }
  }

  // ── Phase 2: Product Management ──────────────────────────────────────────

  static Future<Map<String,dynamic>> setProductAvailability(
      String token, String pid, bool available) async {
    return Map<String,dynamic>.from(
        await _put("/merchant/products/$pid/availability", {"available": available}, token: token));
  }

  static Future<List<Map<String,dynamic>>> searchMerchantProducts(
      String token, {String q = "", String productType = "", String status = ""}) async {
    try {
      final params = <String>[];
      if (q.isNotEmpty) params.add("q=${Uri.encodeComponent(q)}");
      if (productType.isNotEmpty) params.add("product_type=$productType");
      if (status.isNotEmpty) params.add("status=$status");
      final qs = params.isEmpty ? "" : "?${params.join('&')}";
      final d = await _get("/merchant/products/search$qs", token: token);
      return d is List ? List<Map<String,dynamic>>.from(d.map((e) => Map<String,dynamic>.from(e))) : [];
    } catch (_) { return []; }
  }

  static Future<Map<String,dynamic>> renewProductOrder(
      String token, String pid, Map<String,dynamic> data) async {
    return Map<String,dynamic>.from(
        await _post("/merchant/products/$pid/renew", data, token: token));
  }

  static Future<Map<String,dynamic>> verifyRenewalPayment(
      String token, String pid, Map<String,dynamic> paymentData) async {
    return Map<String,dynamic>.from(
        await _post("/merchant/products/$pid/renew/verify", paymentData, token: token));
  }

  static Future<Map<String,dynamic>> bulkProductAction(
      String token, List<String> ids, String action) async {
    return Map<String,dynamic>.from(
        await _post("/merchant/products/bulk-action", {"ids": ids, "action": action}, token: token));
  }

  static Future<Map<String,dynamic>> checkProductExpiry(String token) async {
    try {
      final d = await _get("/merchant/products/expiry-check", token: token);
      return {"items": d is List ? d : []};
    } catch (_) { return {"items": []}; }
  }

  /// Product analytics for the merchant. Returns `null` when the request FAILED
  /// (network/server/auth error or an unexpected response) so the UI can show a
  /// retry state instead of misleading zeros. A real "no events yet" result is
  /// a map with zero counts.
  static Future<Map<String,dynamic>?> getProductAnalytics(
      String token, String pid) async {
    try {
      final d = await _get("/merchant/products/$pid/analytics", token: token)
          .timeout(const Duration(seconds: 20));
      return d is Map ? Map<String,dynamic>.from(d) : null;
    } catch (_) { return null; }
  }

  static Future<void> trackProductEvent(String productId, String event) async {
    try {
      await _post("/products/$productId/track", {"event": event});
    } catch (_) {}
  }

  static Future<List<Map<String,dynamic>>> getSimilarProducts(
      String pid, {int limit = 6}) async {
    try {
      final d = await _get("/products/$pid/similar?limit=$limit");
      return d is List ? List<Map<String,dynamic>>.from(d.map((e) => Map<String,dynamic>.from(e))) : [];
    } catch (_) { return []; }
  }

  static Future<List<Map<String,dynamic>>> getMoreFromStore(
      String storeId, {int limit = 20}) async {
    try {
      final d = await _get("/products/by-store/$storeId?limit=$limit");
      return d is List ? List<Map<String,dynamic>>.from(d.map((e) => Map<String,dynamic>.from(e))) : [];
    } catch (_) { return []; }
  }

  static Future<Map<String,dynamic>> adminExtendPremium(
      String token, String vid, int days) async {
    return Map<String,dynamic>.from(
        await _put("/admin/products/$vid/extend", {"days": days}, token: token));
  }

}

// ─────────────────────── PREFS ───────────────────────