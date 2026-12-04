export interface LatLng {
  lat: number;
  lng: number;
}

const EARTH_RADIUS_M = 6_371_008.8;
const rad = (d: number) => (d * Math.PI) / 180;

export function distanceMeters(a: LatLng, b: LatLng): number {
  const dLat = rad(b.lat - a.lat);
  const dLng = rad(b.lng - a.lng);
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(rad(a.lat)) * Math.cos(rad(b.lat)) * Math.sin(dLng / 2) ** 2;
  return 2 * EARTH_RADIUS_M * Math.asin(Math.min(1, Math.sqrt(h)));
}

/**
 * Geofence test with hysteresis, so GPS jitter at the edge does not cause arrive/leave flapping.
 * Entering requires being inside the radius (allowing for accuracy up to half the radius);
 * leaving requires being clearly outside radius + buffer.
 */
export function geofenceState(
  point: LatLng & { accuracy: number },
  center: LatLng,
  radius: number,
  wasInside: boolean,
): boolean {
  const d = distanceMeters(point, center);
  const buffer = Math.max(30, Math.min(point.accuracy, radius * 0.5));
  if (wasInside) return d <= radius + buffer;
  return d + Math.min(point.accuracy, radius * 0.5) <= radius;
}

/** Deterministic, per-bubble offset so a bubble's centre never reveals the true position. */
export function obfuscatedCenter(p: LatLng, radiusM: number, seed: number): LatLng {
  const angle = (seed % 360) * (Math.PI / 180);
  const dist = radiusM * (0.25 + ((seed >>> 9) % 50) / 100);
  const dLat = (dist * Math.cos(angle)) / 111_320;
  const dLng = (dist * Math.sin(angle)) / (111_320 * Math.cos(rad(p.lat)));
  return { lat: p.lat + dLat, lng: p.lng + dLng };
}
