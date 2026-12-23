import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';

import 'utils/location_helper.dart';
import 'utils/distance_calculator.dart';
import 'services/api_client.dart';
import 'config/screen_ids.dart';
import 'utils/analytics_logger.dart';
import 'errors/error_views.dart';
import 'widgets/content_width.dart';

class NearbyRestaurantsScreen extends StatefulWidget {
  const NearbyRestaurantsScreen({super.key});

  @override
  State<NearbyRestaurantsScreen> createState() => _NearbyRestaurantsScreenState();
}

class _NearbyRestaurantsScreenState extends State<NearbyRestaurantsScreen> {
  bool _isLoading = true;
  Object? _error;
  bool _requiresLogin = false;
  List<Map<String, dynamic>> _restaurants = [];

  @override
  void initState() {
    super.initState();
    AnalyticsLogger.logScreen(ScreenIds.storeNearby);
    fetchNearbyRestaurants();
  }

  Future<void> fetchNearbyRestaurants() async {
    try {
      setState(() {
        _isLoading = true;
        _error = null;
        _requiresLogin = false;
      });

      final prefs = await SharedPreferences.getInstance();
      final foodNames = prefs.getStringList('recommended_foods') ?? [];

      final position = await LocationHelper.getLatLon();
      final pos = position ?? LocationHelper.getDefaultLatLon();

      final response = await http.post(
        Uri.parse('${ApiClient.baseUrl}/restaurants/get-nearby-restaurants/'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'food_names': foodNames,
          'latitude': pos['lat'],
          'longitude': pos['lon'],
        }),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
        final restList = (data['restaurants'] as List<dynamic>? ?? const [])
            .map<Map<String, dynamic>>((item) => Map<String, dynamic>.from(item as Map))
            .toList();

        final userLat = pos['lat'] as double;
        final userLon = pos['lon'] as double;

        _restaurants = restList.map<Map<String, dynamic>>((r) {
          final restLat = double.tryParse(r['y']?.toString() ?? '') ?? userLat;
          final restLon = double.tryParse(r['x']?.toString() ?? '') ?? userLon;
          final distance = DistanceCalculator.haversine(userLat, userLon, restLat, restLon);
          return {
            'name': r['name'] ?? '이름 없음',
            'road_address': r['road_address'] ?? '주소 정보 없음',
            'category_1': r['category_1'] ?? '카테고리 정보 없음',
            'category_2': r['category_2'] ?? '카테고리 정보 없음',
            'distance': distance,
          };
        }).toList();
      } else if (_isReloginRequiredResponse(response)) {
        if (!mounted) return;
        setState(() {
          _restaurants = [];
          _requiresLogin = true;
          _error = null;
        });
        return;
      } else {
        throw ApiHttpException(response.statusCode, response.body);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _restaurants = [];
        _error = e;
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        foregroundColor: Colors.black87,
        title: const Text('주변 맛집'),
      ),
      body: ContentWidth(child: _buildBody()),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_requiresLogin) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(
            height: MediaQuery.of(context).size.height * 0.45,
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.lock_outline,
                    size: 48,
                    color: Color(0xFF312E81),
                  ),
                  const SizedBox(height: 12),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 24.0),
                    child: Text(
                      '세션이 만료되어 로그인이 필요해요.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 16),
                    ),
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: () {
                      Navigator.of(context).pushNamed('/login');
                    },
                    child: const Text('카카오로 로그인'),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    }

    final error = _error;
    if (error != null) {
      return ErrorScreen(
        screen: ScreenIds.storeNearby,
        error: error,
        onRetry: fetchNearbyRestaurants,
      );
    }

    if (_restaurants.isEmpty) {
      return const Center(child: Text('주변 맛집이 없습니다.'));
    }

    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: _restaurants.length,
      separatorBuilder: (_, __) => const SizedBox(height: 16),
      itemBuilder: (context, index) {
        final restaurant = _restaurants[index];
        final distance = restaurant['distance'];
        final distanceText = distance is num
            ? '거리: ${distance.toStringAsFixed(2)} km'
            : '거리 정보 없음';

        return Card(
          elevation: 2,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: ListTile(
            title: Text(restaurant['name'] ?? '이름 없음'),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 4),
                Text(
                  restaurant['road_address'] ?? '주소 정보 없음',
                  style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
                ),
                const SizedBox(height: 4),
                Text(
                  distanceText,
                  style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
                ),
                const SizedBox(height: 4),
                Text(
                  restaurant['category_2'] ?? '카테고리 정보 없음',
                  style: const TextStyle(fontSize: 12, color: Color(0xFF4B5563)),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  bool _isReloginRequiredResponse(http.Response response) {
    if (response.statusCode != 401) return false;
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map<String, dynamic>) {
        final code = decoded['code']?.toString();
        final reloginRequired = decoded['relogin_required'] == true;
        if (reloginRequired || code == 'kakao_token_expired') {
          return true;
        }
      }
    } catch (_) {}
    // 401 응답은 기본적으로 로그인 필요 상태로 간주
    return true;
  }
}
