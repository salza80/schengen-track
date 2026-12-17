import * as fs from 'fs';
import * as path from 'path';
import * as vm from 'vm';

// Run the actual modules together. Stub transport and markup here, and test the
// real browser, cookies and DOMPurify in src/test/integration/public_page.
const script = ['context', 'navigation', 'user_menu', 'planner_loading', 'session'].map(file => fs.readFileSync(
  path.join(__dirname, '../../../src/app/assets/javascripts/public_page', file + '.js'),
  'utf8'
)).join('\n');

class ElementStub {
  children: ElementStub[] = [];
  get childNodes() { return this.children; }
  attributes: Record<string, string> = {};
  className = '';
  id = '';
  type = '';
  dataset: Record<string, string> = {};
  private text = '';

  constructor(public tagName: string) {}
  set innerHTML(_html: string) { throw new Error('Raw HTML must not be inserted'); }
  set textContent(text: string) { this.text = text; this.children = []; }
  get textContent(): string { return this.text + this.children.map(child => child.textContent).join(''); }
  setAttribute(name: string, value: string) { this.attributes[name] = value; }
  appendChild(child: ElementStub) { this.children.push(child); }
  replaceChildren(...nodes: ElementStub[]) {
    this.text = '';
    this.children = nodes.flatMap(node => node.tagName === '#fragment' ? node.children : [node]);
  }
  querySelector() { return null; }
  querySelectorAll() { return []; }
}

interface PageOptions {
  cookie?: string;
  status?: number;
  offline?: boolean;
  payload?: Record<string, unknown>;
  sanitizer?: boolean | 'unsupported';
  plannerUrl?: string;
  onContinuation?: () => void;
}

export async function runPublicPage({
  cookie = '', status = 200, offline = false, sanitizer = true, plannerUrl, onContinuation,
  payload = { html: 'Personal menu', csrf_token: 'session-token', messages: [] }
}: PageOptions) {
  const pageUrl = plannerUrl ?? 'https://schengen.test/fr/about';
  const menu = new ElementStub('UL');
  const login = new ElementStub('LI');
  login.textContent = 'Log in';
  menu.appendChild(login);
  menu.dataset.sessionHeaderUrl = '/fr/session_header';
  const notices = new ElementStub('DIV');
  const meta: Record<string, any> = {};
  const fetch = jest.fn(async () => {
    if (offline) throw new Error('offline');
    return { status, ok: status === 200, json: async () => payload };
  });
  const installToken = jest.fn((data: any) => {
    meta['meta[name="csrf-token"]'] = { content: data.token };
  });
  const sanitize = jest.fn((html: string) => {
    const fragment = new ElementStub('#fragment');
    const item = new ElementStub('LI');
    item.textContent = html;
    fragment.appendChild(item);
    return fragment;
  });
  const currentUrl = new URL(pageUrl);
  const replace = jest.fn();
  const reload = jest.fn();
  const listeners: Record<string, Function> = {};
  const dataset: Record<string, string> = { publicCalculatorPage: String(Boolean(plannerUrl)) };
  const page = vm.runInNewContext(script + '\nwindow.PublicPage', {
    window: {
      addEventListener: (name: string, handler: Function) => { listeners[name] = handler; },
      CustomEvent: class { constructor(public type: string) {} },
      location: { href: currentUrl.href, origin: currentUrl.origin, pathname: currentUrl.pathname,
        search: currentUrl.search, hash: currentUrl.hash, replace, reload },
      DOMPurify: sanitizer ? { sanitize, isSupported: sanitizer !== 'unsupported' } : undefined,
      CsrfBootstrap: { installToken }
    },
    document: {
      cookie, readyState: 'complete',
      body: { dataset },
      addEventListener: (name: string, handler: Function) => { listeners[name] = handler; },
      dispatchEvent: (event: Event) => listeners[event.type]?.(event),
      querySelectorAll: () => [],
      getElementById: (id: string) => id === 'public-user-menu' ? menu : id === 'public-notices' ? notices : null,
      createElement: (tag: string) => new ElementStub(tag.toUpperCase()),
      createDocumentFragment: () => new ElementStub('#fragment')
    },
    URL,
    URLSearchParams,
    fetch
  });
  if (onContinuation) page.onContinuation(onContinuation);
  await new Promise(resolve => setImmediate(resolve));
  return { page, menu, notices, meta, fetch, installToken, sanitize, replace, reload, listeners, dataset };
}
