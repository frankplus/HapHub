import { fileIo as fs } from '@kit.CoreFileKit';

interface CacheEntry {
  key: string;
  value: string;
  updated: number;
}

interface CacheFile {
  version: number;
  entries: CacheEntry[];
}

interface CacheValue {
  value: string;
  updated: number;
}

// Translations of unchanged strings stay valid for a long time; the TTL and the
// size cap only keep the cache from growing forever.
const CACHE_TTL_MS: number = 30 * 24 * 60 * 60 * 1000;
const MAX_CACHE_ENTRIES: number = 5000;
const SAVE_DELAY_MS: number = 800;
const CACHE_VERSION: number = 1;

function hex8(value: number): string {
  const hex: string = (value >>> 0).toString(16);
  return '00000000'.slice(hex.length) + hex;
}

/** Two 32-bit hashes form a compact 64-bit key for one source string. */
function hashKey(scope: string, source: string): string {
  const text: string = `${scope}\n${source}`;
  let h1: number = 0x811c9dc5;
  let h2: number = 0x9e3779b9;
  for (let i = 0; i < text.length; i++) {
    const code: number = text.charCodeAt(i);
    h1 ^= code & 0xff;
    h1 = Math.imul(h1, 16777619);
    h1 ^= (code >>> 8) & 0xff;
    h1 = Math.imul(h1, 16777619);
    h2 = Math.imul(h2 ^ code, 2654435761);
    h2 = (h2 << 13) | (h2 >>> 19);
  }
  return hex8(h1) + hex8(h2);
}

/**
 * Disk-backed translation memory shared by the WebView and native screens.
 * Keys include the engine scope, so changing provider/model starts a new
 * namespace, and the source text hash changes automatically when a page changes.
 */
class TranslationCache {
  private entries: Map<string, CacheValue> = new Map<string, CacheValue>();
  private path: string = '';
  private dirty: boolean = false;
  private saveTimer: number = -1;

  init(filesDir: string): void {
    this.path = `${filesDir}/translation_cache.json`;
    this.load();
  }

  private load(): void {
    this.entries.clear();
    this.dirty = false;
    if (!this.path) {
      return;
    }
    try {
      if (!fs.accessSync(this.path)) {
        return;
      }
      const raw: string = fs.readTextSync(this.path);
      const parsed: CacheFile = JSON.parse(raw) as CacheFile;
      const list: CacheEntry[] = parsed.entries;
      if (!Array.isArray(list)) {
        return;
      }
      for (let i = 0; i < list.length; i++) {
        const entry: CacheEntry = list[i];
        if (entry && typeof entry.key === 'string' && typeof entry.value === 'string' &&
          entry.value.length > 0 && typeof entry.updated === 'number') {
          this.entries.set(entry.key, { value: entry.value, updated: entry.updated });
        }
      }
      if (this.prune()) {
        this.dirty = true;
        this.scheduleSave();
      }
    } catch {
      // A corrupt or unreadable cache is simply ignored.
      this.entries.clear();
    }
  }

  private prune(): boolean {
    let removed: boolean = false;
    const now: number = Date.now();
    const expired: string[] = [];
    this.entries.forEach((value: CacheValue, key: string) => {
      if (now - value.updated > CACHE_TTL_MS) {
        expired.push(key);
      }
    });
    for (let i = 0; i < expired.length; i++) {
      this.entries.delete(expired[i]);
      removed = true;
    }
    if (this.entries.size > MAX_CACHE_ENTRIES) {
      const keys: string[] = [];
      this.entries.forEach((_value: CacheValue, key: string) => {
        keys.push(key);
      });
      keys.sort((a: string, b: string) => {
        const ta: number = this.entries.get(a)?.updated ?? 0;
        const tb: number = this.entries.get(b)?.updated ?? 0;
        return ta - tb;
      });
      const removeCount: number = this.entries.size - MAX_CACHE_ENTRIES;
      for (let i = 0; i < removeCount; i++) {
        this.entries.delete(keys[i]);
        removed = true;
      }
    }
    return removed;
  }

  get(scope: string, source: string): string | undefined {
    const key: string = hashKey(scope, source);
    const entry: CacheValue | undefined = this.entries.get(key);
    if (!entry) {
      return undefined;
    }
    if (Date.now() - entry.updated > CACHE_TTL_MS) {
      this.entries.delete(key);
      this.dirty = true;
      this.scheduleSave();
      return undefined;
    }
    return entry.value;
  }

  set(scope: string, source: string, translation: string): void {
    if (!translation) {
      return;
    }
    const key: string = hashKey(scope, source);
    const existing: CacheValue | undefined = this.entries.get(key);
    if (existing && existing.value === translation) {
      return;
    }
    this.entries.set(key, { value: translation, updated: Date.now() });
    this.dirty = true;
    this.scheduleSave();
  }

  private scheduleSave(): void {
    if (!this.path || this.saveTimer !== -1) {
      return;
    }
    this.saveTimer = setTimeout(() => {
      this.saveTimer = -1;
      this.flush();
    }, SAVE_DELAY_MS);
  }

  flush(): void {
    if (!this.path || !this.dirty) {
      return;
    }
    if (this.saveTimer !== -1) {
      clearTimeout(this.saveTimer);
      this.saveTimer = -1;
    }
    this.prune();
    const list: CacheEntry[] = [];
    this.entries.forEach((value: CacheValue, key: string) => {
      list.push({ key: key, value: value.value, updated: value.updated });
    });
    const data: CacheFile = { version: CACHE_VERSION, entries: list };
    try {
      const file: fs.File = fs.openSync(this.path,
        fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
      try {
        fs.writeSync(file.fd, JSON.stringify(data));
      } finally {
        fs.closeSync(file);
      }
      this.dirty = false;
    } catch {
      // Keep the in-memory cache; the next change will try saving again.
    }
  }
}

export const translationCache: TranslationCache = new TranslationCache();
