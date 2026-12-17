// DOMPurify strips targets. Restore only safe new-tab links, never form targets
// or arbitrary browsing context names from the response.
App.htmlFragment = function(html) {
  var fragment = window.DOMPurify.sanitize(html, { USE_PROFILES: { html: true }, RETURN_DOM_FRAGMENT: true });
  fragment.querySelectorAll('a[href]').forEach(function(link) {
    var external = (link.protocol === 'https:' || link.protocol === 'http:') && link.origin !== window.location.origin;
    if (external || link.relList.contains('noopener')) {
      link.target = '_blank';
      link.relList.add('noopener', 'noreferrer');
    }
  });
  return fragment;
};
