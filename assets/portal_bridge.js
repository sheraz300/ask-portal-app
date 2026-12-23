(() => {
  if (window.__askPortalMobile || !window.AskPortalMobile) return;
  window.__askPortalMobile = true;

  const send = (message) => window.AskPortalMobile.postMessage(JSON.stringify(message));
  const absolute = (url) => new URL(url, location.href).href;
  const sameSite = (url) => new URL(url, location.href).origin === location.origin;

  const blobs = new Map();
  const createObjectURL = URL.createObjectURL.bind(URL);
  const revokeObjectURL = URL.revokeObjectURL.bind(URL);
  URL.createObjectURL = (blob) => {
    const url = createObjectURL(blob);
    if (blob instanceof Blob) blobs.set(url, blob);
    return url;
  };
  URL.revokeObjectURL = (url) => {
    setTimeout(() => {
      blobs.delete(url);
      revokeObjectURL(url);
    }, 120000);
  };

  const toBase64 = (blob) =>
    new Promise((resolve, reject) => {
      const reader = new FileReader();
      reader.onload = () => resolve(String(reader.result).split(',')[1] || '');
      reader.onerror = () => reject(reader.error);
      reader.readAsDataURL(blob);
    });

  const download = async (href, filename) => {
    try {
      const blob = blobs.get(href) || (await (await fetch(href)).blob());
      send({ kind: 'download', filename: filename || 'download', mime: blob.type || 'application/octet-stream', data: await toBase64(blob) });
    } catch (e) {
      send({ kind: 'error', message: 'The file could not be prepared.' });
    }
  };

  const nativeClick = HTMLAnchorElement.prototype.click;
  HTMLAnchorElement.prototype.click = function () {
    if (this.download && /^(blob:|data:)/.test(this.href)) {
      download(this.href, this.download);
      return;
    }
    return nativeClick.call(this);
  };

  window.open = (url) => {
    if (!url) return null;
    if (sameSite(url)) location.assign(absolute(url));
    else send({ kind: 'open', url: absolute(url) });
    return null;
  };

  window.close = () => {
    if (history.length > 1) history.back();
    else location.assign('/');
  };

  window.print = () => {
    const doc = document.documentElement.cloneNode(true);
    doc.querySelectorAll('script, .no-print, noscript').forEach((n) => n.remove());
    doc.querySelectorAll('link[href], img[src]').forEach((n) => {
      const attr = n.tagName === 'LINK' ? 'href' : 'src';
      n.setAttribute(attr, absolute(n.getAttribute(attr)));
    });
    send({ kind: 'print', title: document.title || 'ASK Portal', html: '<!DOCTYPE html>' + doc.outerHTML });
  };

  document.addEventListener(
    'click',
    (event) => {
      const link = event.target.closest && event.target.closest('a[href]');
      if (!link) return;
      if (link.download && /^(blob:|data:)/.test(link.href)) {
        event.preventDefault();
        download(link.href, link.download);
        return;
      }
      if (link.target === '_blank') {
        event.preventDefault();
        if (sameSite(link.href)) location.assign(link.href);
        else send({ kind: 'open', url: link.href });
      }
    },
    true,
  );
})();
