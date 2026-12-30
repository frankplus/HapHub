import { AbilityConstant, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { fileIo as fs } from '@kit.CoreFileKit';
import { translationCache } from '../data/TranslationCache';
import { imageCache } from '../data/ImageCache';
import { job } from '../data/InstallJob';
import { settingsStore } from '../data/Settings';

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
    job.init(this.context.filesDir);
    settingsStore.init(this.context);
    translationCache.init(this.context.filesDir);
    imageCache.init(this.context.filesDir);
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(0x0000, 'HapHub', 'loadContent: %{public}s', JSON.stringify(err));
      }
    });
  }

  onForeground(): void {
    // Apps may have been installed or removed elsewhere in the meantime.
    job.refreshInstalled();
  }

  onBackground(): void {
    translationCache.flush();
  }
}
