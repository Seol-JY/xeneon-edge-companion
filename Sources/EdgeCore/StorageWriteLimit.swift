/// Keeps web pages from wearing out the disk through `localStorage`.
///
/// Some pages save their whole state, megabytes of it, about once a second. WebKit appends every save
/// to a log it doesn't trim while the page stays open, and on a dashboard it stays open for days.
public enum StorageWriteLimit {
  /// A script for the start of every page. The first save of a large value goes straight through.
  /// Saves of the same key within `interval` seconds are held, and only the newest is written once the
  /// interval is over, or when the page is hidden or left. Reading gives the held value. Values under
  /// `minimumLength` characters, which logins and preferences are, are never held.
  public static func script(minimumLength: Int = 16_384, interval: Double = 60) -> String {
    """
    (() => {
      const minimumLength = \(minimumLength), interval = \(Int(interval * 1000));
      let area;
      try { area = window.localStorage; } catch { return; }  // pages without an origin have none
      if (!area) return;
      const { getItem, setItem, removeItem, clear } = Storage.prototype;
      const written = new Map();  // key → the large value last written, and when
      const held = new Map();     // key → the newer value waiting
      const timers = new Map();
      const now = () => performance.now();

      const drop = key => {
        held.delete(key);
        clearTimeout(timers.get(key));
        timers.delete(key);
      };
      const forget = key => { drop(key); written.delete(key); };
      const forgetAll = () => { for (const key of [...written.keys()]) forget(key); };

      const flush = key => {
        if (!held.has(key)) return;
        const value = held.get(key), last = written.get(key);
        drop(key);
        // Changed behind this script's back, for example by `localStorage.key = …`: that one stays.
        if (getItem.call(area, key) !== last.value) { written.delete(key); return; }
        if (value === last.value) return;
        try {
          setItem.call(area, key, value);
          written.set(key, { value, at: now() });
        } catch { written.delete(key); }  // no room: the older value stays
      };
      const flushAll = () => { for (const key of [...held.keys()]) flush(key); };

      Storage.prototype.setItem = function (key, value) {
        if (this !== area || arguments.length < 2) return setItem.apply(this, arguments);
        key = String(key);
        value = String(value);
        const last = written.get(key);
        if (value.length >= minimumLength && last && now() - last.at < interval) {
          held.set(key, value);
          if (!timers.has(key)) timers.set(key, setTimeout(() => flush(key), interval - (now() - last.at)));
          return;
        }
        setItem.call(area, key, value);
        forget(key);
        if (value.length >= minimumLength) written.set(key, { value, at: now() });
      };
      Storage.prototype.getItem = function (key) {
        if (this === area && arguments.length > 0 && held.has(String(key))) return held.get(String(key));
        return getItem.apply(this, arguments);
      };
      Storage.prototype.removeItem = function (key) {
        if (this === area && arguments.length > 0) forget(String(key));
        return removeItem.apply(this, arguments);
      };
      Storage.prototype.clear = function () {
        if (this === area) forgetAll();
        return clear.apply(this, arguments);
      };

      // Another page of the same site saved or removed it since.
      window.addEventListener('storage', event => {
        if (event.storageArea !== area) return;
        if (event.key === null) forgetAll(); else forget(event.key);
      });
      window.addEventListener('pagehide', flushAll);
      document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'hidden') flushAll(); });
    })();
    """
  }
}
