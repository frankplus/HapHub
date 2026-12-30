import { fileIo as fs, fileUri } from '@kit.CoreFileKit';
import { http } from '@kit.NetworkKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG: string = 'HapHub';
const IMAGE_DIR: string = 'image_cache';
const READ_TIMEOUT: number = 60000;
const CONNECT_TIMEOUT: number = 15000;

function hex8(value: number): string {
  const hex: string = (value >>> 0).toString(16);
  return '00000000'.slice(hex.length) + hex;
}

/** Two 32-bit hashes form a compact 64-bit file name for one image URL. */
function hashKey(text: string): string {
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
 * Downloads images once and keeps them in the app's files directory. The UI
 * only ever gets local file URIs, so reopening a page does not hit the slow
 * image server again.
 */
class ImageCache {
  private root: string = '';
  private pending: Map<string, Promise<string>> = new Map<string, Promise<string>>();

  init(filesDir: string): void {
    this.root = `${filesDir}/${IMAGE_DIR}`;
    try {
      fs.mkdirSync(this.root, true);
    } catch {
      // Creating an existing directory can fail; downloads will retry.
    }
  }

  private filePath(url: string): string {
    return `${this.root}/${hashKey(url)}.webp`;
  }

  /** Local URI for an already cached image, or '' when it still has to be downloaded. */
  cached(url: string): string {
    if (!url || !this.root) {
      return '';
    }
    const path: string = this.filePath(url);
    try {
      if (!fs.accessSync(path)) {
        return '';
      }
      if (fs.statSync(path).size <= 0) {
        fs.unlinkSync(path);
        return '';
      }
      return fileUri.getUriFromPath(path);
    } catch {
      return '';
    }
  }

  /** Returns a local file URI, downloading the image on first use. */
  async load(url: string): Promise<string> {
    if (!url || !this.root) {
      return '';
    }
    const existing: string = this.cached(url);
    if (existing) {
      return existing;
    }
    const active: Promise<string> | undefined = this.pending.get(url);
    if (active) {
      return active;
    }
    const task: Promise<string> = this.download(url);
    this.pending.set(url, task);
    try {
      return await task;
    } finally {
      if (this.pending.get(url) === task) {
        this.pending.delete(url);
      }
    }
  }

  private async download(url: string): Promise<string> {
    const path: string = this.filePath(url);
    const temp: string = `${path}.tmp`;
    const request: http.HttpRequest = http.createHttp();
    try {
      const reply: http.HttpResponse = await request.request(url, {
        method: http.RequestMethod.GET,
        expectDataType: http.HttpDataType.ARRAY_BUFFER,
        connectTimeout: CONNECT_TIMEOUT,
        readTimeout: READ_TIMEOUT
      });
      if (reply.responseCode !== 200) {
        throw new Error(`HTTP ${reply.responseCode}`);
      }
      const body: ArrayBuffer = reply.result as ArrayBuffer;
      if (!body || body.byteLength === 0) {
        throw new Error('empty image');
      }
      const file: fs.File = fs.openSync(temp,
        fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
      try {
        fs.writeSync(file.fd, body);
      } finally {
        fs.closeSync(file);
      }
      fs.renameSync(temp, path);
      return fileUri.getUriFromPath(path);
    } catch (err) {
      hilog.warn(0x0000, TAG, 'image cache download failed: %{public}s', (err as Error).message);
      try {
        if (fs.accessSync(temp)) {
          fs.unlinkSync(temp);
        }
      } catch {
        // Nothing to clean up.
      }
      return '';
    } finally {
      request.destroy();
    }
  }
}

export const imageCache: ImageCache = new ImageCache();
