import { abilityDelegatorRegistry } from '@kit.TestKit';
import { buffer } from '@kit.ArkTS';
import { fileIo as fs } from '@kit.CoreFileKit';
import { describe, expect, it } from '@ohos/hypium';
import { isForeignFile } from '../../../main/ets/data/InstallJob';
import {
  apiLevel, hmsLibrary, hmsModulesUsed, hmsNamesIn, inspect, InspectError, PackageReport, removeTree, runsOn
} from '../../../main/ets/data/PackageInspector';
import { parseSearch, screenshotPreviewUrl, SearchQuery, searchUrl, siteUrl } from '../../../main/ets/data/SiteApi';

const files: string = abilityDelegatorRegistry.getAbilityDelegator().getAppContext().filesDir;

function write(path: string, text: string): void {
  const file: fs.File = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
  fs.writeSync(file.fd, text);
  fs.closeSync(file);
}

/** Copy a prebuilt package out of the test module's rawfile. */
function fixture(name: string): string {
  const context = abilityDelegatorRegistry.getAbilityDelegator().getAppContext().createModuleContext('entry_test');
  const bytes: Uint8Array = context.resourceManager.getRawFileContentSync(name);
  const out: string = `${files}/${name}`;
  const file: fs.File = fs.openSync(out, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
  fs.writeSync(file.fd, bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength));
  fs.closeSync(file);
  return out;
}

async function inspectError(path: string): Promise<string> {
  try {
    await inspect(path, `${files}/work`);
    return '';
  } catch (err) {
    return (err as Error).message;
  }
}

export default function logicTest() {
  describe('Logic', () => {
    it('searchUrlEncodesTheQuery', 0, () => {
      const q: SearchQuery = new SearchQuery();
      q.text = ' 音乐 &x=1 ';
      expect(searchUrl(q, 2)).assertEqual('https://www.sydxky.cn/api/search.php?action=search&sort=new&page=2' +
        '&q=%E9%9F%B3%E4%B9%90%20%26x%3D1&type=phone');
    })

    it('siteUrlOnlyGivesHttps', 0, () => {
      expect(siteUrl('/a.png')).assertEqual('https://www.sydxky.cn/a.png');
      expect(siteUrl('http://example.com/a.png')).assertEqual('');
      expect(siteUrl('//example.com/a.png')).assertEqual('');
      expect(siteUrl(undefined)).assertEqual('');
    })

    it('screenshotsUseThePreviewEndpoint', 0, () => {
      expect(screenshotPreviewUrl('https://www.sydxky.cn/cosfs/uploads/a/b.jpg'))
        .assertEqual('https://www.sydxky.cn/image_thumbnail.php?src=%2Fcosfs%2Fuploads%2Fa%2Fb.jpg&kind=preview');
      expect(screenshotPreviewUrl('/cosfs/uploads/a/b.png'))
        .assertEqual('https://www.sydxky.cn/image_thumbnail.php?src=%2Fcosfs%2Fuploads%2Fa%2Fb.png&kind=preview');
      expect(screenshotPreviewUrl('https://other.example/a.jpg')).assertEqual('https://other.example/a.jpg');
      expect(screenshotPreviewUrl(undefined)).assertEqual('');
    })

    it('parseSearchReportsSiteErrors', 0, () => {
      let message: string = '';
      try {
        parseSearch('{"success":false,"message":"busy"}');
      } catch (err) {
        message = (err as Error).message;
      }
      expect(message).assertEqual('busy');
    })

    it('apiLevelReadsBothSpellings', 0, () => {
      expect(apiLevel(60100023)).assertEqual(23);
      expect(apiLevel(260000026)).assertEqual(26);
      expect(apiLevel(20)).assertEqual(20);
    })

    it('phoneAndDefaultAreTheSameDevice', 0, () => {
      expect(runsOn(['phone'], 'default')).assertTrue();
      expect(runsOn(['wearable'], 'default')).assertFalse();
      expect(runsOn(['phone'], 'tablet')).assertTrue();
      expect(runsOn(['wearable'], 'tablet')).assertFalse();
    })

    it('pcAcceptsPhoneTabletAndDefaultPackages', 0, () => {
      expect(runsOn(['phone'], '2in1')).assertTrue();
      expect(runsOn(['tablet'], '2in1')).assertTrue();
      expect(runsOn(['default'], '2in1')).assertTrue();
      expect(runsOn(['2in1'], '2in1')).assertTrue();
      expect(runsOn(['wearable'], '2in1')).assertFalse();
      expect(runsOn(['tv'], '2in1')).assertFalse();
    })

    it('hmsNamesStopAtTheEndOfTheName', 0, () => {
      const names: string[] = hmsNamesIn(buffer.from('x@hms:hds.hdsMaterial\0@ohos:net.http\0@hms:core.scan\0', 'latin1'));
      expect(names.join()).assertEqual('hds.hdsMaterial,core.scan');
    })

    it('hmsLibraryMatchesTheSystemLayout', 0, () => {
      expect(hmsLibrary('security.deviceAuthentication'))
        .assertEqual('/system/lib64/module/hms/security/libdeviceauthentication.z.so');
    })

    it('hmsNameAcrossTwoChunksIsWhole', 0, async () => {
      const path: string = `${files}/chunk.abc`;
      // The name starts just before the first block of 1 MiB + 256 bytes ends.
      write(path, 'a'.repeat(1024 * 1024 + 240) + '@hms:collaboration.systemShare\0' + 'b'.repeat(500));
      expect((await hmsModulesUsed(path)).join()).assertEqual('collaboration.systemShare');
    })

    it('inspectReadsAHap', 0, async () => {
      const hap: string = fixture('good.hap');
      const report: PackageReport = await inspect(hap, `${files}/work`);
      expect(report.bundleName).assertEqual('a.b.c');
      expect(report.minApi).assertEqual(23);
      expect(report.harmony).assertTrue();
      expect(report.permissions.join()).assertEqual('ohos.permission.INTERNET');
      expect(report.missingModules.join()).assertEqual('hds.hdsBaseComponent');
      expect(report.files.join()).assertEqual(hap);
    })

    it('inspectPicksTheModulesOfThisDevice', 0, async () => {
      const report: PackageReport = await inspect(fixture('bundle.app'), `${files}/work`);
      expect(report.bundleName).assertEqual('a.b.d');
      expect(report.harmony).assertFalse();
      expect(report.files.join()).assertEqual(`${files}/work/top/phone.hap`);
    })

    it('inspectRefusesOtherFiles', 0, async () => {
      write(`${files}/page.hap`, '<html>please sign in</html>');
      expect(await inspectError(`${files}/page.hap`)).assertEqual(InspectError.NOT_A_PACKAGE);
      expect(await inspectError(fixture('watch.hap'))).assertEqual(InspectError.WRONG_DEVICE);
    })

    it('desktopDownloadsAreRefused', 0, () => {
      expect(isForeignFile('HAP_STORE.EXE')).assertTrue();
      expect(isForeignFile('HAP_STORE_2.3.14.hap')).assertFalse();
    })
  })
}
