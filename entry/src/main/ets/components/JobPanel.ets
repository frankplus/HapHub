import { common } from '@kit.AbilityKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import { InstallJob, job, Phase } from '../data/InstallJob';

/** Progress of the current package; what is inside it and the Install button. */
@ComponentV2
export struct JobPanel {
  @Local job: InstallJob = job;
  @Local openFailed: boolean = false;

  private notices(): Resource[] {
    const list: Resource[] = [];
    const report = this.job.report;
    if (this.job.wanted !== '' && this.job.wanted !== report.bundleName) {
      list.push($r('app.string.notice_other_package', this.job.wanted));
    }
    if (report.missingModules.length > 0) {
      list.push($r('app.string.notice_missing_modules', report.missingModules.join(', ')));
    } else if (report.harmony) {
      list.push($r('app.string.notice_harmony'));
    }
    if (report.minApi > deviceInfo.sdkApiVersion) {
      list.push($r('app.string.notice_api', report.minApi, deviceInfo.sdkApiVersion));
    }
    return list;
  }

  private permissionText(): string {
    return this.job.report.permissions.map((p: string) => p.replace('ohos.permission.', '')).join(', ');
  }

  private headlineText(): ResourceStr {
    if (this.job.phase === Phase.DOWNLOADING) {
      return $r('app.string.downloading', this.job.percent);
    }
    if (this.job.phase === Phase.INSPECTING) {
      return $r('app.string.inspecting');
    }
    if (this.job.phase === Phase.READY) {
      return $r('app.string.ready', this.job.report.bundleName, this.job.report.versionName);
    }
    if (this.job.phase === Phase.INSTALLING) {
      return $r('app.string.installing', this.job.report.bundleName);
    }
    if (this.job.phase === Phase.DONE) {
      return $r('app.string.done', this.job.report.bundleName);
    }
    if (this.job.phase === Phase.FAILED) {
      return $r('app.string.failed');
    }
    return '';
  }

  @Builder
  headline() {
    Row({ space: 8 }) {
      Text(this.headlineText())
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text'))
        .layoutWeight(1)
      if (this.job.phase !== Phase.INSTALLING) {
        Button(this.job.isBusy() ? $r('app.string.cancel') : $r('app.string.close'), { buttonStyle: ButtonStyleMode.TEXTUAL })
          .id('jobClose')
          .fontColor($r('app.color.accent'))
          .onClick(() => this.job.cancel())
      }
    }
    .width('100%')
  }

  build() {
    Column({ space: 10 }) {
      if (this.job.phase === Phase.DOWNLOADING) {
        this.headline()
        Progress({ value: this.job.percent, total: 100 }).color($r('app.color.accent')).width('100%')
        Text(this.job.fileName).fontSize(12).fontColor($r('app.color.text_dim')).width('100%')
      } else if (this.job.phase === Phase.INSPECTING) {
        this.headline()
        Progress({ value: 0, total: 100 }).color($r('app.color.accent')).width('100%')
          .style({ enableSmoothEffect: true })
      } else if (this.job.phase === Phase.READY) {
        this.headline()
        Scroll() {
          Column({ space: 8 }) {
            ForEach(this.notices(), (notice: Resource) => {
              Text(notice)
                .fontSize(13)
                .fontColor($r('app.color.warn_text'))
                .backgroundColor($r('app.color.warn_bg'))
                .borderRadius(10)
                .padding(10)
                .width('100%')
            }, (notice: Resource, index: number) => `${index}`)
            if (this.job.report.permissions.length > 0) {
              Text($r('app.string.permissions', this.permissionText()))
                .fontSize(12)
                .fontColor($r('app.color.text_dim'))
                .width('100%')
            }
          }
        }
        .constraintSize({ maxHeight: 220 })
        Button(this.notices().length > 0 ? $r('app.string.install_anyway') : $r('app.string.install'))
          .id('jobInstall')
          .width('100%')
          .backgroundColor($r('app.color.accent'))
          .onClick(() => {
            this.job.install();
          })
      } else if (this.job.phase === Phase.INSTALLING) {
        this.headline()
        LoadingProgress().width(28).height(28).color($r('app.color.accent'))
      } else if (this.job.phase === Phase.DONE) {
        this.headline()
        if (this.openFailed) {
          Text($r('app.string.error_open')).fontSize(13).fontColor($r('app.color.error')).width('100%')
        }
        Button($r('app.string.open'))
          .id('jobOpen')
          .width('100%')
          .backgroundColor($r('app.color.accent'))
          .onClick(async () => {
            try {
              await this.job.open(this.getUIContext().getHostContext() as common.UIAbilityContext,
                this.job.report.bundleName);
              this.openFailed = false;
            } catch (err) {
              this.openFailed = true;
            }
          })
      } else if (this.job.phase === Phase.FAILED) {
        this.headline()
        Text(this.job.error).id('jobError').fontSize(13).fontColor($r('app.color.error')).width('100%')
      }
    }
    .visibility(this.job.phase === Phase.IDLE ? Visibility.None : Visibility.Visible)
    .width('100%')
    .padding(16)
    .backgroundColor($r('app.color.card'))
    .borderRadius({ topLeft: 20, topRight: 20 })
  }
}
