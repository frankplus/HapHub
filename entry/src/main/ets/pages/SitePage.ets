import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { webview } from '@kit.ArkWeb';
import { JobPanel } from '../components/JobPanel';
import { job } from '../data/InstallJob';
import { PageTranslator, TranslateBridge } from '../data/PageTranslator';
import {
  AppSettings,
  copySettings,
  DEFAULT_SETTINGS,
  settingsStore,
  translateConfigured
} from '../data/Settings';
import { SiteTarget } from '../model/SiteApp';

interface TranslateStatus {
  state?: string;
  count?: number;
  error?: string;
}

/**
 * The site's own page. Signing in and starting the download happen here, by the
 * user's hand; the app only takes over the file the page hands to the browser.
 * The page text can optionally be translated to English by the configured AI.
 */
@ComponentV2
export struct SitePage {
  @Require @Param target: SiteTarget;
  @Local progress: number = 0;
  @Local loadError: string = '';
  @Local canTranslate: boolean = false;
  @Local translateOn: boolean = false;
  @Local translating: boolean = false;
  @Local translateDone: boolean = false;
  @Local translatedCount: number = 0;
  @Local translateError: string = '';
  @Local barWidth: number = 0;
  @Local stack: NavPathStack = new NavPathStack();
  private controller: webview.WebviewController = new webview.WebviewController();
  // Referenced for as long as the page lives: the web engine does not own it.
  private delegate: webview.WebDownloadDelegate | null = null;
  private translator: PageTranslator = new PageTranslator();
  private bridge: TranslateBridge = new TranslateBridge(this.translator);
  private translateScript: string = '';
  private settings: AppSettings = copySettings(DEFAULT_SETTINGS);
  private controllerReady: boolean = false;
  private pageLoaded: boolean = false;

  aboutToAppear(): void {
    this.translator.onStatus = (json: string) => {
      this.handleTranslateStatus(json);
    };
    this.reloadSettings(false);
  }

  private loadTranslateScript(): string {
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const bytes: Uint8Array = context.resourceManager.getRawFileContentSync('translate.js');
      return util.TextDecoder.create('utf-8').decodeToString(bytes);
    } catch {
      return '';
    }
  }

  private reloadSettings(refreshPage: boolean): void {
    const prevAuto: boolean = this.settings.autoTranslate;
    const next: AppSettings = settingsStore.load();
    const changed: boolean = this.translator.configure(next);
    this.settings = next;
    this.canTranslate = translateConfigured(next);

    if (!this.canTranslate) {
      if (this.translateOn) {
        this.setTranslate(false);
      }
      return;
    }
    if (!refreshPage) {
      if (next.autoTranslate) {
        this.translateOn = true;
      }
      return;
    }
    if (prevAuto && !next.autoTranslate && this.translateOn) {
      this.setTranslate(false);
      return;
    }
    if (changed) {
      if (this.translateOn) {
        this.restartTranslation();
      } else if (next.autoTranslate) {
        this.setTranslate(true, true);
      } else {
        this.runJs('window.__hapHubTranslate && (window.__hapHubTranslate.disable(),' +
          'window.__hapHubTranslate.resetCache());', false);
      }
    } else if (next.autoTranslate && !this.translateOn) {
      this.setTranslate(true);
    }
  }

  private runJs(code: string, report: boolean): void {
    if (!this.controllerReady) {
      return;
    }
    try {
      this.controller.runJavaScript(code).catch((err: Error) => {
        if (report) {
          this.translating = false;
          this.translateError = err.message;
        }
      });
    } catch (err) {
      if (report) {
        this.translating = false;
        this.translateError = (err as Error).message;
      }
    }
  }

  private runTranslationScript(reset: boolean): void {
    if (!this.controllerReady || !this.pageLoaded || this.translateScript === '') {
      return;
    }
    const call: string = reset ?
      '\n;(function(){ var t = window.__hapHubTranslate; if (t) { t.disable(); t.resetCache(); t.enable(); } })();' :
      '\n;(function(){ window.__hapHubTranslate && window.__hapHubTranslate.enable(); })();';
    this.runJs(this.translateScript + call, true);
  }

  private restartTranslation(): void {
    if (!this.controllerReady || !this.pageLoaded) {
      return;
    }
    if (this.translateOn && this.canTranslate) {
      this.translatedCount = 0;
      this.translateDone = false;
      this.translating = true;
      this.translateError = '';
      this.runTranslationScript(true);
    }
  }

  private setTranslate(on: boolean, reset: boolean = false): void {
    if (on && !this.canTranslate) {
      this.translateOn = false;
      return;
    }
    if (on === this.translateOn && !reset) {
      return;
    }
    this.translateOn = on;
    this.translateError = '';
    this.translatedCount = 0;
    this.translateDone = false;
    if (on) {
      if (this.controllerReady && this.pageLoaded) {
        this.translating = true;
        this.runTranslationScript(reset);
      }
    } else {
      this.translating = false;
      if (this.controllerReady && this.pageLoaded) {
        this.runJs('window.__hapHubTranslate && window.__hapHubTranslate.disable();', false);
      }
    }
  }

  private handleTranslateStatus(json: string): void {
    try {
      const msg: TranslateStatus = JSON.parse(json) as TranslateStatus;
      if (msg.state === 'off') {
        this.translating = false;
        this.translateDone = false;
        this.translatedCount = 0;
        return;
      }
      if (msg.state === 'error') {
        this.translating = false;
        this.translateDone = false;
        this.translateError = msg.error && msg.error.length > 0 ? msg.error : 'Translation failed';
        this.translatedCount = msg.count ?? 0;
        return;
      }
      this.translatedCount = msg.count ?? 0;
      if (msg.state === 'translating') {
        this.translating = true;
        this.translateDone = false;
        this.translateError = '';
      } else if (msg.state === 'done') {
        this.translating = false;
        this.translateDone = true;
        this.translateError = '';
      }
    } catch {
      // Ignore malformed status updates from the page.
    }
  }

  private onPageFinished(): void {
    this.pageLoaded = true;
    if (this.translateScript === '') {
      return;
    }
    if (this.translateOn && this.canTranslate) {
      this.translating = true;
      this.translateDone = false;
      this.translateError = '';
      this.runTranslationScript(false);
    } else {
      this.runJs(this.translateScript, false);
    }
  }

  private openSettings(): void {
    this.stack.pushPathByName('Settings', new Object());
  }

  @Builder
  translationHint() {
    Text(this.target.packageName !== '' ? $r('app.string.site_hint') : $r('app.string.site_hint_login'))
      .fontSize(12)
      .fontColor($r('app.color.text_dim'))
      .maxLines(1)
      .textOverflow({ overflow: TextOverflow.Ellipsis })
  }

  @Builder
  translationStatus() {
    if (this.translating) {
      Row({ space: 4 }) {
        LoadingProgress().width(14).height(14).color($r('app.color.accent'))
        Text($r('app.string.translating'))
          .fontSize(12)
          .fontColor($r('app.color.text_dim'))
      }
    } else if (this.translateError !== '') {
      Text($r('app.string.translate_failed', this.translateError))
        .fontSize(12)
        .fontColor($r('app.color.error'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .constraintSize({ maxWidth: this.barWidth > 0 && this.barWidth < 520 ? 160 : 240 })
    } else if (this.translateDone) {
      Text(this.translatedCount > 0 ?
        $r('app.string.translated_count', this.translatedCount) : $r('app.string.translate_none'))
        .fontSize(12)
        .fontColor($r('app.color.text_dim'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
  }

  @Builder
  translationControls() {
    Row({ space: 6 }) {
      Toggle({ type: ToggleType.Switch, isOn: this.translateOn })
        .selectedColor($r('app.color.accent'))
        .scale({ x: 0.66, y: 0.66 })
        .enabled(this.canTranslate)
        .onChange((on: boolean) => this.setTranslate(on))

      Text($r('app.string.translate_page'))
        .fontSize(12)
        .fontColor($r('app.color.text'))
        .maxLines(1)

      this.translationStatus()
    }
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  translationBar() {
    Column() {
      if (this.barWidth > 0 && this.barWidth < 520) {
        Column({ space: 2 }) {
          Row() {
            this.translationHint()
          }
          .width('100%')

          Row({ space: 8 }) {
            this.translationControls()
            if (!this.canTranslate) {
              Button($r('app.string.setup_translation'), { buttonStyle: ButtonStyleMode.TEXTUAL })
                .fontSize(12)
                .height(28)
                .fontColor($r('app.color.accent'))
                .onClick(() => this.openSettings())
            }
          }
          .width('100%')
          .justifyContent(FlexAlign.End)
          .alignItems(VerticalAlign.Center)
        }
        .width('100%')
      } else {
        Row({ space: 8 }) {
          Row() {
            this.translationHint()
          }
          .layoutWeight(1)
          .alignItems(VerticalAlign.Center)

          this.translationControls()

          if (!this.canTranslate) {
            Button($r('app.string.setup_translation'), { buttonStyle: ButtonStyleMode.TEXTUAL })
              .fontSize(12)
              .height(28)
              .fontColor($r('app.color.accent'))
              .onClick(() => this.openSettings())
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
    }
    .width('100%')
    .padding({ left: 16, right: 12, bottom: 4 })
    .onAreaChange((_oldValue: Area, newValue: Area) => {
      const width: number = Number(newValue.width);
      if (!isNaN(width) && width !== this.barWidth) {
        this.barWidth = width;
      }
    })
  }

  build() {
    NavDestination() {
      Column() {
        this.translationBar()
        if (this.progress < 100) {
          Progress({ value: this.progress, total: 100 }).color($r('app.color.accent')).width('100%')
        }
        if (this.loadError !== '') {
          Row({ space: 8 }) {
            Text($r('app.string.error_page', this.loadError))
              .fontSize(13)
              .fontColor($r('app.color.error'))
              .layoutWeight(1)
            Button($r('app.string.retry')).onClick(() => {
              this.loadError = '';
              this.controller.refresh();
            })
          }
          .padding({ left: 16, right: 16, bottom: 8 })
        }
        Web({ src: this.target.url, controller: this.controller })
          .javaScriptAccess(true)
          .domStorageAccess(true)
          .fileAccess(false)
          .geolocationAccess(false)
          .mixedMode(MixedMode.None)
          .darkMode(WebDarkMode.Auto)
          .javaScriptProxy({
            object: this.bridge,
            name: 'hapHubBridge',
            methodList: ['translate', 'status'],
            controller: this.controller
          })
          .onControllerAttached(() => {
            this.controllerReady = true;
            this.translateScript = this.loadTranslateScript();
            this.translator.bind(this.controller);
            this.translator.configure(this.settings);
            this.delegate = job.delegate(this.target.packageName);
            this.controller.setDownloadDelegate(this.delegate);
          })
          .onPageBegin(() => {
            this.pageLoaded = false;
            this.translatedCount = 0;
            this.translateDone = false;
            this.translateError = '';
          })
          .onPageEnd(() => {
            this.onPageFinished();
          })
          .onProgressChange((event: OnProgressChangeEvent) => {
            this.progress = event.newProgress;
          })
          .onErrorReceive((event: OnErrorReceiveEvent) => {
            if (event.request.isMainFrame()) {
              this.loadError = event.error.getErrorInfo();
            }
          })
          .onLoadIntercept((event: OnLoadInterceptEvent) => {
            // hapkit:, store: and the like belong to apps this system lacks.
            const url: string = event.data.getRequestUrl();
            return !url.startsWith('https:') && !url.startsWith('about:') && !url.startsWith('blob:') &&
              !url.startsWith('data:');
          })
          .width('100%')
          .layoutWeight(1)
        JobPanel()
      }
      .width('100%')
      .height('100%')
    }
    .title(this.target.title)
    .backgroundColor($r('app.color.background'))
    .onReady((context: NavDestinationContext) => {
      this.stack = context.pathStack;
    })
    .onShown(() => {
      this.reloadSettings(true);
    })
    .onBackPressed(() => {
      if (this.controller.accessBackward()) {
        this.controller.backward();
        return true;
      }
      return false;
    })
  }
}
