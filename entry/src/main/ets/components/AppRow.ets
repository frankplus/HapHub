import { siteUrl } from '../data/SiteApi';
import { SiteApp } from '../model/SiteApp';

@ComponentV2
export struct AppIcon {
  @Param path: string = '';
  @Param edge: number = 52;

  build() {
    Image(siteUrl(this.path))
      .alt($r('app.media.app_placeholder'))
      .width(this.edge)
      .height(this.edge)
      .objectFit(ImageFit.Cover)
      .borderRadius(this.edge / 4)
      .backgroundColor($r('app.color.field'))
      .draggable(false)
  }
}

@ComponentV2
export struct AppRow {
  @Require @Param app: SiteApp;
  // Version on this device; '' when not installed.
  @Param installedVersion: string = '';

  private subtitle(): string {
    const parts: string[] = [];
    if (this.app.developer) {
      parts.push(this.app.developer);
    }
    parts.push(`v${this.app.version}`);
    if (this.app.size > 0 && this.app.size_formatted) {
      parts.push(this.app.size_formatted);
    }
    return parts.join(' · ');
  }

  build() {
    Row({ space: 12 }) {
      AppIcon({ path: this.app.icon })
      Column({ space: 3 }) {
        Text(this.app.name)
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.subtitle())
          .fontSize(12)
          .fontColor($r('app.color.text_dim'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.installedVersion !== '') {
          Text($r('app.string.installed_version', this.installedVersion))
            .fontSize(12)
            .fontColor($r('app.color.accent'))
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 10, bottom: 10 })
  }
}
