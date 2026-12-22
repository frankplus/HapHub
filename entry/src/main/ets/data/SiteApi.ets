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

export function detailUrl(app: SiteApp): string {
  return `${SITE}/detail.php?id=${app.id}`;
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
