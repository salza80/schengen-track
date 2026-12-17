import { runPublicPage } from './fixture';

// Cookie hints must match the complete name and value to avoid unnecessary session requests.
test('similar cookie names and values cannot activate a session or flash hint', async () => {
  const state = await runPublicPage({
    cookie: 'old_has_calculator_session=1; has_calculator_session=10; has_flash_message=11',
    status: 204
  });
  expect(state.page.hasSessionHint()).toBe(false);
  expect(state.page.hasFlashHint()).toBe(false);
  expect(state.fetch).not.toHaveBeenCalled();
});

test('session and flash hints are independent of their position among other cookies', async () => {
  const state = await runPublicPage({
    cookie: 'other=1; has_flash_message=1; has_calculator_session=1; last=2',
    status: 204
  });
  expect(state.page.hasSessionHint()).toBe(true);
  expect(state.page.hasFlashHint()).toBe(true);
  expect(state.fetch).toHaveBeenCalledTimes(1);
});
