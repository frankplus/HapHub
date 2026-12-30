import { bundleManager, common, installer, Want } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { webview } from '@kit.ArkWeb';
import { fileIo as fs } from '@kit.CoreFileKit';
import { DEVICE_TYPE_NOT_SUPPORTED_CODE, inspect, InspectError, PackageReport, removeTree } from './PackageInspector';

const TAG: string = 'HapHub';
const REPLACE_EXISTING: number = 1;
// Also what the installer returns when the user declines the system's warning.
const UNVERIFIED: number = 17700011;
// Files the site also offers that no OpenHarmony device can install.
const FOREIGN: string[] = ['.exe', '.zip', '.apk', '.dmg', '.appimage', '.msi', '.pdf'];

export enum Phase {
  IDLE,
  DOWNLOADING,
  INSPECTING,
  READY,
  INSTALLING,
  DONE,
  FAILED
}

export function isForeignFile(name: string): boolean {
  const lower: string = name.toLowerCase();
  return FOREIGN.some((ext: string) => lower.endsWith(ext));
}

interface InstallErrorData {
  reasonCode?: number;
  reasonMsg?: string;
}

function describe(err: Error): string {
  const code: number | undefined = (err as BusinessError).code;
  let text: string = code && err.message.indexOf(`${code}`) < 0 ? `${err.message} (${code})` : err.message;
  // The bundle installer puts the service's detail (e.g. the ABI mismatch sentence) in data.reasonMsg.
  const detail: string | undefined = (err as BusinessError<InstallErrorData>).data?.reasonMsg;
  if (detail && detail !== '' && text.indexOf(detail) < 0) {
    text += ` ${detail}`;
  }
  return text;
}

/** The one package being fetched and installed, from the site page to the end. */
@ObservedV2
export class InstallJob {
  @Trace phase: Phase = Phase.IDLE;
  @Trace percent: number = 0;
  @Trace fileName: string = '';
  // What the user asked for, to compare with what arrived.
  @Trace wanted: string = '';
  @Trace report: PackageReport = new PackageReport();
  @Trace error: ResourceStr = '';
  // Version name of each looked-up bundle that is installed.
  @Trace installed: Map<string, string> = new Map<string, string>();

  private root: string = '';
  private item: webview.WebDownloadItem | null = null;
  private serial: number = 0;
  private known: Set<string> = new Set<string>();

  init(filesDir: string): void {
    this.root = `${filesDir}/download`;
    this.reset();
  }

  isBusy(): boolean {
    return this.phase === Phase.DOWNLOADING || this.phase === Phase.INSPECTING || this.phase === Phase.INSTALLING;
  }

  /** Forget the current package and delete its files. */
  reset(): void {
    this.serial++;
    this.item = null;
    this.phase = Phase.IDLE;
    this.percent = 0;
    this.fileName = '';
    this.wanted = '';
    this.error = '';
    this.report = new PackageReport();
    removeTree(this.root);
  }

  cancel(): void {
    const item: webview.WebDownloadItem | null = this.item;
    this.reset();
    try {
      item?.cancel();
    } catch (err) {
      hilog.warn(0x0000, TAG, 'cancel: %{public}s', describe(err as Error));
    }
  }

  private fail(message: ResourceStr): void {
    this.phase = Phase.FAILED;
    this.error = message;
    removeTree(this.root);
  }

  /** Takes over the downloads of the site page showing `wanted`. */
  delegate(wanted: string): webview.WebDownloadDelegate {
    const delegate: webview.WebDownloadDelegate = new webview.WebDownloadDelegate();
    delegate.onBeforeDownload((item: webview.WebDownloadItem) => {
      if (this.isBusy()) {
        item.cancel();
        return;
      }
      this.reset();
      const name: string = item.getSuggestedFileName();
      if (isForeignFile(name)) {
        item.cancel();
        this.fileName = name;
        this.fail($r('app.string.error_foreign', name));
        return;
      }
      this.wanted = wanted;
      this.fileName = name;
      this.item = item;
      this.phase = Phase.DOWNLOADING;
      try {
        fs.mkdirSync(this.root, true);
        item.start(`${this.root}/package.hap`);
      } catch (err) {
        this.fail($r('app.string.error_download', describe(err as Error)));
      }
    });
    delegate.onDownloadUpdated((item: webview.WebDownloadItem) => {
      if (this.isCurrent(item)) {
        this.updateProgress(item);
      }
    });
    delegate.onDownloadFailed((item: webview.WebDownloadItem) => {
      if (this.isCurrent(item)) {
        this.fail($r('app.string.error_download', `${item.getLastErrorCode()}`));
      }
    });
    delegate.onDownloadFinish((item: webview.WebDownloadItem) => {
      if (this.isCurrent(item)) {
        this.inspectDownload();
      }
    });
    return delegate;
  }

  private isCurrent(item: webview.WebDownloadItem): boolean {
    return this.phase === Phase.DOWNLOADING && this.item !== null && this.item.getGuid() === item.getGuid();
  }

  private updateProgress(item: webview.WebDownloadItem): void {
    const received: number = item.getReceivedBytes();
    const total: number = item.getTotalBytes();
    let percent: number = item.getPercentComplete();
    // getPercentComplete() reports whole percent and stays at 0 for the first percent;
    // the byte counts are finer and still work if the API has no percentage.
    if (total > 0 && received >= 0) {
      percent = Math.floor((received * 100) / total);
    }
    this.percent = Math.max(0, Math.min(100, percent));
  }

  private async inspectDownload(): Promise<void> {
    const serial: number = this.serial;
    this.phase = Phase.INSPECTING;
    try {
      const report: PackageReport = await inspect(`${this.root}/package.hap`, `${this.root}/work`);
      if (serial === this.serial) {
        this.report = report;
        this.phase = Phase.READY;
      }
    } catch (err) {
      const reason: string = (err as Error).message;
      hilog.error(0x0000, TAG, 'inspect: %{public}s', reason);
      if (serial !== this.serial) {
        return;
      }
      if (reason === InspectError.WRONG_DEVICE) {
        this.fail($r('app.string.error_wrong_device', DEVICE_TYPE_NOT_SUPPORTED_CODE));
      } else {
        this.fail($r('app.string.error_not_package'));
      }
    }
  }

  async install(): Promise<void> {
    if (this.phase !== Phase.READY) {
      return;
    }
    this.phase = Phase.INSTALLING;
    try {
      const bundles: installer.BundleInstaller = await installer.getBundleInstaller();
      const param: installer.InstallParam = { installFlag: REPLACE_EXISTING };
      await bundles.install(this.report.files, param);
      this.phase = Phase.DONE;
      removeTree(this.root);
    } catch (err) {
      hilog.error(0x0000, TAG, 'install: %{public}s', describe(err as Error));
      if ((err as BusinessError).code === UNVERIFIED) {
        this.fail($r('app.string.error_unverified'));
      } else {
        this.fail($r('app.string.error_install', describe(err as Error)));
      }
    }
    this.lookUp([this.report.bundleName]);
  }

  async uninstall(bundleName: string): Promise<void> {
    const bundles: installer.BundleInstaller = await installer.getBundleInstaller();
    await bundles.uninstall(bundleName);
    if (this.phase === Phase.DONE && this.report.bundleName === bundleName) {
      this.reset();
    }
    this.lookUp([bundleName]);
  }

  /** Look up these bundles on the device. Asks per bundle: listing them all needs a user permission. */
  lookUp(bundleNames: string[]): void {
    const next: Map<string, string> = new Map<string, string>(this.installed);
    bundleNames.forEach((name: string) => {
      this.known.add(name);
      try {
        next.set(name,
          bundleManager.getBundleInfoSync(name, bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT).versionName);
      } catch (err) {
        next.delete(name); // not installed
      }
    });
    this.installed = next;
  }

  /** Look up again every bundle asked about so far. */
  refreshInstalled(): void {
    this.lookUp(Array.from(this.known));
  }

  async open(context: common.UIAbilityContext, bundleName: string): Promise<void> {
    const want: Want = await bundleManager.getLaunchWantForBundle(bundleName);
    await context.startAbility(want);
  }
}

export const job: InstallJob = new InstallJob();
