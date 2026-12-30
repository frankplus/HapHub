import { PageTranslator } from './PageTranslator';
import { AppSettings, settingsStore, translateConfigured } from './Settings';
import { SiteApp } from '../model/SiteApp';

/** True when a string contains Chinese characters that need translating. */
export function hasCjk(text: string | undefined | null): boolean {
  if (!text) {
    return false;
  }
  for (let i = 0; i < text.length; i++) {
    const code: number = text.charCodeAt(i);
    if ((code >= 0x3400 && code <= 0x9fff) || (code >= 0xf900 && code <= 0xfaff)) {
      return true;
    }
  }
  return false;
}

/** Copy an app so translated display fields can be shown without touching the source data. */
export function cloneSiteApp(app: SiteApp): SiteApp {
  return {
    id: app.id,
    name: app.name,
    package_name: app.package_name,
    icon: app.icon,
    display_description: app.display_description,
    description: app.description,
    developer: app.developer,
    version: app.version,
    size: app.size,
    size_formatted: app.size_formatted,
    downloads: app.downloads,
    category_names: app.category_names,
    content_category_name: app.content_category_name,
    content_category_custom: app.content_category_custom,
    package_updated_at: app.package_updated_at,
    updated_at: app.updated_at,
    min_api_version: app.min_api_version,
    screenshots: app.screenshots
  };
}

/** Translates server-fetched text shown on native screens, sharing one cache across pages. */
export class NativeTranslator {
  private engine: PageTranslator = new PageTranslator();
  private active: boolean = false;

  reloadSettings(): AppSettings {
    const next: AppSettings = settingsStore.load();
    this.engine.configure(next);
    this.active = next.autoTranslate && translateConfigured(next);
    return next;
  }

  isAutoTranslateActive(): boolean {
    this.reloadSettings();
    return this.active;
  }

  async translateMap(texts: string[]): Promise<Map<string, string>> {
    const result: Map<string, string> = new Map<string, string>();
    const unique: string[] = [];
    const seen: Set<string> = new Set<string>();
    for (let i = 0; i < texts.length; i++) {
      const text: string = texts[i];
      if (hasCjk(text) && !seen.has(text)) {
        seen.add(text);
        unique.push(text);
      }
    }
    if (unique.length === 0) {
      return result;
    }
    const translated: string[] = await this.engine.translate(unique);
    for (let i = 0; i < unique.length; i++) {
      const value: string = i < translated.length ? translated[i] : '';
      if (value.length > 0) {
        result.set(unique[i], value);
      }
    }
    return result;
  }
}

export const nativeTranslator: NativeTranslator = new NativeTranslator();
