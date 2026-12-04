export type Tier = 'free' | 'plus' | 'pro' | 'premier';

export interface Entitlements {
  /** Days of location history members of the user's circles can see. */
  historyDays: number;
  /** Max number of places per circle with arrival/departure alerts. */
  placeAlerts: number;
  /** Max circle size. */
  circleMembers: number;
  crashDetection: boolean;
  driverReports: boolean;
  emergencyDispatch: boolean;
  roadsideAssistance: boolean;
  identityProtection: boolean;
  smsToEmergencyContacts: boolean;
}

// Mirrors the family-safety market's usual free / silver / gold / platinum ladder.
export const ENTITLEMENTS: Record<Tier, Entitlements> = {
  free: {
    historyDays: 2, placeAlerts: 2, circleMembers: 10, crashDetection: false, driverReports: false,
    emergencyDispatch: false, roadsideAssistance: false, identityProtection: false, smsToEmergencyContacts: true,
  },
  plus: {
    historyDays: 7, placeAlerts: 50, circleMembers: 20, crashDetection: true, driverReports: false,
    emergencyDispatch: false, roadsideAssistance: false, identityProtection: true, smsToEmergencyContacts: true,
  },
  pro: {
    historyDays: 30, placeAlerts: 100, circleMembers: 30, crashDetection: true, driverReports: true,
    emergencyDispatch: true, roadsideAssistance: true, identityProtection: true, smsToEmergencyContacts: true,
  },
  premier: {
    historyDays: 30, placeAlerts: 100, circleMembers: 50, crashDetection: true, driverReports: true,
    emergencyDispatch: true, roadsideAssistance: true, identityProtection: true, smsToEmergencyContacts: true,
  },
};

export function effectiveTier(tier: Tier, expiresAt: Date | null): Tier {
  if (tier === 'free') return tier;
  if (expiresAt && expiresAt.getTime() < Date.now()) return 'free';
  return tier;
}

/** Circle-level benefits follow the best tier held by any circle admin (a "family plan"). */
export function bestTier(tiers: Tier[]): Tier {
  const order: Tier[] = ['free', 'plus', 'pro', 'premier'];
  return tiers.reduce<Tier>((best, t) => (order.indexOf(t) > order.indexOf(best) ? t : best), 'free');
}
