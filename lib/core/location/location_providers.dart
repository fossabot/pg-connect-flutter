import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';

class LocationFailure implements Exception {
  const LocationFailure(this.message);
  final String message;
}

final cityLocationProvider = FutureProvider<String>((ref) async {
  if (!await Geolocator.isLocationServiceEnabled()) {
    throw const LocationFailure('Turn on location services to show PGs in your city first.');
  }
  var permission = await Geolocator.checkPermission();
  if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
  if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
    throw const LocationFailure('Location permission is off. Enable it in app settings to show local PGs first.');
  }
  final position = await Geolocator.getCurrentPosition(
    locationSettings: const LocationSettings(accuracy: LocationAccuracy.low, timeLimit: Duration(seconds: 15)),
  );
  final places = await placemarkFromCoordinates(position.latitude, position.longitude)
    .timeout(const Duration(seconds: 15));
  for (final place in places) {
    final city = place.locality?.trim();
    if (city != null && city.isNotEmpty) return city;
  }
  throw const LocationFailure('Your city could not be detected. You can search for a city instead.');
});

final openMapsProvider = Provider<Future<bool> Function(Uri)>((ref) =>
  (uri) => launchUrl(uri, mode: LaunchMode.externalApplication));

Uri propertyMapsUri(String address, String area, String city) => Uri.https(
  'www.google.com', '/maps/search/', {'api': '1', 'query': '$address, $area, $city'},
);
