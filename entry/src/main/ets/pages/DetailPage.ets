import { common } from '@kit.AbilityKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import { AppIcon } from '../components/AppRow';
import { imageCache } from '../data/ImageCache';
import { InstallJob, job } from '../data/InstallJob';
import { nativeTranslator } from '../data/NativeTranslator';
import { AppSettings, SettingsListener, subscribeSettings, unsubscribeSettings } from '../data/Settings';
import { detailUrl, fetchCpuArchitecture, screenshotPreviewUrl } from '../data/SiteApi';
import { SiteApp, SiteTarget } from '../model/SiteApp';

@ComponentV2
export struct DetailPage {
  @Require @Param app: SiteApp;
  @Local job: InstallJob = job;
  @Local error: ResourceStr = '';
  @Local displayName: string = '';
  @Local displayDeveloper: string = '';
  @Local displaySummary: string = '';
  @Local displayCategory: string = '';
  @Local cpuArch: string = '';
  @Local screenshotUris: string[] = [];
  private stack: NavPathStack = new NavPathStack();
  private translationToken: number = 0;
  private active: boolean = false;
  private settingsListener: SettingsListener = (_settings: AppSettings) => {
    this.onSettingsChanged();
  };

  aboutToAppear(): void {
    this.active = true;
    nativeTranslator.reloadSettings();
    subscribeSettings(this.settingsListener);
    this.showOriginal();
    void this.translateApp();
    void this.loadCpuArch();
    this.loadScreenshots();
  }

  private async loadCpuArch(): Promise<void> {
    const arch: string = await fetchCpuArchitecture(this.app.id);
    if (this.active) {
      this.cpuArch = arch;
    }
  }

  aboutToDisappear(): void {
    this.active = false;
    unsubscribeSettings(this.settingsListener);
  }

  /** Show local copies at once; fetch missing previews in the background. */
  private loadScreenshots(): void {
    const paths: string[] = this.app.screenshots ?? [];
    const urls: string[] = paths.map((path: string) => screenshotPreviewUrl(path));
    this.screenshotUris = urls.map((url: string) => imageCache.cached(url));
    for (let i = 0; i < urls.length; i++) {
      if (urls[i] !== '' && this.screenshotUris[i] === '') {
        void this.loadScreenshot(i, urls[i]);
      }
    }
  }

  private async loadScreenshot(index: number, url: string): Promise<void> {
    const uri: string = await imageCache.load(url);
    if (!this.active || uri === '') {
      return;
    }
    const next: string[] = this.screenshotUris.slice();
    next[index] = uri;
    this.screenshotUris = next;
  }

  private onSettingsChanged(): void {
    this.translationToken++;
    this.showOriginal();
    nativeTranslator.reloadSettings();
    void this.translateApp();
  }

  private showOriginal(): void {
    this.displayName = this.app.name ?? '';
    this.displayDeveloper = this.app.developer ?? '';
    this.displaySummary = this.app.display_description ?? this.app.description ?? '';
    this.displayCategory = this.rawCategory();
  }

  private async translateApp(): Promise<void> {
    if (!nativeTranslator.isAutoTranslateActive()) {
      return;
    }
    const token: number = this.translationToken;
    const name: string = this.app.name ?? '';
    const developer: string = this.app.developer ?? '';
    const summary: string = this.app.display_description ?? this.app.description ?? '';
    const category: string = this.rawCategory();
    let translations: Map<string, string>;
    try {
      translations = await nativeTranslator.translateMap([name, developer, summary, category]);
    } catch {
      return;
    }
    if (translations.size === 0 || token !== this.translationToken) {
      return;
    }
    const translatedName: string | undefined = translations.get(name);
    if (translatedName !== undefined) {
      this.displayName = translatedName;
    }
    const translatedDeveloper: string | undefined = translations.get(developer);
    if (translatedDeveloper !== undefined) {
      this.displayDeveloper = translatedDeveloper;
    }
    const translatedSummary: string | undefined = translations.get(summary);
    if (translatedSummary !== undefined) {
      this.displaySummary = translatedSummary;
    }
    const translatedCategory: string | undefined = translations.get(category);
    if (translatedCategory !== undefined) {
      this.displayCategory = translatedCategory;
    }
  }

  private installedVersion(): string {
    return this.job.installed.get(this.app.package_name) ?? '';
  }

  private openSite(): void {
    this.stack.pushPathByName('Site', new SiteTarget(detailUrl(this.app), this.displayName, this.app.package_name));
  }

  private async openApp(): Promise<void> {
    try {
      this.error = '';
      await this.job.open(this.getUIContext().getHostContext() as common.UIAbilityContext, this.app.package_name);
    } catch (err) {
      this.error = $r('app.string.error_open');
    }
  }

  private confirmUninstall(): void {
    this.getUIContext().showAlertDialog({
      message: $r('app.string.uninstall_confirm', this.displayName),
      primaryButton: { value: $r('app.string.cancel'), action: () => {} },
      secondaryButton: {
        value: $r('app.string.uninstall'),
        fontColor: $r('app.color.error'),
        action: () => {
          this.job.uninstall(this.app.package_name).catch((err: Error) => {
            this.error = $r('app.string.error_uninstall', err.message);
          });
        }
      }
    });
  }

  private rawCategory(): string {
    return [this.app.category_names, this.app.content_category_name ?? this.app.content_category_custom]
      .filter((part: string | undefined | null) => !!part).join(' · ');
  }

  @Builder
  fact(label: Resource, value: string) {
    if (value !== '') {
      Row({ space: 16 }) {
        Text(label).fontSize(14).fontColor($r('app.color.text_dim'))
        Text(value)
          .fontSize(14)
          .fontColor($r('app.color.text'))
          .textAlign(TextAlign.End)
          .copyOption(CopyOptions.LocalDevice)
          .layoutWeight(1)
      }
      .width('100%')
      .padding({ top: 8, bottom: 8 })
    }
  }

  @Builder
  actions() {
    Column({ space: 10 }) {
      if (this.installedVersion() !== '') {
        Button($r('app.string.open'))
          .id('open')
          .width('100%')
          .backgroundColor($r('app.color.accent'))
          .onClick(() => {
            this.openApp();
          })
      }
      if (this.app.size > 0) {
        Button(this.installedVersion() === '' ? $r('app.string.get') :
          this.installedVersion() === this.app.version ? $r('app.string.reinstall') :
          $r('app.string.get_version', this.app.version))
          .id('get')
          .width('100%')
          .buttonStyle(this.installedVersion() === '' ? ButtonStyleMode.EMPHASIZED : ButtonStyleMode.NORMAL)
          .fontColor(this.installedVersion() === '' ? Color.White : $r('app.color.accent'))
          .backgroundColor(this.installedVersion() === '' ? $r('app.color.accent') : $r('app.color.field'))
          .onClick(() => this.openSite())
        Text($r('app.string.get_hint')).fontSize(12).fontColor($r('app.color.text_dim')).width('100%')
      } else {
        Text($r('app.string.no_package')).fontSize(13).fontColor($r('app.color.warn_text')).width('100%')
        Button($r('app.string.view_on_site'), { buttonStyle: ButtonStyleMode.NORMAL })
          .fontColor($r('app.color.accent'))
          .width('100%')
          .onClick(() => this.openSite())
      }
      if (this.installedVersion() !== '') {
        Button($r('app.string.uninstall'), { buttonStyle: ButtonStyleMode.TEXTUAL })
          .id('uninstall')
          .fontColor($r('app.color.error'))
          .onClick(() => this.confirmUninstall())
      }
      if (this.error !== '') {
        Text(this.error).fontSize(13).fontColor($r('app.color.error')).width('100%')
      }
    }
  }

  build() {
    NavDestination() {
      Scroll() {
        Column({ space: 16 }) {
          Row({ space: 16 }) {
            AppIcon({ path: this.app.icon, edge: 76 })
            Column({ space: 4 }) {
              Text(this.displayName).fontSize(22).fontWeight(FontWeight.Bold).fontColor($r('app.color.text'))
              Text(this.displayDeveloper).fontSize(14).fontColor($r('app.color.text_dim'))
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
          }
          .width('100%')

          if ((this.app.min_api_version ?? 0) > deviceInfo.sdkApiVersion) {
            Text($r('app.string.notice_api', this.app.min_api_version ?? 0, deviceInfo.sdkApiVersion))
              .fontSize(13)
              .fontColor($r('app.color.warn_text'))
              .backgroundColor($r('app.color.warn_bg'))
              .borderRadius(10)
              .padding(10)
              .width('100%')
          }

          this.actions()

          if ((this.app.screenshots ?? []).length > 0) {
            Scroll() {
              Row({ space: 10 }) {
                ForEach(this.app.screenshots, (path: string, index: number) => {
                  if (this.screenshotUris[index]) {
                    Image(this.screenshotUris[index])
                      .height(320)
                      .constraintSize({ minWidth: 120 })
                      .objectFit(ImageFit.Contain)
                      .borderRadius(12)
                      .backgroundColor($r('app.color.field'))
                  } else {
                    Stack() {
                      LoadingProgress()
                        .width(28)
                        .height(28)
                        .color($r('app.color.text_dim'))
                    }
                    .width(142)
                    .height(320)
                    .borderRadius(12)
                    .backgroundColor($r('app.color.field'))
                  }
                }, (path: string, index: number) => `${index}-${path}`)
              }
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(deviceInfo.deviceType === '2in1' ? BarState.Auto : BarState.Off)
            .enableScrollWithMouse(true)
            .width('100%')
          }

          Text(this.displaySummary)
            .fontSize(15)
            .lineHeight(23)
            .fontColor($r('app.color.text'))
            .width('100%')

          Column() {
            this.fact($r('app.string.fact_version'), this.app.version)
            this.fact($r('app.string.fact_installed'), this.installedVersion())
            this.fact($r('app.string.fact_size'), this.app.size > 0 ? this.app.size_formatted ?? '' : '')
            this.fact($r('app.string.fact_updated'), (this.app.package_updated_at ?? this.app.updated_at ?? '')
              .substring(0, 10))
            this.fact($r('app.string.fact_downloads'), `${this.app.downloads}`)
            if (this.displayCategory !== '') {
              Row({ space: 16 }) {
                Text($r('app.string.fact_category')).fontSize(14).fontColor($r('app.color.text_dim'))
                Text(this.displayCategory)
                  .fontSize(14)
                  .fontColor($r('app.color.text'))
                  .textAlign(TextAlign.End)
                  .layoutWeight(1)
              }
              .width('100%')
              .padding({ top: 8, bottom: 8 })
            }
            this.fact($r('app.string.fact_api'), this.app.min_api_version ? `API ${this.app.min_api_version}` : '')
            if (this.cpuArch !== '') {
              Row({ space: 16 }) {
                Text($r('app.string.fact_cpu')).fontSize(14).fontColor($r('app.color.text_dim'))
                Text(this.cpuArch)
                  .fontSize(14)
                  .fontColor($r('app.color.text'))
                  .textAlign(TextAlign.End)
                  .layoutWeight(1)
              }
              .width('100%')
              .padding({ top: 8, bottom: 8 })
            }
            this.fact($r('app.string.fact_package'), this.app.package_name)
          }
          .padding({ left: 16, right: 16, top: 6, bottom: 6 })
          .borderRadius(16)
          .backgroundColor($r('app.color.card'))
        }
        .padding({ left: 16, right: 16, top: 8, bottom: 32 })
      }
      .align(Alignment.Top)
      .height('100%')
      .edgeEffect(EdgeEffect.Spring)
    }
    .title(this.displayName)
    .backgroundColor($r('app.color.background'))
    .onReady((context: NavDestinationContext) => {
      this.stack = context.pathStack;
    })
  }
}
