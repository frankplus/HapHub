import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';

export interface TranslateConfig {
  apiKey: string;
  baseUrl: string;
  model: string;
}

/** User settings, with separate connection fields remembered per provider. */
export interface AppSettings {
  // mymemory | deepseek | custom
  translateProvider: string;
  autoTranslate: boolean;
  deepseekApiKey: string;
  deepseekBaseUrl: string;
  deepseekModel: string;
  customApiKey: string;
  customBaseUrl: string;
  customModel: string;
}

// Older saves stored one shared connection; load it into the selected provider.
interface StoredSettings {
  translateProvider?: string;
  autoTranslate?: boolean;
  translateApiKey?: string;
  translateBaseUrl?: string;
  translateModel?: string;
  deepseekApiKey?: string;
  deepseekBaseUrl?: string;
  deepseekModel?: string;
  customApiKey?: string;
  customBaseUrl?: string;
  customModel?: string;
}

const DEEPSEEK_BASE: string = 'https://api.deepseek.com';
const DEEPSEEK_MODEL: string = 'deepseek-chat';

export const DEFAULT_SETTINGS: AppSettings = {
  translateProvider: 'mymemory',
  autoTranslate: true,
  deepseekApiKey: '',
  deepseekBaseUrl: DEEPSEEK_BASE,
  deepseekModel: DEEPSEEK_MODEL,
  customApiKey: '',
  customBaseUrl: '',
  customModel: ''
};

export function copySettings(settings: AppSettings): AppSettings {
  return {
    translateProvider: settings.translateProvider,
    autoTranslate: settings.autoTranslate,
    deepseekApiKey: settings.deepseekApiKey,
    deepseekBaseUrl: settings.deepseekBaseUrl,
    deepseekModel: settings.deepseekModel,
    customApiKey: settings.customApiKey,
    customBaseUrl: settings.customBaseUrl,
    customModel: settings.customModel
  };
}

export function activeTranslateConfig(settings: AppSettings): TranslateConfig {
  const provider: string = (settings.translateProvider || 'mymemory').trim();
  if (provider === 'deepseek') {
    return {
      apiKey: settings.deepseekApiKey,
      baseUrl: settings.deepseekBaseUrl,
      model: settings.deepseekModel
    };
  }
  if (provider === 'custom') {
    return {
      apiKey: settings.customApiKey,
      baseUrl: settings.customBaseUrl,
      model: settings.customModel
    };
  }
  return { apiKey: '', baseUrl: '', model: '' };
}

export function sameConnection(a: AppSettings, b: AppSettings): boolean {
  const providerA: string = (a.translateProvider || 'mymemory').trim();
  const providerB: string = (b.translateProvider || 'mymemory').trim();
  if (providerA !== providerB) {
    return false;
  }
  const ca: TranslateConfig = activeTranslateConfig(a);
  const cb: TranslateConfig = activeTranslateConfig(b);
  return ca.apiKey === cb.apiKey && ca.baseUrl === cb.baseUrl && ca.model === cb.model;
}

export function translateScope(settings: AppSettings): string {
  const provider: string = (settings.translateProvider || 'mymemory').trim();
  if (provider === 'mymemory') {
    return 'mymemory|zh-CN>en';
  }
  const config: TranslateConfig = activeTranslateConfig(settings);
  return `${provider}|${(config.baseUrl || '').trim().replace(/\/+$/, '')}|` +
    `${(config.model || '').trim()}|zh-CN>en`;
}

/** Whether the chosen translation engine has everything it needs to run. */
export function translateConfigured(settings: AppSettings): boolean {
  const provider: string = (settings.translateProvider || 'mymemory').trim();
  if (provider === 'mymemory') {
    return true;
  }
  const config: TranslateConfig = activeTranslateConfig(settings);
  return (config.baseUrl || '').trim() !== '' &&
    (config.apiKey || '').trim() !== '' &&
    (config.model || '').trim() !== '';
}

const STORE_NAME: string = 'haphub_settings_v1';
const KEY_SETTINGS: string = 'settings_json';

export type SettingsListener = (settings: AppSettings) => void;
const settingsListeners: SettingsListener[] = [];

export function subscribeSettings(listener: SettingsListener): void {
  if (settingsListeners.indexOf(listener) < 0) {
    settingsListeners.push(listener);
  }
}

export function unsubscribeSettings(listener: SettingsListener): void {
  const index: number = settingsListeners.indexOf(listener);
  if (index >= 0) {
    settingsListeners.splice(index, 1);
  }
}

export function notifySettingsChanged(settings: AppSettings): void {
  const snapshot: AppSettings = copySettings(settings);
  for (let i = 0; i < settingsListeners.length; i++) {
    settingsListeners[i](snapshot);
  }
}

class SettingsStore {
  private prefs: preferences.Preferences | null = null;

  init(context: common.UIAbilityContext): void {
    try {
      this.prefs = preferences.getPreferencesSync(context, { name: STORE_NAME });
    } catch {
      this.prefs = null;
    }
  }

  load(): AppSettings {
    if (!this.prefs) {
      return copySettings(DEFAULT_SETTINGS);
    }
    let raw: string = '';
    try {
      const value = this.prefs.getSync(KEY_SETTINGS, '');
      raw = typeof value === 'string' ? value : '';
    } catch {
      raw = '';
    }
    if (!raw) {
      return copySettings(DEFAULT_SETTINGS);
    }
    try {
      const parsed = JSON.parse(raw) as StoredSettings;
      const provider: string = parsed.translateProvider ?? DEFAULT_SETTINGS.translateProvider;
      const oldKey: string = parsed.translateApiKey ?? '';
      const oldBase: string = parsed.translateBaseUrl ?? '';
      const oldModel: string = parsed.translateModel ?? '';
      const deepseekBase: string = parsed.deepseekBaseUrl !== undefined && parsed.deepseekBaseUrl !== '' ?
        parsed.deepseekBaseUrl : DEFAULT_SETTINGS.deepseekBaseUrl;
      const deepseekModel: string = parsed.deepseekModel !== undefined && parsed.deepseekModel !== '' ?
        parsed.deepseekModel : DEFAULT_SETTINGS.deepseekModel;
      return {
        translateProvider: provider,
        autoTranslate: parsed.autoTranslate !== undefined ? parsed.autoTranslate : DEFAULT_SETTINGS.autoTranslate,
        deepseekApiKey: parsed.deepseekApiKey ?? (provider === 'deepseek' ? oldKey : ''),
        deepseekBaseUrl: parsed.deepseekBaseUrl ??
          (provider === 'deepseek' && oldBase !== '' ? oldBase : deepseekBase),
        deepseekModel: parsed.deepseekModel ??
          (provider === 'deepseek' && oldModel !== '' ? oldModel : deepseekModel),
        customApiKey: parsed.customApiKey ?? (provider === 'custom' ? oldKey : ''),
        customBaseUrl: parsed.customBaseUrl ?? (provider === 'custom' ? oldBase : ''),
        customModel: parsed.customModel ?? (provider === 'custom' ? oldModel : '')
      };
    } catch {
      return copySettings(DEFAULT_SETTINGS);
    }
  }

  save(settings: AppSettings): void {
    if (!this.prefs) {
      return;
    }
    try {
      this.prefs.putSync(KEY_SETTINGS, JSON.stringify(settings));
      this.prefs.flushSync();
    } catch {
      // Ignore storage write errors.
    }
  }
}

export const settingsStore: SettingsStore = new SettingsStore();
