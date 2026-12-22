import { webview } from '@kit.ArkWeb';
import { JobPanel } from '../components/JobPanel';
import { job } from '../data/InstallJob';
import { SiteTarget } from '../model/SiteApp';

/**
 * The site's own page. Signing in and starting the download happen here, by the
 * user's hand; the app only takes over the file the page hands to the browser.
 */
@ComponentV2
export struct SitePage {
  @Require @Param target: SiteTarget;
  @Local progress: number = 0;
  @Local loadError: string = '';
  private controller: webview.WebviewController = new webview.WebviewController();
  // Referenced for as long as the page lives: the web engine does not own it.
  private delegate: webview.WebDownloadDelegate | null = null;

  build() {
    NavDestination() {
      Column() {
        Text(this.target.packageName !== '' ? $r('app.string.site_hint') : $r('app.string.site_hint_login'))
          .fontSize(12)
          .fontColor($r('app.color.text_dim'))
          .width('100%')
          .padding({ left: 16, right: 16, bottom: 8 })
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
          .onControllerAttached(() => {
            this.delegate = job.delegate(this.target.packageName);
            this.controller.setDownloadDelegate(this.delegate);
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
    .onBackPressed(() => {
      if (this.controller.accessBackward()) {
        this.controller.backward();
        return true;
      }
      return false;
    })
  }
}
