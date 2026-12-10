// Location: auf dem Mac nicht vorgesehen (PLAN.md „Nur auf iOS“) – überall derselbe UnsupportedError.
import { UnsupportedError } from './errors.js';

export function createLocation(bridge) {
  const fail = () => { throw new UnsupportedError('Location', bridge.info().platform); };
  return {
    current: async () => fail(),
    reverseGeocode: async () => fail(),
    setAccuracyToBest: fail,
    setAccuracyToTenMeters: fail,
    setAccuracyToHundredMeters: fail,
    setAccuracyToKilometer: fail,
    setAccuracyToThreeKilometers: fail,
  };
}
