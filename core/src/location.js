// Location wie in Scriptable (sys.location, sys.geocode; Fähigkeit location).

export function createLocation(bridge) {
  let accuracy = 'best';
  const set = (a) => () => { accuracy = a; };
  return {
    current: () => bridge.call('sys.location', { accuracy }),
    async reverseGeocode(latitude, longitude, locale = null) {
      const r = await bridge.call('sys.geocode', { latitude: Number(latitude), longitude: Number(longitude), locale: locale ? String(locale) : null });
      return r.placemarks;
    },
    setAccuracyToBest: set('best'),
    setAccuracyToTenMeters: set('tenMeters'),
    setAccuracyToHundredMeters: set('hundredMeters'),
    setAccuracyToKilometer: set('kilometer'),
    setAccuracyToThreeKilometers: set('threeKilometers'),
  };
}
