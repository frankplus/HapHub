/** One app as the site's search API describes it (only the fields used here). */
export interface SiteApp {
  id: number;
  name: string;
  package_name: string;
  icon: string;
  display_description?: string;
  description?: string;
  developer?: string;
  version: string;
  size: number;
  size_formatted?: string;
  downloads: number;
  category_names?: string;
  content_category_name?: string;
  content_category_custom?: string;
  package_updated_at?: string;
  updated_at?: string;
  min_api_version?: number;
  screenshots?: string[];
}

export interface Pagination {
  page: number;
  total: number;
  has_more: boolean;
}

export interface SearchData {
  results: SiteApp[];
  pagination: Pagination;
}

export interface SearchReply {
  success: boolean;
  message?: string;
  data?: SearchData;
}

/** What the in-app site page is opened for. */
export class SiteTarget {
  url: string;
  title: string;
  // Bundle the user asked for; '' when just browsing (e.g. signing in).
  packageName: string;

  constructor(url: string, title: string, packageName: string) {
    this.url = url;
    this.title = title;
    this.packageName = packageName;
  }
}
