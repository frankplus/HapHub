import { webview } from '@kit.ArkWeb';
import { http } from '@kit.NetworkKit';
import {
  activeTranslateConfig,
  AppSettings,
  copySettings,
  DEFAULT_SETTINGS,
  sameConnection,
  TranslateConfig,
  translateConfigured,
  translateScope
} from './Settings';
import { translationCache } from './TranslationCache';

interface LlmMessage {
  role: string;
  content: string;
}

interface LlmChatRequest {
  model: string;
  temperature: number;
  messages: LlmMessage[];
}

interface LlmChoiceMessage {
  content?: string;
}

interface LlmChoice {
  message?: LlmChoiceMessage;
}

interface LlmChatResponse {
  choices?: LlmChoice[];
}

interface MyMemoryResponseData {
  translatedText?: string;
}

interface MyMemoryResponse {
  responseData?: MyMemoryResponseData;
  responseStatus?: number;
  quotaFinished?: boolean;
  responseDetails?: string;
}

interface HttpTextResponse {
  statusCode: number;
  body: string;
}

interface TranslateResult {
  ok: boolean;
  translations: string[];
  error: string;
}

const SYSTEM_PROMPT: string = 'You are a professional website translator. Translate each Chinese string in the ' +
  'JSON array into natural English. The input is a JSON array of strings. Return ONLY a JSON array of strings ' +
  'with exactly the same length and order. Translate each string as a whole; do not merge, split, drop, or ' +
  'reorder items. Do not add explanations, numbering, or quotes around the JSON. Keep placeholders, numbers, ' +
  'URLs, e-mail addresses and package names unchanged.';

const MYMEMORY_MAX_BYTES: number = 450;
const MYMEMORY_GROUP_CONCURRENCY: number = 4;

function utf8Length(text: string): number {
  let bytes: number = 0;
  for (let i = 0; i < text.length; i++) {
    const code: number = text.charCodeAt(i);
    if (code < 0x80) {
      bytes += 1;
    } else if (code < 0x800) {
      bytes += 2;
    } else if (code >= 0xD800 && code <= 0xDBFF && i + 1 < text.length) {
      bytes += 4;
      i++;
    } else {
      bytes += 3;
    }
  }
  return bytes;
}

function splitByBytes(text: string, maxBytes: number): string[] {
  const chunks: string[] = [];
  let start: number = 0;
  while (start < text.length) {
    let end: number = start;
    let bytes: number = 0;
    while (end < text.length) {
      const code: number = text.charCodeAt(end);
      let size: number = 1;
      let step: number = 1;
      if (code >= 0xD800 && code <= 0xDBFF && end + 1 < text.length) {
        size = 4;
        step = 2;
      } else if (code < 0x80) {
        size = 1;
      } else if (code < 0x800) {
        size = 2;
      } else {
        size = 3;
      }
      if (bytes + size > maxBytes && end > start) {
        break;
      }
      bytes += size;
      end += step;
    }
    chunks.push(text.substring(start, end));
    start = end;
  }
  return chunks;
}

function isClosingChar(code: number): boolean {
  return code === 0x22 || code === 0x27 || code === 0x29 || code === 0x5d || code === 0x7d ||
    code === 0xbb || code === 0x201d || code === 0x2019 || code === 0x300d || code === 0x300f ||
    code === 0x3011 || code === 0x300b || code === 0xff09 || code === 0xff3d || code === 0xff5d;
}

function isBoundaryPunctuation(code: number): boolean {
  return code === 0x3002 || code === 0xff01 || code === 0xff1f || code === 0xff1b || code === 0x2026 ||
    code === 0x21 || code === 0x3f || code === 0x3b || code === 0x2e || code === 0x0a || code === 0x0d;
}

function isCjkChar(code: number): boolean {
  return (code >= 0x3400 && code <= 0x9fff) || (code >= 0xf900 && code <= 0xfaff);
}

function isSentenceBoundary(text: string, index: number): boolean {
  const code: number = text.charCodeAt(index);
  if (code === 0x3002 || code === 0xff01 || code === 0xff1f || code === 0xff1b || code === 0x2026 ||
    code === 0x0a || code === 0x0d) {
    return true;
  }
  if (code === 0x2e || code === 0x21 || code === 0x3f || code === 0x3b) {
    if (index + 1 >= text.length) {
      return true;
    }
    const next: number = text.charCodeAt(index + 1);
    return next === 0x20 || next === 0x09 || next === 0x0a || next === 0x0d ||
      isBoundaryPunctuation(next) || isClosingChar(next) || isCjkChar(next);
  }
  return false;
}

/** Split text into sentences, keeping punctuation and closing quotes attached. */
function splitSentences(text: string): string[] {
  const sentences: string[] = [];
  let start: number = 0;
  let i: number = 0;
  while (i < text.length) {
    if (!isSentenceBoundary(text, i)) {
      i++;
      continue;
    }
    i++;
    while (i < text.length && isBoundaryPunctuation(text.charCodeAt(i))) {
      i++;
    }
    while (i < text.length && isClosingChar(text.charCodeAt(i))) {
      i++;
    }
    const piece: string = text.substring(start, i).trim();
    if (piece.length > 0) {
      sentences.push(piece);
    }
    start = i;
  }
  if (start < text.length) {
    const tail: string = text.substring(start).trim();
    if (tail.length > 0) {
      sentences.push(tail);
    }
  }
  return sentences;
}

/** Split a long string into MyMemory-sized chunks, preferring sentence boundaries. */
function splitForMyMemory(text: string, maxBytes: number): string[] {
  if (utf8Length(text) <= maxBytes) {
    return [text];
  }
  const sentences: string[] = splitSentences(text);
  if (sentences.length === 0) {
    return splitByBytes(text, maxBytes);
  }
  const chunks: string[] = [];
  let current: string = '';
  for (let i = 0; i < sentences.length; i++) {
    const sentence: string = sentences[i];
    if (utf8Length(sentence) > maxBytes) {
      if (current.length > 0) {
        chunks.push(current);
        current = '';
      }
      // A single sentence longer than the limit still has to be cut by bytes.
      const parts: string[] = splitByBytes(sentence, maxBytes);
      for (let j = 0; j < parts.length - 1; j++) {
        const part: string = parts[j].trim();
        if (part.length > 0) {
          chunks.push(part);
        }
      }
      const last: string = parts[parts.length - 1].trim();
      if (last.length > 0) {
        current = last;
      }
      continue;
    }
    const candidate: string = current.length > 0 ? `${current} ${sentence}` : sentence;
    if (current.length > 0 && utf8Length(candidate) > maxBytes) {
      chunks.push(current);
      current = sentence;
    } else {
      current = candidate;
    }
  }
  if (current.length > 0) {
    chunks.push(current);
  }
  return chunks.length > 0 ? chunks : [text];
}

class MyMemoryGroupQueue {
  groups: string[][];
  next: number = 0;

  constructor(groups: string[][]) {
    this.groups = groups;
  }
}

function buildMyMemoryGroups(texts: string[]): string[][] {
  const groups: string[][] = [];
  let current: string[] = [];
  let currentBytes: number = 0;
  for (let i = 0; i < texts.length; i++) {
    const text: string = texts[i];
    const bytes: number = utf8Length(text);
    if (text.indexOf('\n') >= 0 || text.indexOf('\r') >= 0 || bytes > MYMEMORY_MAX_BYTES) {
      if (current.length > 0) {
        groups.push(current);
        current = [];
        currentBytes = 0;
      }
      groups.push([text]);
      continue;
    }
    const added: number = current.length > 0 ? bytes + 1 : bytes;
    if (current.length > 0 && currentBytes + added > MYMEMORY_MAX_BYTES) {
      groups.push(current);
      current = [];
      currentBytes = 0;
    }
    current.push(text);
    currentBytes += current.length > 1 ? bytes + 1 : bytes;
  }
  if (current.length > 0) {
    groups.push(current);
  }
  return groups;
}

function parseTranslationArray(content: string, expectedCount: number): string[] {
  let text: string = content.trim();
  if (text.startsWith('```')) {
    const firstBreak: number = text.indexOf('\n');
    if (firstBreak >= 0) {
      text = text.substring(firstBreak + 1).trim();
    }
    if (text.endsWith('```')) {
      text = text.substring(0, text.length - 3).trim();
    }
  }
  const start: number = text.indexOf('[');
  const end: number = text.lastIndexOf(']');
  if (start >= 0 && end > start) {
    text = text.substring(start, end + 1);
  }
  let parsed: Object;
  try {
    parsed = JSON.parse(text) as Object;
  } catch {
    throw new Error('Translation reply was not valid JSON');
  }
  if (!Array.isArray(parsed)) {
    throw new Error('Translation reply was not an array');
  }
  const items = parsed as string[];
  if (items.length !== expectedCount) {
    throw new Error(`Translation reply had ${items.length} items, expected ${expectedCount}`);
  }
  const out: string[] = [];
  for (let i = 0; i < items.length; i++) {
    const item = items[i];
    out.push(typeof item === 'string' ? item : String(item));
  }
  return out;
}

/** The object exposed to the page as window.hapHubBridge. */
export class TranslateBridge {
  private translator: PageTranslator;

  constructor(translator: PageTranslator) {
    this.translator = translator;
  }

  translate(requestId: string, textsJson: string): void {
    this.translator.handleTranslate(requestId, textsJson);
  }

  status(json: string): void {
    this.translator.handleStatus(json);
  }
}

/** Translates batch text requests coming from the page script and calls it back. */
export class PageTranslator {
  onStatus: (json: string) => void = () => {};
  private controller: webview.WebviewController | null = null;
  private settings: AppSettings = copySettings(DEFAULT_SETTINGS);

  bind(controller: webview.WebviewController): void {
    this.controller = controller;
  }

  /** Returns true when the service connection changed. */
  configure(settings: AppSettings): boolean {
    const changed: boolean = !sameConnection(this.settings, settings);
    this.settings = copySettings(settings);
    return changed;
  }

  private cached(text: string): string | undefined {
    return translationCache.get(translateScope(this.settings), text);
  }

  private remember(text: string, translation: string): void {
    translationCache.set(translateScope(this.settings), text, translation);
  }

  handleTranslate(requestId: string, textsJson: string): void {
    void this.processRequest(requestId, textsJson);
  }

  /** Translate plain strings for native screens (without a WebView callback). */
  async translate(texts: string[]): Promise<string[]> {
    return await this.translateTexts(texts);
  }

  handleStatus(json: string): void {
    this.onStatus(json);
  }

  private async processRequest(requestId: string, textsJson: string): Promise<void> {
    let texts: string[] = [];
    try {
      const parsed: Object = JSON.parse(textsJson) as Object;
      if (!Array.isArray(parsed)) {
        this.deliver(requestId, false, [], 'Bad translation request');
        return;
      }
      const items = parsed as string[];
      for (let i = 0; i < items.length; i++) {
        if (typeof items[i] === 'string') {
          texts.push(items[i]);
        }
      }
    } catch {
      this.deliver(requestId, false, [], 'Bad translation request');
      return;
    }
    if (texts.length === 0) {
      this.deliver(requestId, true, [], '');
      return;
    }
    try {
      const translations: string[] = await this.translateTexts(texts);
      this.deliver(requestId, true, translations, '');
    } catch (err) {
      this.deliver(requestId, false, [], (err as Error).message);
    }
  }

  private deliver(requestId: string, ok: boolean, translations: string[], error: string): void {
    const controller: webview.WebviewController | null = this.controller;
    if (!controller) {
      return;
    }
    const result: TranslateResult = { ok: ok, translations: translations, error: error };
    const payload: string = JSON.stringify(result);
    const script: string = 'window.__hapHubTranslateCb && window.__hapHubTranslateCb(' +
      JSON.stringify(requestId) + ', ' + JSON.stringify(payload) + ');';
    try {
      controller.runJavaScript(script).catch(() => {});
    } catch {
      // The page is gone.
    }
  }

  private async translateTexts(texts: string[]): Promise<string[]> {
    const provider: string = (this.settings.translateProvider || 'mymemory').trim();
    if (provider === 'mymemory') {
      return await this.translateWithMyMemory(texts);
    }
    if (!translateConfigured(this.settings)) {
      throw new Error('Translation service is not configured');
    }
    const result: string[] = texts.slice();
    const missing: string[] = [];
    const seen: Set<string> = new Set<string>();
    for (let i = 0; i < texts.length; i++) {
      const text: string = texts[i];
      const cached: string | undefined = this.cached(text);
      if (cached !== undefined) {
        result[i] = cached;
      } else if (!seen.has(text)) {
        seen.add(text);
        missing.push(text);
      }
    }
    if (missing.length > 0) {
      const translated: string[] = await this.requestLlm(missing);
      for (let i = 0; i < missing.length; i++) {
        const value: string = i < translated.length ? translated[i] : missing[i];
        this.remember(missing[i], value);
      }
    }
    for (let i = 0; i < texts.length; i++) {
      const cached: string | undefined = this.cached(texts[i]);
      if (cached !== undefined) {
        result[i] = cached;
      }
    }
    return result;
  }

  private async requestLlm(texts: string[]): Promise<string[]> {
    const config: TranslateConfig = activeTranslateConfig(this.settings);
    const base: string = (config.baseUrl || '').trim().replace(/\/+$/, '');
    const key: string = (config.apiKey || '').trim();
    const model: string = (config.model || '').trim();
    if (!base || !key || !model) {
      throw new Error('Translation service is not configured');
    }
    const payload: LlmChatRequest = {
      model: model,
      temperature: 0,
      messages: [
        { role: 'system', content: SYSTEM_PROMPT },
        { role: 'user', content: JSON.stringify(texts) }
      ]
    };
    const headers: Record<string, string> = {
      'Content-Type': 'application/json',
      'Authorization': `Bearer ${key}`
    };
    let lastError: string = 'Translation failed';
    for (let attempt = 0; attempt < 2; attempt++) {
      const res: HttpTextResponse = await this.postJson(`${base}/chat/completions`, headers, JSON.stringify(payload));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw new Error(`Translation service HTTP ${res.statusCode}`);
      }
      let response: LlmChatResponse;
      try {
        response = JSON.parse(res.body) as LlmChatResponse;
      } catch {
        throw new Error('Translation reply was not valid JSON');
      }
      const content: string = response.choices?.[0]?.message?.content?.trim() ?? '';
      if (!content) {
        lastError = 'Translation returned empty';
        continue;
      }
      try {
        return parseTranslationArray(content, texts.length);
      } catch (err) {
        lastError = (err as Error).message;
      }
    }
    throw new Error(lastError);
  }

  private async postJson(url: string, headers: Record<string, string>, body: string): Promise<HttpTextResponse> {
    const request: http.HttpRequest = http.createHttp();
    try {
      const res: http.HttpResponse = await request.request(url, {
        method: http.RequestMethod.POST,
        header: headers,
        extraData: body,
        connectTimeout: 12000,
        readTimeout: 40000,
        expectDataType: http.HttpDataType.STRING
      });
      const text: string = typeof res.result === 'string' ? res.result : JSON.stringify(res.result);
      return { statusCode: res.responseCode, body: text };
    } finally {
      request.destroy();
    }
  }

  private async translateWithMyMemory(texts: string[]): Promise<string[]> {
    const result: string[] = texts.slice();
    const missing: string[] = [];
    const seen: Set<string> = new Set<string>();
    for (let i = 0; i < texts.length; i++) {
      const text: string = texts[i];
      const cached: string | undefined = this.cached(text);
      if (cached !== undefined) {
        result[i] = cached;
      } else if (!seen.has(text)) {
        seen.add(text);
        missing.push(text);
      }
    }
    if (missing.length > 0) {
      // Several short labels fit in one request when separated by newlines,
      // which keeps the free MyMemory engine responsive on text-heavy pages.
      const queue: MyMemoryGroupQueue = new MyMemoryGroupQueue(buildMyMemoryGroups(missing));
      const workers: number = Math.min(MYMEMORY_GROUP_CONCURRENCY, queue.groups.length);
      const tasks: Promise<void>[] = [];
      for (let i = 0; i < workers; i++) {
        tasks.push(this.runMyMemoryWorker(queue));
      }
      await Promise.all(tasks);
    }
    for (let i = 0; i < texts.length; i++) {
      const cached: string | undefined = this.cached(texts[i]);
      if (cached !== undefined) {
        result[i] = cached;
      }
    }
    return result;
  }

  private async runMyMemoryWorker(queue: MyMemoryGroupQueue): Promise<void> {
    while (queue.next < queue.groups.length) {
      const group: string[] = queue.groups[queue.next];
      queue.next++;
      const translated: string[] = await this.myMemoryGroup(group);
      for (let i = 0; i < group.length; i++) {
        this.remember(group[i], translated[i]);
      }
    }
  }

  private async myMemoryGroup(group: string[]): Promise<string[]> {
    if (group.length === 1) {
      return [await this.myMemoryOne(group[0])];
    }
    const raw: string = await this.myMemoryRequest(group.join('\n'));
    const lines: string[] = raw.split('\n');
    if (lines.length === group.length) {
      const out: string[] = [];
      let valid: boolean = true;
      for (let i = 0; i < lines.length; i++) {
        const line: string = lines[i].trim();
        if (line === '') {
          valid = false;
          break;
        }
        out.push(line);
      }
      if (valid) {
        return out;
      }
    }
    const fallback: string[] = [];
    for (let i = 0; i < group.length; i++) {
      fallback.push(await this.myMemoryOne(group[i]));
    }
    return fallback;
  }

  private async myMemoryOne(text: string): Promise<string> {
    const parts: string[] = [];
    const chunks: string[] = splitForMyMemory(text, MYMEMORY_MAX_BYTES);
    for (let i = 0; i < chunks.length; i++) {
      parts.push(await this.myMemoryRequest(chunks[i]));
    }
    return parts.join(' ');
  }

  private async myMemoryRequest(text: string): Promise<string> {
    const url: string =
      `https://api.mymemory.translated.net/get?q=${encodeURIComponent(text)}&langpair=zh-CN|en`;
    const request: http.HttpRequest = http.createHttp();
    try {
      const res: http.HttpResponse = await request.request(url, {
        method: http.RequestMethod.GET,
        connectTimeout: 10000,
        readTimeout: 15000,
        expectDataType: http.HttpDataType.STRING
      });
      if (res.responseCode < 200 || res.responseCode >= 300) {
        throw new Error(`Translation service HTTP ${res.responseCode}`);
      }
      const body: string = typeof res.result === 'string' ? res.result : '';
      const data = JSON.parse(body) as MyMemoryResponse;
      const translated: string = data.responseData?.translatedText?.trim() ?? '';
      if (data.quotaFinished === true ||
        (data.responseStatus !== undefined && data.responseStatus !== 200)) {
        throw new Error(data.responseDetails && data.responseDetails.length > 0 ?
          data.responseDetails : 'Translation service refused the request');
      }
      if (translated.startsWith('MYMEMORY WARNING') || translated.startsWith('QUERY LENGTH LIMIT')) {
        throw new Error(translated);
      }
      if (!translated) {
        throw new Error('Translation returned empty');
      }
      return translated;
    } finally {
      request.destroy();
    }
  }
}
