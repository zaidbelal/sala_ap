import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' as gmaps;
import 'package:wissal/core/constants/app_adaptive_colors.dart';
import 'package:wissal/core/constants/app_colors.dart';
import 'driver_actions_helper.dart';

/// خريطة مسار التوصيل المجمّعة للسائق — تعرض جميع الطلبات النشطة مرتبة حسب الأقرب
class DriverRouteMapSheet extends StatefulWidget {
  final List<Map<String, dynamic>> orders;
  final void Function(String orderId, Map<String, dynamic> data) onOpenOrder;

  const DriverRouteMapSheet({
    super.key,
    required this.orders,
    required this.onOpenOrder,
  });

  static Future<void> show(
    BuildContext context, {
    required List<Map<String, dynamic>> orders,
    required void Function(String orderId, Map<String, dynamic> data)
        onOpenOrder,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => DriverRouteMapSheet(
        orders: orders,
        onOpenOrder: onOpenOrder,
      ),
    );
  }

  @override
  State<DriverRouteMapSheet> createState() => _DriverRouteMapSheetState();
}

class _DriverRouteMapSheetState extends State<DriverRouteMapSheet> {
  final Completer<gmaps.GoogleMapController> _mapCtrl = Completer();
  gmaps.LatLng? _driverPos;
  bool _locating = false;

  @override
  void initState() {
    super.initState();
    _tryFetchDriverPos();
  }

  Future<void> _tryFetchDriverPos() async {
    setState(() => _locating = true);
    try {
      final perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.always ||
          perm == LocationPermission.whileInUse) {
        final pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.medium,
            timeLimit: Duration(seconds: 6),
          ),
        );
        if (mounted) {
          setState(
              () => _driverPos = gmaps.LatLng(pos.latitude, pos.longitude));
        }
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  double _haversineKm(double lat1, double lng1, double lat2, double lng2) {
    const r = 6371.0;
    final dLat = (lat2 - lat1) * math.pi / 180.0;
    final dLng = (lng2 - lng1) * math.pi / 180.0;
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1 * math.pi / 180.0) *
            math.cos(lat2 * math.pi / 180.0) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    return r * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  List<_RouteStop> _buildSortedStops() {
    final stops = <_RouteStop>[];
    for (final order in widget.orders) {
      final lat = (order['latitude'] as num?)?.toDouble();
      final lng = (order['longitude'] as num?)?.toDouble();
      double? distKm;
      if (_driverPos != null && lat != null && lng != null) {
        distKm = _haversineKm(
            _driverPos!.latitude, _driverPos!.longitude, lat, lng);
      }
      stops.add(_RouteStop(order: order, lat: lat, lng: lng, distanceKm: distKm));
    }

    if (_driverPos != null) {
      stops.sort((a, b) {
        if (a.distanceKm == null && b.distanceKm == null) return 0;
        if (a.distanceKm == null) return 1;
        if (b.distanceKm == null) return -1;
        return a.distanceKm!.compareTo(b.distanceKm!);
      });
    }
    return stops;
  }

  @override
  Widget build(BuildContext context) {
    final stops = _buildSortedStops();
    final withCoords = stops.where((s) => s.lat != null && s.lng != null).toList();
    final initialTarget = _driverPos ??
        (withCoords.isNotEmpty
            ? gmaps.LatLng(withCoords.first.lat!, withCoords.first.lng!)
            : const gmaps.LatLng(15.3694, 44.1910));

    final markers = <gmaps.Marker>{
      for (int i = 0; i < withCoords.length; i++)
        gmaps.Marker(
          markerId: gmaps.MarkerId(
              withCoords[i].order['id']?.toString() ?? 'stop_$i'),
          position: gmaps.LatLng(withCoords[i].lat!, withCoords[i].lng!),
          infoWindow: gmaps.InfoWindow(
            title:
                '${i + 1}. ${withCoords[i].order['store_name'] ?? withCoords[i].order['merchant_name'] ?? 'عميل'}',
            snippet: withCoords[i].distanceKm != null
                ? '${withCoords[i].distanceKm!.toStringAsFixed(1)} كم'
                : (withCoords[i].order['delivery_address']?.toString() ?? ''),
          ),
        ),
    };

    return Container(
      height: MediaQuery.of(context).size.height * 0.9,
      decoration: BoxDecoration(
        color: context.bgCard,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(
        children: [
          const SizedBox(height: 10),
          Container(
            width: 42,
            height: 4,
            decoration: BoxDecoration(
              color: context.borderColor,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 10),
            child: Row(
              children: [
                const Icon(Icons.route_rounded, color: AppColors.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'خريطة مسار التوصيل (${stops.length})',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: context.textPrimary,
                        ),
                      ),
                      Text(
                        _driverPos != null
                            ? 'مرتبة من الأقرب لموقعك الحالي'
                            : (_locating
                                ? 'جاري تحديد موقعك لترتيب المسار...'
                                : 'اضغط على أي نقطة لبدء الملاحة'),
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 11,
                          color: context.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: Icon(Icons.close_rounded, color: context.textPrimary),
                ),
              ],
            ),
          ),
          SizedBox(
            height: MediaQuery.of(context).size.height * 0.38,
            child: gmaps.GoogleMap(
              initialCameraPosition: gmaps.CameraPosition(
                target: initialTarget,
                zoom: 13.5,
              ),
              myLocationEnabled: _driverPos != null,
              myLocationButtonEnabled: _driverPos != null,
              markers: markers,
              onMapCreated: (c) {
                if (!_mapCtrl.isCompleted) _mapCtrl.complete(c);
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
            child: Row(
              children: [
                Text(
                  'محطات التوصيل',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: context.textPrimary,
                  ),
                ),
                const Spacer(),
                Text(
                  '${withCoords.length}/${stops.length} بإحداثيات',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 11,
                    color: context.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.separated(
              padding: EdgeInsets.fromLTRB(
                  16, 4, 16, 16 + MediaQuery.of(context).padding.bottom),
              itemCount: stops.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final stop = stops[index];
                final order = stop.order;
                final orderId = order['id']?.toString() ?? '';
                final name = order['store_name'] ??
                    order['merchant_name'] ??
                    order['customer_name'] ??
                    'عميل';
                final addr = order['delivery_address']?.toString() ?? '';
                return Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: context.bgInput,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: context.borderColor),
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 15,
                        backgroundColor: AppColors.primary,
                        child: Text(
                          '${index + 1}',
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: GestureDetector(
                          onTap: () {
                            Navigator.pop(context);
                            widget.onOpenOrder(orderId, order);
                          },
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name.toString(),
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: context.textPrimary,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Row(
                                children: [
                                  if (stop.distanceKm != null) ...[
                                    Text(
                                      '${stop.distanceKm!.toStringAsFixed(1)} كم',
                                      style: const TextStyle(
                                        fontFamily: 'Cairo',
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.primary,
                                      ),
                                    ),
                                    if (addr.isNotEmpty) const Text(' • '),
                                  ],
                                  if (addr.isNotEmpty)
                                    Expanded(
                                      child: Text(
                                        addr,
                                        style: TextStyle(
                                          fontFamily: 'Cairo',
                                          fontSize: 11,
                                          color: context.textSecondary,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        tooltip: 'ملاحة GPS',
                        onPressed: () async {
                          if (stop.lat != null &&
                              stop.lng != null &&
                              _mapCtrl.isCompleted) {
                            final ctrl = await _mapCtrl.future;
                            ctrl.animateCamera(
                              gmaps.CameraUpdate.newLatLngZoom(
                                gmaps.LatLng(stop.lat!, stop.lng!),
                                16,
                              ),
                            );
                          }
                          if (context.mounted) {
                            await DriverActionsHelper.launchGpsNavigation(
                              context,
                              lat: stop.lat,
                              lng: stop.lng,
                              address: addr,
                            );
                          }
                        },
                        icon: const Icon(Icons.navigation_rounded,
                            color: AppColors.primary),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _RouteStop {
  final Map<String, dynamic> order;
  final double? lat;
  final double? lng;
  final double? distanceKm;

  const _RouteStop({
    required this.order,
    this.lat,
    this.lng,
    this.distanceKm,
  });
}
