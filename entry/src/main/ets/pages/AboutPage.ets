import { bundleManager } from '@kit.AbilityKit';
import { webview } from '@kit.ArkWeb';

@ComponentV2
export struct AboutPage {
  @Local signedOut: boolean = false;
  private version: string = bundleManager.getBundleInfoForSelfSync(
    bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT).versionName;

  build() {
    NavDestination() {
      Column({ space: 16 }) {
        Text($r('app.string.about_version', this.version))
          .fontSize(18)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text'))
          .width('100%')
        Text($r('app.string.about_text'))
          .fontSize(15)
          .lineHeight(23)
          .fontColor($r('app.color.text'))
          .width('100%')
        Button(this.signedOut ? $r('app.string.signed_out') : $r('app.string.sign_out'),
          { buttonStyle: ButtonStyleMode.NORMAL })
          .id('signOut')
          .fontColor($r('app.color.accent'))
          .enabled(!this.signedOut)
          .width('100%')
          .onClick(() => {
            webview.WebCookieManager.clearAllCookiesSync();
            webview.WebStorage.deleteAllData();
            this.signedOut = true;
          })
      }
      .padding(16)
      .height('100%')
      .justifyContent(FlexAlign.Start)
    }
    .title($r('app.string.about'))
    .backgroundColor($r('app.color.background'))
  }
}
