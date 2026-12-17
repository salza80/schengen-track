import { runPublicPage } from './fixture';

// Only session or flash hints should trigger a request. History restoration must not issue it twice.
test('anonymous visitors keep the public menu without requesting session state', async () => {
  for (const cookie of ['', '_schengen_track_session=legacy', 'has_calculator_session=0; has_flash_message=0']) {
    const result = await runPublicPage({ cookie, status: 204 });
    expect(result.menu.textContent).toBe('Log in');
    expect(result.fetch).not.toHaveBeenCalled();
    expect(result.installToken).not.toHaveBeenCalled();
  }
});

test('network failures leave usable public navigation', async () => {
  expect((await runPublicPage({ cookie: 'has_calculator_session=1', offline: true })).menu.textContent).toBe('Log in');
});

test('flash-only responses render dismissible notice and alert text', async () => {
  const payload = '<img src=x onerror="alert(1)"> & <script>alert(2)</script>';
  const result = await runPublicPage({ cookie: 'has_flash_message=1', payload: { messages: [
    { type: 'notice', text: payload }, { type: 'alert', text: 'Account deleted' },
    { type: 'unknown', text: 'Ignored' }, { type: 'notice', text: {} }
  ] } });
  expect(result.fetch).toHaveBeenCalledTimes(1);
  expect(result.notices.children).toHaveLength(2);
  const [notice, alert] = result.notices.children;
  expect(notice.textContent).toBe(payload);
  expect(notice.className).toContain('alert-success');
  expect(alert.textContent).toBe('Account deleted');
  expect(alert.className).toContain('alert-warning');
  expect(notice.children).toHaveLength(1);
  expect(notice.children[0].attributes['data-bs-dismiss']).toBe('alert');
  expect(result.menu.textContent).toBe('Log in');
  expect(result.sanitize).not.toHaveBeenCalled();
  expect(result.meta).toEqual({});
});

test('legacy HTML notices are never inserted', async () => {
  const result = await runPublicPage({ cookie: 'has_flash_message=1', payload: { notice_html: '<img src=x onerror="alert(1)">' } });
  expect(result.notices.textContent).toBe('');
  expect(result.menu.textContent).toBe('Log in');
});

test('restoring a public planner with a session reloads without a second header request', async () => {
  const state = await runPublicPage({
    cookie: 'has_calculator_session=1',
    payload: { calculator_path: '/fr/my/days' },
    plannerUrl: 'https://schengen.test/fr/days'
  });
  state.listeners.pageshow({ persisted: true });
  expect(state.reload).toHaveBeenCalledTimes(1);
  expect(state.fetch).toHaveBeenCalledTimes(1);
});

test('a calendar personalised in place revalidates on history restoration even after logout', async () => {
  const state = await runPublicPage({ status: 204 });
  state.dataset.privateCalendar = 'true';
  state.listeners.pageshow({ persisted: false });
  expect(state.reload).not.toHaveBeenCalled();
  state.listeners.pageshow({ persisted: true });
  expect(state.reload).toHaveBeenCalledTimes(1);
  expect(state.fetch).not.toHaveBeenCalled();
});
