import { common, Want } from '@kit.AbilityKit';
import { AppSettings, copySettings, DEFAULT_SETTINGS, notifySettingsChanged, settingsStore } from '../data/Settings';

interface TranslatePreset {
  id: string;
  url: string;
}

// Same OpenAI-compatible presets as the MyMusic translation engine.
const TRANSLATE_PRESETS: TranslatePreset[] = [
  { id: 'mymemory', url: '' },
  { id: 'deepseek', url: 'https://platform.deepseek.com/api_keys' },
  { id: 'custom', url: '' }
];

@ComponentV2
export struct SettingsPage {
  @Local provider: string = DEFAULT_SETTINGS.translateProvider;
  @Local autoTranslate: boolean = DEFAULT_SETTINGS.autoTranslate;
  @Local saved: boolean = false;
  @Local deepseekApiKey: string = DEFAULT_SETTINGS.deepseekApiKey;
  @Local deepseekBaseUrl: string = DEFAULT_SETTINGS.deepseekBaseUrl;
  @Local deepseekModel: string = DEFAULT_SETTINGS.deepseekModel;
  @Local customApiKey: string = DEFAULT_SETTINGS.customApiKey;
  @Local customBaseUrl: string = DEFAULT_SETTINGS.customBaseUrl;
  @Local customModel: string = DEFAULT_SETTINGS.customModel;

  aboutToAppear(): void {
    const settings: AppSettings = settingsStore.load();
    this.provider = settings.translateProvider || DEFAULT_SETTINGS.translateProvider;
    this.autoTranslate = settings.autoTranslate;
    this.deepseekApiKey = settings.deepseekApiKey;
    this.deepseekBaseUrl = settings.deepseekBaseUrl;
    this.deepseekModel = settings.deepseekModel;
    this.customApiKey = settings.customApiKey;
    this.customBaseUrl = settings.customBaseUrl;
    this.customModel = settings.customModel;
  }

  private presetLabel(id: string): Resource {
    if (id === 'deepseek') {
      return $r('app.string.provider_deepseek');
    }
    if (id === 'custom') {
      return $r('app.string.provider_custom');
    }
    return $r('app.string.provider_mymemory');
  }

  private presetHint(id: string): Resource {
    if (id === 'custom') {
      return $r('app.string.provider_custom_hint');
    }
    return $r('app.string.provider_mymemory_hint');
  }

  private currentPreset(): TranslatePreset {
    const found = TRANSLATE_PRESETS.find((p: TranslatePreset) => p.id === this.provider);
    return found ?? TRANSLATE_PRESETS[0];
  }

  private pickProvider(id: string): void {
    this.provider = id;
    this.saved = false;
  }

  private currentApiKey(): string {
    return this.provider === 'deepseek' ? this.deepseekApiKey : this.customApiKey;
  }

  private currentBaseUrl(): string {
    return this.provider === 'deepseek' ? this.deepseekBaseUrl : this.customBaseUrl;
  }

  private currentModel(): string {
    return this.provider === 'deepseek' ? this.deepseekModel : this.customModel;
  }

  private setApiKey(value: string): void {
    if (this.provider === 'deepseek') {
      this.deepseekApiKey = value;
    } else {
      this.customApiKey = value;
    }
    this.saved = false;
  }

  private setBaseUrl(value: string): void {
    if (this.provider === 'deepseek') {
      this.deepseekBaseUrl = value;
    } else {
      this.customBaseUrl = value;
    }
    this.saved = false;
  }

  private setModel(value: string): void {
    if (this.provider === 'deepseek') {
      this.deepseekModel = value;
    } else {
      this.customModel = value;
    }
    this.saved = false;
  }

  private engineReady(): boolean {
    if (this.provider === 'mymemory') {
      return true;
    }
    return this.currentApiKey().trim() !== '' && this.currentBaseUrl().trim() !== '' &&
      this.currentModel().trim() !== '';
  }

  private openKeyPage(): void {
    const url: string = this.currentPreset().url;
    if (!url) {
      return;
    }
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const want: Want = {
        action: 'ohos.want.action.viewData',
        entities: ['entity.system.browsable'],
        uri: url
      };
      ctx.startAbility(want).catch(() => {});
    } catch {
      // If no browser is available the user can still copy the URL manually.
    }
  }

  private save(): void {
    const next: AppSettings = {
      translateProvider: this.provider,
      autoTranslate: this.autoTranslate,
      deepseekApiKey: this.deepseekApiKey.trim(),
      deepseekBaseUrl: this.deepseekBaseUrl.trim(),
      deepseekModel: this.deepseekModel.trim(),
      customApiKey: this.customApiKey.trim(),
      customBaseUrl: this.customBaseUrl.trim(),
      customModel: this.customModel.trim()
    };
    settingsStore.save(next);
    notifySettingsChanged(next);
    this.saved = true;
  }

  @Builder
  fieldLabel(label: Resource) {
    Text(label)
      .fontSize(13)
      .fontColor($r('app.color.text_dim'))
      .width('100%')
  }

  build() {
    NavDestination() {
      Scroll() {
        Column({ space: 16 }) {
          Row({ space: 12 }) {
            Column({ space: 4 }) {
              Text($r('app.string.translate_auto'))
                .fontSize(15)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.text'))
              Text($r('app.string.translate_auto_desc'))
                .fontSize(12)
                .lineHeight(17)
                .fontColor($r('app.color.text_dim'))
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            Toggle({ type: ToggleType.Switch, isOn: this.autoTranslate })
              .selectedColor($r('app.color.accent'))
              .onChange((on: boolean) => {
                this.autoTranslate = on;
                this.saved = false;
              })
          }
          .width('100%')
          .padding(14)
          .borderRadius(16)
          .backgroundColor($r('app.color.card'))

          Column({ space: 10 }) {
            Text($r('app.string.translate_engine'))
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text'))
              .width('100%')

            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(TRANSLATE_PRESETS, (preset: TranslatePreset) => {
                Text(this.presetLabel(preset.id))
                  .fontSize(13)
                  .fontColor(this.provider === preset.id ? Color.White : $r('app.color.text'))
                  .backgroundColor(this.provider === preset.id ? $r('app.color.accent') : $r('app.color.field'))
                  .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                  .borderRadius(18)
                  .margin({ right: 8, bottom: 8 })
                  .onClick(() => this.pickProvider(preset.id))
              }, (preset: TranslatePreset) => preset.id)
            }
            .width('100%')

            if (this.provider !== 'mymemory') {
              Row() {
                Text($r('app.string.translate_api_key'))
                  .fontSize(13)
                  .fontColor($r('app.color.text_dim'))
                  .layoutWeight(1)
                Text(this.engineReady() ? $r('app.string.configured') : $r('app.string.not_configured'))
                  .fontSize(12)
                  .fontColor(this.engineReady() ? $r('app.color.accent') : $r('app.color.text_dim'))
              }
              .width('100%')

              TextInput({ placeholder: $r('app.string.translate_key_hint'), text: this.currentApiKey() })
                .type(InputType.Password)
                .height(42)
                .fontSize(14)
                .fontColor($r('app.color.text'))
                .placeholderColor($r('app.color.text_dim'))
                .backgroundColor($r('app.color.field'))
                .onChange((value: string) => {
                  this.setApiKey(value);
                })

              this.fieldLabel($r('app.string.base_url'))
              TextInput({ placeholder: 'https://.../v1', text: this.currentBaseUrl() })
                .height(42)
                .fontSize(14)
                .fontColor($r('app.color.text'))
                .placeholderColor($r('app.color.text_dim'))
                .backgroundColor($r('app.color.field'))
                .onChange((value: string) => {
                  this.setBaseUrl(value);
                })

              this.fieldLabel($r('app.string.translate_model'))
              TextInput({ placeholder: $r('app.string.translate_model_hint'), text: this.currentModel() })
                .height(42)
                .fontSize(14)
                .fontColor($r('app.color.text'))
                .placeholderColor($r('app.color.text_dim'))
                .backgroundColor($r('app.color.field'))
                .onChange((value: string) => {
                  this.setModel(value);
                })

              if (this.currentPreset().url.length > 0) {
                Text($r('app.string.open_key_page'))
                  .fontSize(13)
                  .fontColor($r('app.color.accent'))
                  .decoration({ type: TextDecorationType.Underline, color: $r('app.color.accent') })
                  .onClick(() => this.openKeyPage())
              }
            }

            if (this.provider !== 'deepseek') {
              Text(this.presetHint(this.provider))
                .fontSize(12)
                .lineHeight(18)
                .fontColor($r('app.color.text_dim'))
                .width('100%')
            }
          }
          .width('100%')
          .padding(14)
          .borderRadius(16)
          .backgroundColor($r('app.color.card'))
          .alignItems(HorizontalAlign.Start)

          Button($r('app.string.save_settings'))
            .width('100%')
            .height(46)
            .backgroundColor($r('app.color.accent'))
            .onClick(() => this.save())

          if (this.saved) {
            Text($r('app.string.settings_saved'))
              .fontSize(13)
              .fontColor($r('app.color.accent'))
          }
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 12, bottom: 32 })
      }
      .align(Alignment.Top)
      .width('100%')
      .height('100%')
      .edgeEffect(EdgeEffect.Spring)
    }
    .title($r('app.string.settings'))
    .backgroundColor($r('app.color.background'))
  }
}
