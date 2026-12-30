import { http } from '@kit.NetworkKit';
import { SearchData, SearchReply, SiteApp } from '../model/SiteApp';

export const SITE: string = 'https://www.sydxky.cn';

export class SearchQuery {
  text: string = '';
  // Device type code of the site: phone, tablet, openharmony...; '' for all.
  type: string = 'phone';
  // new, updated, downloads, name or size.
  sort: string = 'new';
}

/** The request the site's own category page makes for one page of results. */
export function searchUrl(query: SearchQuery, page: number): string {
  let url: string = `${SITE}/api/search.php?action=search&sort=${encodeURIComponent(query.sort)}&page=${page}`;
  const text: string = query.text.trim();
  if (text !== '') {
    url += `&q=${encodeURIComponent(text)}`;
  }
  if (query.type !== '') {
    url += `&type=${encodeURIComponent(query.type)}`;
  }
  return url;
}

/** Turn a site-relative path into an https URL; anything but https is dropped. */
export function siteUrl(path: string | undefined): string {
  if (!path) {
    return '';
  }
  if (path.startsWith('https://')) {
    return path;
  }
  return path.startsWith('/') && !path.startsWith('//') ? SITE + path : '';
}

/**
 * The site serves a small WebP preview for every screenshot through this endpoint.
 * Search results contain the original upload (often 1-2 MB); the detail page only
 * needs the preview.
 */
export function screenshotPreviewUrl(path: string | undefined): string {
  const full: string = siteUrl(path);
  if (!full) {
    return '';
  }
  const prefix: string = `${SITE}/`;
  if (!full.startsWith(prefix)) {
    // Not a file on this site; keep it but there is no preview endpoint for it.
    return full;
  }
  const source: string = full.substring(SITE.length);
  return `${SITE}/image_thumbnail.php?src=${encodeURIComponent(source)}&kind=preview`;
}

export function detailUrl(app: SiteApp): string {
  return `${SITE}/detail.php?id=${app.id}`;
}

/** Reads the "CPU架构" row from a detail page; '' when the app is pure ArkTS and has none. */
export function parseCpuArchitecture(html: string): string {
  const pattern: RegExp =
    /<span class="info-label">\s*CPU架构\s*<\/span>\s*<span class="info-value[^"]*">([\s\S]*?)<\/span>/;
  const match: RegExpExecArray | null = pattern.exec(html);
  if (match === null) {
    return '';
  }
  return match[1].replace(/<[^>]*>/g, ' ').replace(/&nbsp;/g, ' ').replace(/\s+/g, ' ').trim();
}

const cpuArchCache: Map<number, string> = new Map<number, string>();

/** Fetches the app's detail page to read its CPU architecture, cached per app id. */
export async function fetchCpuArchitecture(appId: number): Promise<string> {
  const cached: string | undefined = cpuArchCache.get(appId);
  if (cached !== undefined) {
    return cached;
  }
  const request: http.HttpRequest = http.createHttp();
  try {
    const reply: http.HttpResponse = await request.request(`${SITE}/detail.php?id=${appId}`, {
      method: http.RequestMethod.GET,
      expectDataType: http.HttpDataType.STRING,
      connectTimeout: 15000,
      readTimeout: 20000
    });
    if (reply.responseCode !== 200) {
      return '';
    }
    const arch: string = parseCpuArchitecture(reply.result as string);
    cpuArchCache.set(appId, arch);
    return arch;
  } catch {
    return '';
  } finally {
    request.destroy();
  }
}

export function parseSearch(body: string): SearchData {
  const reply: SearchReply = JSON.parse(body) as SearchReply;
  if (!reply.success || !reply.data || !Array.isArray(reply.data.results)) {
    throw new Error(reply.message ? reply.message : 'unexpected reply');
  }
  return reply.data;
}

/** One page of the catalogue. Pages are only requested as the user scrolls. */
export async function search(query: SearchQuery, page: number): Promise<SearchData> {
  const request: http.HttpRequest = http.createHttp();
  try {
    const reply: http.HttpResponse = await request.request(searchUrl(query, page), {
      method: http.RequestMethod.GET,
      expectDataType: http.HttpDataType.STRING,
      connectTimeout: 15000,
      readTimeout: 20000
    });
    if (reply.responseCode !== 200) {
      throw new Error(`HTTP ${reply.responseCode}`);
    }
    return parseSearch(reply.result as string);
  } finally {
    request.destroy();
  }
}
