import { runPublicPage } from './fixture';

// A missing session or sanitizer must leave a usable login menu without inserting untrusted HTML.
test('existing sessions install the sanitized menu and session CSRF token', async () => {
  const result = await runPublicPage({ cookie: 'has_calculator_session=1' });
  expect(result.fetch).toHaveBeenCalledWith('/fr/session_header', { credentials: 'same-origin', cache: 'no-store' });
  expect(result.sanitize).toHaveBeenCalledWith('Personal menu', expect.objectContaining({ RETURN_DOM_FRAGMENT: true }));
  expect(result.menu.textContent).toBe('Personal menu');
  expect(result.meta['meta[name="csrf-token"]'].content).toBe('session-token');
  expect(result.installToken).toHaveBeenCalledWith({ param: 'authenticity_token', token: 'session-token' });

  const stale = await runPublicPage({ cookie: 'has_calculator_session=1', status: 204 });
  expect(stale.fetch).toHaveBeenCalledTimes(1);
  expect(stale.menu.textContent).toBe('Log in');
  expect(stale.sanitize).not.toHaveBeenCalled();
  expect(stale.installToken).not.toHaveBeenCalled();
});

test.each([false, 'unsupported'] as const)('unavailable sanitizer (%s) keeps the generic menu and renders text notices', async sanitizer => {
  const result = await runPublicPage({
    cookie: 'has_calculator_session=1', sanitizer,
    payload: {
      html: '<li onclick="alert(1)">Untrusted menu</li>',
      messages: [{ type: 'notice', text: 'Still displayed safely' }]
    }
  });
  expect(result.menu.textContent).toBe('Log in');
  expect(result.sanitize).not.toHaveBeenCalled();
  expect(result.notices.textContent).toBe('Still displayed safely');
});
