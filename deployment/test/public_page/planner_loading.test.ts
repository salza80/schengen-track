import { runPublicPage } from './fixture';

// Opening Add Travel too early can show the anonymous dialog just before the private redirect.
test('an anonymous planner can open immediately without waiting for a header request', async () => {
  const openTrip = jest.fn();
  const state = await runPublicPage({
    status: 204,
    plannerUrl: 'https://schengen.test/fr/visits',
    onContinuation: openTrip
  });
  expect(openTrip).toHaveBeenCalledTimes(1);
  expect(state.fetch).not.toHaveBeenCalled();
});

test('an expired session releases the pending action on the public planner', async () => {
  const openTrip = jest.fn();
  const state = await runPublicPage({
    cookie: 'has_calculator_session=1',
    status: 204,
    plannerUrl: 'https://schengen.test/fr/visits',
    onContinuation: openTrip
  });
  expect(openTrip).toHaveBeenCalledTimes(1);
  expect(state.replace).not.toHaveBeenCalled();
});

test('a validated redirect leaves the action for the private planner', async () => {
  const openTrip = jest.fn();
  const state = await runPublicPage({
    cookie: 'has_calculator_session=1',
    payload: { calculator_path: '/fr/my/visits' },
    plannerUrl: 'https://schengen.test/fr/visits?open=trip',
    onContinuation: openTrip
  });
  expect(openTrip).not.toHaveBeenCalled();
  expect(state.replace).toHaveBeenCalledWith('https://schengen.test/fr/my/visits?open=trip');
});
