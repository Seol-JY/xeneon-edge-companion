import JavaScriptCore
import Testing
@testable import EdgeCore

/// Runs the script in JavaScriptCore against a storage, clock and timers of its own.
@Suite struct StorageWriteLimitTests {
  private final class Page {
    let context = JSContext()!

    init(allowedOrigin: String? = nil) {
      run("""
        var time = 0, timers = [], nextTimer = 1, writes = 0, listeners = {}, full = false;
        var performance = { now: () => time };
        function setTimeout(f, ms) { timers.push({ id: nextTimer, at: time + ms, f }); return nextTimer++; }
        function clearTimeout(id) { timers = timers.filter(t => t.id !== id); }
        function advance(ms) {
          time += ms;
          const due = timers.filter(t => t.at <= time);
          timers = timers.filter(t => t.at > time);
          due.forEach(t => t.f());
        }
        function Storage() {
          Object.defineProperty(this, 'data', { value: new Map() });
          return new Proxy(this, {
            get(t, k, r) { return Reflect.has(t, k) ? Reflect.get(t, k, r) : t.data.get(k); },
            set(t, k, v) { if (k in Storage.prototype) return Reflect.set(t, k, v); t.data.set(k, String(v)); return true; },
            deleteProperty(t, k) { return t.data.delete(k); },
            ownKeys(t) { return ['data', ...t.data.keys()]; },
            getOwnPropertyDescriptor(t, k) { return Reflect.getOwnPropertyDescriptor(t, k) ||
              (t.data.has(k) ? { configurable: true, enumerable: true, writable: true, value: t.data.get(k) } : undefined); }
          });
        }
        Object.defineProperty(Storage.prototype, 'length', { get() { return this.data.size; } });
        Storage.prototype.key = function(i) { return [...this.data.keys()][i] ?? null; };
        Storage.prototype.getItem = function (k) { return this.data.has(String(k)) ? this.data.get(String(k)) : null; };
        Storage.prototype.setItem = function (k, v) {
          if (full) throw new Error('QuotaExceededError');
          writes++; this.data.set(String(k), String(v));
        };
        Storage.prototype.removeItem = function (k) { this.data.delete(String(k)); };
        Storage.prototype.clear = function () { this.data.clear(); };
        var localStorage = new Storage(), sessionStorage = new Storage();
        var listen = (name, f) => { listeners[name] = f; };
        var window = { localStorage, addEventListener: listen, location: { origin: 'https://dashboard.example' } };
        var document = { visibilityState: 'visible', addEventListener: listen };
        var big = c => c.repeat(100);
        var stored = k => localStorage.data.get(k);
        """)
      run(StorageWriteLimit.script(minimumLength: 100, interval: 60, allowedOrigin: allowedOrigin))
      run("localStorage = window.localStorage")
    }

    @discardableResult func run(_ script: String) -> JSValue? {
      let value = context.evaluateScript(script)
      #expect(context.exception == nil, "\(String(describing: context.exception))")
      context.exception = nil
      return value
    }

    func check(_ expression: String, sourceLocation: SourceLocation = #_sourceLocation) {
      #expect(run(expression)?.toBool() == true, "\(expression)", sourceLocation: sourceLocation)
    }
  }

  @Test func smallValuesAreWrittenEveryTime() {
    let page = Page()
    page.run("for (let i = 0; i < 10; i++) localStorage.setItem('token', 't' + i)")
    page.check("writes === 10 && stored('token') === 't9'")
  }

  @Test func aLargeValueIsWrittenOncePerInterval() {
    let page = Page()
    page.run("for (let i = 0; i < 180; i++) { localStorage.setItem('state', big(String(i % 10)) + i); advance(1000); }")
    page.check("writes <= 4 && writes >= 3")
    page.run("advance(60000)")
    page.check("stored('state').endsWith('179')")
  }

  @Test func readingGivesTheHeldValue() {
    let page = Page()
    page.run("localStorage.setItem('state', big('a')); localStorage.setItem('state', big('b'))")
    page.check("stored('state') === big('a') && localStorage.getItem('state') === big('b')")
  }

  @Test func hidingOrLeavingThePageWritesWhatIsHeld() {
    let page = Page()
    page.run("localStorage.setItem('state', big('a')); localStorage.setItem('state', big('b')); listeners.pagehide()")
    page.check("stored('state') === big('b')")
    page.run("localStorage.setItem('state', big('c')); document.visibilityState = 'hidden'; listeners.visibilitychange()")
    page.check("stored('state') === big('c') && timers.length === 0")
  }

  @Test func removedValuesStayRemoved() {
    let page = Page()
    page.run("localStorage.setItem('state', big('a')); localStorage.setItem('state', big('b')); localStorage.removeItem('state'); advance(120000)")
    page.check("localStorage.getItem('state') === null && stored('state') === undefined")
    page.run("localStorage.setItem('state', big('a')); localStorage.setItem('state', big('b')); localStorage.clear(); advance(120000)")
    page.check("localStorage.getItem('state') === null && stored('state') === undefined")
  }

  @Test func aSmallValueReplacesAHeldOne() {
    let page = Page()
    page.run("localStorage.setItem('state', big('a')); localStorage.setItem('state', big('b')); localStorage.setItem('state', 'x'); advance(120000)")
    page.check("localStorage.getItem('state') === 'x' && stored('state') === 'x'")
  }

  @Test func changesMadeElsewhereWin() {
    let page = Page()
    page.run("localStorage.setItem('state', big('a')); localStorage.setItem('state', big('b'))")
    page.run("localStorage.data.set('state', 'other page'); listeners.storage({ storageArea: localStorage, key: 'state' })")
    page.check("localStorage.getItem('state') === 'other page'")
    page.run("localStorage.setItem('state', big('a')); localStorage.setItem('state', big('b')); localStorage.data.set('state', 'direct'); advance(120000)")
    page.check("stored('state') === 'direct'")
  }

  @Test func otherStoragesAndFailuresAreLeftAlone() {
    let page = Page()
    page.run("for (let i = 0; i < 5; i++) sessionStorage.setItem('state', big('s'))")
    page.check("writes === 5")
    page.run("localStorage.setItem('state', big('a')); localStorage.setItem('state', big('b')); full = true; advance(120000)")
    page.check("stored('state') === big('a') && localStorage.getItem('state') === big('b')")
    page.run("full = false; listeners.pagehide()")
    page.check("stored('state') === big('b')")
    page.run("full = true")
    page.check("(() => { try { localStorage.setItem('new', big('n')); return false } catch { return true } })()")
  }

  @Test func propertyAndMethodReadsAgreeAndDeletionDoesNotRestoreData() {
    let page = Page()
    page.run("localStorage.setItem('state', big('a')); localStorage.state = big('b')")
    page.check("localStorage.state === big('b') && localStorage.getItem('state') === big('b') && stored('state') === big('a')")
    page.check("Object.keys(localStorage).includes('state') && Object.getOwnPropertyDescriptor(localStorage, 'state').value === big('b')")
    page.check("localStorage.length === 1 && localStorage.key(0) === 'state' && localStorage.key === localStorage.key")
    page.run("delete localStorage.state; advance(120000)")
    page.check("localStorage.getItem('state') === null && localStorage.length === 0")
  }

  @Test func prototypeCallsUseTheSamePendingValue() {
    let page = Page()
    page.run("Storage.prototype.setItem.call(localStorage, 'state', big('a')); Storage.prototype.setItem.call(localStorage, 'state', big('b'))")
    page.check("Storage.prototype.getItem.call(localStorage, 'state') === big('b')")
  }

  @Test func otherOriginsKeepNativeWrites() {
    let page = Page(allowedOrigin: "https://other.example")
    page.run("for (let i = 0; i < 10; i++) localStorage.setItem('state', big('x') + i)")
    page.check("writes === 10 && timers.length === 0")
  }

  @Test func selectedOriginBatchesWrites() {
    let page = Page(allowedOrigin: "https://dashboard.example")
    page.run("localStorage.setItem('state', big('a')); localStorage.setItem('state', big('b'))")
    page.check("writes === 1 && localStorage.getItem('state') === big('b')")
  }


  @Test func keysAndValuesKeepNativeStringConversion() {
    let page = Page()
    page.run("localStorage.setItem({ toString() { return 'state'; }, valueOf() { return 'wrong'; } }, big('a'))")
    page.check("localStorage.getItem('state') === big('a') && localStorage.getItem('wrong') === null")
    page.check("(() => { try { localStorage.setItem('state', Symbol('x')); return false; } catch { return true; } })()")
    page.check("(() => { try { localStorage.getItem(Symbol('x')); return false; } catch { return true; } })()")
  }

}
