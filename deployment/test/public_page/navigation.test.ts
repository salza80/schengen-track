import { runPublicPage } from './fixture';

// A redirect may carry presentation state, never credentials or an arbitrary destination.
test('public calculators continue to a validated private path with presentation state only', async () => {
  const result = await runPublicPage({
    cookie: 'has_calculator_session=1',
    payload: { calculator_path: '/fr/my/days' },
    plannerUrl: 'https://schengen.test/fr/days?year=2027&month=3&guest_calculation=secret&host=evil.example#today'
  });
  expect(result.fetch).toHaveBeenCalledWith('/fr/session_header?calculator_page=days', expect.anything());
  expect(result.replace).toHaveBeenCalledWith('https://schengen.test/fr/my/days?year=2027&month=3#today');
});

test('untrusted continuation URLs cannot navigate outside the expected local private routes', async () => {
  for (const calculator_path of ['https://evil.example/fr/my/visits', '//evil.example/fr/my/visits',
    'https://user:password@schengen.test/fr/my/visits', '/fr/my_details', '/fr/my/visits?redirect=evil']) {
    const result = await runPublicPage({
      cookie: 'has_calculator_session=1',
      payload: { calculator_path },
      plannerUrl: 'https://schengen.test/fr/visits'
    });
    expect(result.replace).not.toHaveBeenCalled();
  }
});
