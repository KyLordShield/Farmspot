import 'package:latlong2/latlong.dart';

import '../models/farm_pin.dart';
import 'location_service.dart';
import 'routing_service.dart';

typedef FarmDistanceLoader =
    Future<Map<String, double>> Function(LatLng origin, List<FarmPin> farms);

class DrivingDistanceService {
  static final _router = RoutingService();
  static const unavailable = 'Driving distance unavailable';

  static Future<Map<String, double>> forFarms(
    LatLng origin,
    List<FarmPin> farms,
  ) async {
    final destinations = <LatLng, List<String>>{};
    for (final farm in farms) {
      final point = LatLng(farm.latitude, farm.longitude);
      if (farm.id.isEmpty || !_valid(point)) continue;
      (destinations[point] ??= []).add(farm.id);
    }
    if (!_valid(origin) || destinations.isEmpty) return {};

    final points = destinations.keys.toList();
    final meters = await _router.getDrivingDistances(origin, points);
    return {
      for (var i = 0; i < points.length; i++)
        if (meters[i] case final distance?)
          for (final id in destinations[points[i]]!) id: distance / 1000,
    };
  }

  static Future<double?> fromCurrentPosition(LatLng destination) async {
    if (!_valid(destination)) return null;
    final origin = await LocationService.tryBuyerPosition();
    if (origin == null || !_valid(origin)) return null;
    final meters = await _router.getDrivingDistances(origin, [destination]);
    final distance = meters.single;
    return distance == null ? null : distance / 1000;
  }

  static String label(double? km) {
    if (km == null || !km.isFinite) return unavailable;
    if (km < 1) return '${(km * 1000).round()} m by road';
    return '${km.toStringAsFixed(1)} km by road';
  }

  static bool _valid(LatLng point) =>
      point.latitude.abs() <= 90 &&
      point.longitude.abs() <= 180 &&
      (point.latitude != 0 || point.longitude != 0);
}
