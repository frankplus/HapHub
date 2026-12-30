/*
 * Unpacks a downloaded HAP or APP and reports what is inside before anything
 * is installed. Module selection for .app bundles follows AppPackage.ets of
 * the Oniro App Store (GPL-3.0).
 */
import { fileIo as fs } from '@kit.CoreFileKit';
import { buffer, util } from '@kit.ArkTS';
import { BusinessError, deviceInfo, zlib } from '@kit.BasicServicesKit';

const HMS_MARK: string = '@hms:';
const HMS_DIR: string = '/system/lib64/module/hms';
const CHUNK: number = 1024 * 1024;
// Longer than any module name, so one that straddles two chunks is still seen.
const OVERLAP: number = 256;

export class PackageReport {
  bundleName: string = '';
  versionName: string = '';
  minApi: number = 0;
  // Built with Huawei's HarmonyOS SDK rather than the OpenHarmony one.
  harmony: boolean = false;
  permissions: string[] = [];
  // Huawei-only system modules the code imports that this system lacks.
  missingModules: string[] = [];
  // Files to hand to the installer, together.
  files: string[] = [];
}

export enum InspectError {
  NOT_A_PACKAGE = 'not_a_package',
  WRONG_DEVICE = 'wrong_device'
}

/** BMS ERR_APPEXECFWK_INSTALL_DEVICE_TYPE_NOT_SUPPORTED: the installer's code for this case. */
export const DEVICE_TYPE_NOT_SUPPORTED_CODE: number = 8519725;

interface ManifestApp {
  bundleName?: string;
  versionName?: string;
  minAPIVersion?: number;
  compileSdkType?: string;
}

interface ManifestPermission {
  name?: string;
}

interface ManifestModule {
  deviceTypes?: string[];
  requestPermissions?: ManifestPermission[];
}

interface Manifest {
  app?: ManifestApp;
  module?: ManifestModule;
}

/** 60100023 and 260000026 are HarmonyOS spellings of API 23 and 26. */
export function apiLevel(raw: number): number {
  return raw >= 1000 ? raw % 1000 : raw;
}

export function runsOn(deviceTypes: string[], own: string): boolean {
  if (deviceTypes.indexOf(own) >= 0) {
    return true;
  }
  // The x86_64 image sets const.bms.supportAppTypes=2in1,phone,default,tablet,
  // so BMS accepts phone, tablet and default packages on the 2in1 VM.
  // Tablets also run phone apps.
  if (own === '2in1' || own === 'tablet') {
    return deviceTypes.some((type: string) =>
      type === 'default' || type === 'phone' || type === 'tablet');
  }
  // OpenHarmony phones report either name depending on the build.
  return (own === 'default' || own === 'phone') &&
    (deviceTypes.indexOf('default') >= 0 || deviceTypes.indexOf('phone') >= 0);
}

/** Names following "@hms:" in one block of compiled code. */
export function hmsNamesIn(block: buffer.Buffer): string[] {
  const names: string[] = [];
  let at: number = block.indexOf(HMS_MARK);
  while (at >= 0) {
    const start: number = at + HMS_MARK.length;
    let end: number = start;
    while (end < block.length && isNameByte(block.readUInt8(end))) {
      end++;
    }
    const name: string = block.toString('latin1', start, end);
    if (name.indexOf('.') > 0 && names.indexOf(name) < 0) {
      names.push(name);
    }
    at = block.indexOf(HMS_MARK, end);
  }
  return names;
}

function isNameByte(b: number): boolean {
  return (b >= 0x30 && b <= 0x39) || (b >= 0x41 && b <= 0x5a) || (b >= 0x61 && b <= 0x7a) || b === 0x5f || b === 0x2e;
}

export async function hmsModulesUsed(abcPath: string): Promise<string[]> {
  const found: string[] = [];
  if (!fs.accessSync(abcPath)) {
    return found;
  }
  const file: fs.File = await fs.open(abcPath, fs.OpenMode.READ_ONLY);
  try {
    let offset: number = 0;
    while (true) {
      const bytes: ArrayBuffer = new ArrayBuffer(CHUNK + OVERLAP);
      const read: number = await fs.read(file.fd, bytes, { offset: offset, length: CHUNK + OVERLAP });
      if (read <= 0) {
        break;
      }
      const last: boolean = read < CHUNK + OVERLAP;
      const block: buffer.Buffer = buffer.from(bytes, 0, read);
      hmsNamesIn(block).forEach((name: string) => {
        // A name cut off by the end of the block comes back whole in the next.
        const cut: boolean = !last && block.toString('latin1', read - name.length, read) === name;
        if (!cut && found.indexOf(name) < 0) {
          found.push(name);
        }
      });
      if (last) {
        break;
      }
      offset += CHUNK;
    }
  } finally {
    fs.closeSync(file);
  }
  return found.sort();
}

/** security.deviceAuthentication lives in hms/security/libdeviceauthentication.z.so */
export function hmsLibrary(name: string): string {
  const parts: string[] = name.toLowerCase().split('.');
  const leaf: string = parts[parts.length - 1];
  return [HMS_DIR].concat(parts.slice(0, parts.length - 1)).join('/') + `/lib${leaf}.z.so`;
}

function exists(path: string): boolean {
  try {
    return fs.accessSync(path);
  } catch (err) {
    return false;
  }
}

export function removeTree(path: string): void {
  try {
    if (!fs.accessSync(path)) {
      return;
    }
    if (fs.statSync(path).isDirectory()) {
      fs.rmdirSync(path);
    } else {
      fs.unlinkSync(path);
    }
  } catch (err) {
    console.warn(`HapHub: could not remove ${path}`);
  }
}

async function unpack(from: string, to: string): Promise<void> {
  fs.mkdirSync(to, true);
  try {
    await zlib.decompressFile(from, to);
  } catch (err) {
    console.error(`HapHub: unpacking failed: ${(err as BusinessError).code} ${(err as BusinessError).message}`);
    throw new Error(InspectError.NOT_A_PACKAGE);
  }
}

function readManifest(dir: string): Manifest {
  try {
    const bytes: Uint8Array = new Uint8Array(readAll(`${dir}/module.json`));
    return JSON.parse(util.TextDecoder.create('utf-8').decodeToString(bytes)) as Manifest;
  } catch (err) {
    throw new Error(InspectError.NOT_A_PACKAGE);
  }
}

function readAll(path: string): ArrayBuffer {
  const file: fs.File = fs.openSync(path, fs.OpenMode.READ_ONLY);
  try {
    const bytes: ArrayBuffer = new ArrayBuffer(fs.statSync(file.fd).size);
    fs.readSync(file.fd, bytes);
    return bytes;
  } finally {
    fs.closeSync(file);
  }
}

async function addModule(report: PackageReport, file: string, dir: string): Promise<void> {
  const manifest: Manifest = readManifest(dir);
  const app: ManifestApp | undefined = manifest.app;
  if (app === undefined || !app.bundleName) {
    throw new Error(InspectError.NOT_A_PACKAGE);
  }
  if (!runsOn(manifest.module?.deviceTypes ?? [], deviceInfo.deviceType)) {
    return;
  }
  report.bundleName = app.bundleName;
  report.versionName = app.versionName ?? '';
  report.minApi = Math.max(report.minApi, apiLevel(app.minAPIVersion ?? 0));
  report.harmony = report.harmony || app.compileSdkType === 'HarmonyOS';
  (manifest.module?.requestPermissions ?? []).forEach((p: ManifestPermission) => {
    if (p.name && report.permissions.indexOf(p.name) < 0) {
      report.permissions.push(p.name);
    }
  });
  const used: string[] = await hmsModulesUsed(`${dir}/ets/modules.abc`);
  used.forEach((name: string) => {
    if (!exists(hmsLibrary(name)) && report.missingModules.indexOf(name) < 0) {
      report.missingModules.push(name);
    }
  });
  report.files.push(file);
}

/**
 * Look inside `path`. `workDir` is emptied first and holds the unpacked files;
 * the caller deletes it. Rejects with an InspectError as the message. What the
 * file is comes from its contents: the site does not always name it usefully.
 */
export async function inspect(path: string, workDir: string): Promise<PackageReport> {
  const report: PackageReport = new PackageReport();
  const top: string = `${workDir}/top`;
  removeTree(workDir);
  await unpack(path, top);

  if (exists(`${top}/module.json`)) {
    await addModule(report, path, top);
  } else {
    const modules: string[] = fs.listFileSync(top)
      .filter((name: string) => name.endsWith('.hap') || name.endsWith('.hsp'));
    if (modules.length === 0) {
      throw new Error(InspectError.NOT_A_PACKAGE);
    }
    for (let i = 0; i < modules.length; i++) {
      const dir: string = `${workDir}/m${i}`;
      await unpack(`${top}/${modules[i]}`, dir);
      await addModule(report, `${top}/${modules[i]}`, dir);
      removeTree(dir);
    }
  }
  if (report.files.length === 0) {
    throw new Error(InspectError.WRONG_DEVICE);
  }
  return report;
}
