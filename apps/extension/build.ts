/** Builds the extension into `dist` and zips it into `bin`. `INKAN_VERSION` sets its version. */
import { cp, mkdir, readdir, readFile, rm, writeFile } from 'node:fs/promises'
import { crc32, deflateRawSync } from 'node:zlib'
import { build } from 'vite'

const here = import.meta.dirname
const dist = `${here}/dist`
const version = process.env.INKAN_VERSION ?? '0.0.0'

/** What runs beside a page has to be a plain script. The others may be modules. */
const bundle = (name: string, entry: string, format: 'iife' | 'es') =>
  build({
    configFile: false,
    root: here,
    logLevel: 'warn',
    publicDir: false,
    build: {
      outDir: dist,
      emptyOutDir: false,
      target: 'chrome137',
      lib: {
        entry: `${here}/src/${entry}`,
        formats: [format],
        name: 'inkan',
        fileName: () => `${name}.js`,
      },
    },
  })

const websites = ['http://*/*', 'https://*/*']

const manifest = {
  manifest_version: 3,
  name: 'Inkan',
  // Gives it the same ID everywhere, by which the Mac app knows it: see `EXTENSION` in apps/mac.
  key: 'MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAxS1RwrY/cvS9jkZhe7JAmShFm0Pps7yQS5owGOjkSsvutPEowuiL4NrT7N0XmfbCMMi6K9VtfRYZyznXTzyBK8prgZv/c6HN5nu91Nd0IYdWd9HnJ5gUR1Wx5syrrWY2HmrCo4KpmmRgaXPNX/PvRWS/3fekRtpsWXVSVepBxeCg8rl8R8tOZNNXjRfezFaC2T+l9T7foYS2PiiMTtWxnHduge0HfxyDsTX8E/i1I2WRKpySJVOQk01/flCw/DvWRkZsg9J7+7qGIQWHvwtzcwC24lbKvOtSikuwKgrtglh6eHr8ppRH6MVKD7Qi9UzG7ItECV0t0IBAUe44qRcTuwIDAQAB',
  // Chrome takes numbers only.
  version: version.split('-')[0] === '0.0.0' ? '0.0.0.1' : version.split('-')[0],
  version_name: version,
  // The first with JavaScript Promise Integration, which the core needs.
  minimum_chrome_version: '137',
  icons: { 16: 'icon-16.png', 48: 'icon-48.png', 128: 'icon-128.png' },
  action: { default_popup: 'popup.html' },
  commands: {
    fill: {
      suggested_key: { default: 'Ctrl+Shift+L', mac: 'Command+Shift+L' },
      description: 'Fill the login for this page',
    },
  },
  background: { service_worker: 'background.js', type: 'module' },
  permissions: [
    'alarms',
    'clipboardWrite',
    'favicon',
    'idle',
    'nativeMessaging',
    'storage',
    'unlimitedStorage',
  ],
  host_permissions: websites,
  content_scripts: [
    { matches: websites, js: ['page.js'], run_at: 'document_idle', all_frames: true },
    { matches: websites, js: ['passkeys.js'], run_at: 'document_start', all_frames: true },
    {
      matches: websites,
      js: ['webauthn.js'],
      run_at: 'document_start',
      all_frames: true,
      world: 'MAIN',
    },
  ],
  content_security_policy: {
    extension_pages:
      "default-src 'self'; script-src 'self' 'wasm-unsafe-eval'; connect-src *; img-src 'self' data:; frame-ancestors 'none'",
  },
}

/** A zip of `files`, the same each time for the same content. */
function zip(files: ReadonlyArray<readonly [string, Buffer]>): Buffer {
  const parts: Array<Buffer> = []
  const index: Array<Buffer> = []
  let at = 0
  for (const [name, data] of files) {
    const packed = deflateRawSync(data)
    const about = Buffer.alloc(26)
    about.writeUInt16LE(20, 0)
    about.writeUInt16LE(0x800, 2)
    about.writeUInt16LE(8, 4)
    // The first day a zip can name.
    about.writeUInt32LE(0x00210000, 6)
    about.writeUInt32LE(crc32(data), 10)
    about.writeUInt32LE(packed.length, 14)
    about.writeUInt32LE(data.length, 18)
    about.writeUInt16LE(Buffer.byteLength(name), 22)
    const label = Buffer.from(name)
    parts.push(Buffer.from('PK\x03\x04'), about, label, packed)
    const tail = Buffer.alloc(14)
    tail.writeUInt32LE(at, 10)
    index.push(Buffer.from('PK\x01\x02\x14\x00'), about, tail, label)
    at += 30 + label.length + packed.length
  }
  const list = Buffer.concat(index)
  const end = Buffer.alloc(18)
  end.writeUInt16LE(files.length, 4)
  end.writeUInt16LE(files.length, 6)
  end.writeUInt32LE(list.length, 8)
  end.writeUInt32LE(at, 12)
  return Buffer.concat([...parts, list, Buffer.from('PK\x05\x06'), end])
}

await rm(dist, { recursive: true, force: true })
await mkdir(dist, { recursive: true })
await Promise.all([
  bundle('background', 'background.ts', 'es'),
  bundle('popup', 'popup/popup.ts', 'es'),
  bundle('page', 'page/page.ts', 'iife'),
  bundle('passkeys', 'page/passkeys.ts', 'iife'),
  bundle('webauthn', 'page/webauthn.ts', 'iife'),
])
await cp(`${here}/public`, dist, { recursive: true })
await cp(`${here}/icons`, `${dist}/icons`, { recursive: true })
// The same icons as in the other apps.
await Promise.all(
  [
    ...['more', 'search', 'secrets', 'settings'].map(name => `icons/line/${name}.svg`),
    ...['card', 'chev', 'eye', 'globe', 'keyfile', 'note', 'stamp', 'trash', 'vault'].map(
      name => `apps/ios/icons/line/${name}.svg`,
    ),
    'apps/mac/icons/generator.svg',
  ].map(file => cp(`${here}/../../${file}`, `${dist}/icons/${file.split('/').at(-1)}`)),
)
await mkdir(`${dist}/icons/color`, { recursive: true })
await Promise.all(
  [
    ...['attention', 'browser', 'devices', 'general', 'laptop', 'secrets', 'server'].map(
      name => `icons/color/${name}.svg`,
    ),
    'apps/ios/icons/color/trash.svg',
  ].map(file => cp(`${here}/../../${file}`, `${dist}/icons/color/${file.split('/').at(-1)}`)),
)
await cp(`${here}/src/popup/popup.html`, `${dist}/popup.html`)
await cp(`${here}/src/popup/popup.css`, `${dist}/popup.css`)
await cp(`${here}/../core/bin/wasm/inkan_core.wasm`, `${dist}/inkan_core.wasm`)
await writeFile(`${dist}/manifest.json`, `${JSON.stringify(manifest, null, 2)}\n`)

const names = (await readdir(dist, { recursive: true, withFileTypes: true }))
  .filter(entry => entry.isFile())
  .map(entry => `${entry.parentPath}/${entry.name}`.slice(dist.length + 1))
  .toSorted()
const files = await Promise.all(
  names.map(async name => [`inkan-extension/${name}`, await readFile(`${dist}/${name}`)] as const),
)
await mkdir(`${here}/bin`, { recursive: true })
await writeFile(`${here}/bin/inkan-extension-${version}.zip`, zip(files))
