import Foundation

/// Opt-in batching for dashboard pages that repeatedly rewrite large localStorage values.
/// Pending saves cannot survive a process crash; ordinary sites should keep native storage.
public enum StorageWriteLimit {
  public static func script(minimumLength: Int = 16_384, interval: Double = 60, allowedOrigin: String? = nil) -> String {
    let origin = allowedOrigin.flatMap { try? JSONEncoder().encode($0) }.flatMap { String(data: $0, encoding: .utf8) } ?? "null"
    return """
    (() => {
      const origin = \(origin);
      if (origin !== null && window.location.origin !== origin) return;
      const minimumLength = \(max(1, minimumLength)), interval = \(Int(max(1, interval) * 1000));
      let area;
      try { area = window.localStorage; } catch { return; }
      if (!area) return;
      const descriptor = Object.getOwnPropertyDescriptor(window, 'localStorage');
      if (descriptor && !descriptor.configurable) return;
      const { getItem, setItem, removeItem, clear, key: nativeKey } = Storage.prototype;
      const written = new Map(), held = new Map(), timers = new Map();
      const now = () => performance.now();
      const text = value => {
        if (typeof value === 'symbol') throw new TypeError('Cannot convert a Symbol to a string');
        return String(value);
      };
      let facade, failed = false;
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
        clearTimeout(timers.get(key));
        timers.delete(key);
        if (getItem.call(area, key) !== last.value) { forget(key); return; }
        if (value === last.value) { drop(key); return; }
        try {
          setItem.call(area, key, value);
          drop(key);
          written.set(key, { value, at: now() });
        } catch (error) {
          // Keep the newest readable value. Stop delaying further writes so native failures reach
          // the page; retry this held value on its next hide/navigation instead of silently losing it.
          failed = true;
          globalThis.console?.warn('EdgeCompanion could not save pending localStorage data', error);
        }
      };
      const flushAll = () => { for (const key of [...held.keys()]) flush(key); };
      const isArea = value => value === area || value === facade;
      const writes = function (key, value) {
        if (!isArea(this) || arguments.length < 2) return setItem.apply(isArea(this) ? area : this, arguments);
        // Use WebIDL's string conversion, which rejects Symbols.
        key = text(key);
        value = text(value);
        const last = written.get(key);
        if (!failed && value.length >= minimumLength && last && now() - last.at < interval) {
          held.set(key, value);
          if (!timers.has(key)) timers.set(key, setTimeout(() => flush(key), interval - (now() - last.at)));
          return;
        }
        setItem.call(area, key, value);
        forget(key);
        if (value.length >= minimumLength) written.set(key, { value, at: now() });
      };
      const reads = function (key) {
        if (!isArea(this) || arguments.length < 1) return getItem.apply(isArea(this) ? area : this, arguments);
        key = text(key);
        return held.has(key) ? held.get(key) : getItem.call(area, key);
      };
      const removes = function (key) {
        if (!isArea(this) || arguments.length < 1) return removeItem.apply(isArea(this) ? area : this, arguments);
        key = text(key);
        removeItem.call(area, key);
        forget(key);
      };
      const clears = function () {
        if (!isArea(this)) return clear.apply(this, arguments);
        clear.call(area);
        forgetAll();
      };
      // A Storage proxy preserves property-style access too. New keys are saved immediately, so
      // length and enumeration remain native; only existing keys can have a pending value.
      facade = new Proxy(area, {
        get(target, property) {
          if (typeof property === 'string' && held.has(property) && !(property in Storage.prototype)) return held.get(property);
          return Reflect.get(target, property, target);
        },
        set(target, property, value) {
          if (typeof property !== 'string' || property in Storage.prototype) return Reflect.set(target, property, value, target);
          writes.call(area, property, value);
          return true;
        },
        deleteProperty(target, property) {
          const result = Reflect.deleteProperty(target, property);
          if (result && typeof property === 'string') forget(property);
          return result;
        },
        defineProperty(target, property, attributes) {
          // Keep WebKit's own descriptor validation and only forget once it succeeds.
          const result = Reflect.defineProperty(target, property, attributes);
          if (result && typeof property === 'string') forget(property);
          return result;
        },
        getOwnPropertyDescriptor(target, property) {
          const result = Reflect.getOwnPropertyDescriptor(target, property);
          return result && result.configurable && held.has(property) ? { ...result, value: held.get(property) } : result;
        }
      });
      // Install only if the page's storage property can be replaced. Other Storage instances keep
      // native behaviour; borrowed prototype methods also work with the facade.
      try { Object.defineProperty(window, 'localStorage', { configurable: true, enumerable: descriptor?.enumerable ?? true, get: () => facade }); }
      catch { return; }
      Storage.prototype.setItem = writes;
      Storage.prototype.getItem = reads;
      Storage.prototype.removeItem = removes;
      Storage.prototype.clear = clears;
      Storage.prototype.key = function () { return nativeKey.apply(isArea(this) ? area : this, arguments); };
      window.addEventListener('storage', event => {
        if (!isArea(event.storageArea)) return;
        if (event.key === null) forgetAll(); else forget(event.key);
      });
      window.addEventListener('pagehide', flushAll);
      document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'hidden') flushAll(); });
    })();
    """
  }
}
