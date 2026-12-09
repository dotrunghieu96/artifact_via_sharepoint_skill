// macOS back end for resolve-url.sh (run with: osascript -l JavaScript resolve-url-mac.js ...).
//   <path>             print the SharePoint URL once OneDrive has uploaded the file (waits up to 60 s)
//   <path> --no-wait   print it straight away
//   --root             print the default folder for pages (<OneDrive for Business>/Artifacts)
//   --list             synced libraries: local folder<TAB>web address
// Stdout is only the result; messages go to stderr (console.log in osascript writes to stderr).
//
// The OneDrive app keeps one settings folder per work account (Business1, Business2, ...). In it, <cid>.ini has a
// libraryScope line per synced library (its list id and an internal folder name), and ClientPolicy*.ini has each
// library's web address (DavUrlNamespace) keyed by the same list id (IrmLibraryId). The folders users see are in
// ~/Library/CloudStorage: OneDrive-<Org> for the user's own OneDrive and OneDrive-SharedLibraries-<Org>/<Site - Library>
// for team-site libraries synced with the Sync button.
ObjC.import('Foundation')
ObjC.import('stdlib')
const app = Application.currentApplication()
app.includeStandardAdditions = true

const fm = $.NSFileManager.defaultManager
const home = ObjC.unwrap($.NSHomeDirectory())
const nfc = s => s.normalize('NFC')
const squash = s => nfc(s).replace(/\s+/g, '').toLowerCase()
const say = m => console.log(m)
const fail = (m, code) => { say(m); $.exit(code || 1) }

function ls(dir) {
  const a = fm.contentsOfDirectoryAtPathError(dir, null)
  return a.isNil() ? [] : ObjC.deepUnwrap(a)
}
function isDir(p) {
  const d = Ref()
  return fm.fileExistsAtPathIsDirectory(p, d) && d[0]
}
function exists(p) { return fm.fileExistsAtPath(p) }
function read(p) {
  const enc = Ref()
  const s = $.NSString.stringWithContentsOfFileUsedEncodingError(p, enc, null)
  return s.isNil() ? '' : ObjC.unwrap(s)
}
function iniValue(text, key) {
  const m = text.match(new RegExp('^' + key + '\\s*=\\s*(.*)$', 'm'))
  return m ? m[1].trim() : ''
}

// Every synced SharePoint library: [{mount, url}]. Accounts in order (Business1 first), libraries in ini order.
function mounts() {
  const roots = [
    home + '/Library/Application Support/OneDrive/settings',
    home + '/Library/Containers/com.microsoft.OneDrive-mac/Data/Library/Application Support/OneDrive/settings',
  ]
  const cloud = home + '/Library/CloudStorage'
  const cloudDirs = ls(cloud).filter(n => isDir(cloud + '/' + n))
  const out = []
  for (const root of roots) {
    for (const acct of ls(root).filter(n => /^Business\d+$/.test(n)).sort()) {
      const dir = root + '/' + acct
      const files = ls(dir)
      const urls = {}
      for (const f of files.filter(f => /^ClientPolicy.*\.ini$/.test(f))) {
        const t = read(dir + '/' + f)
        const id = iniValue(t, 'IrmLibraryId').replace(/[{}-]/g, '').toLowerCase()
        const url = iniValue(t, 'DavUrlNamespace')
        if (id && /^https:\/\/[^/]*sharepoint\.com\//i.test(url)) urls[id] = url
      }
      for (const f of files.filter(f => /^[0-9a-f-]{36}\.ini$/i.test(f))) {
        for (const line of read(dir + '/' + f).split(/\r?\n/)) {
          if (!/^libraryScope\s*=/.test(line)) continue
          const toks = [...line.replace(/^libraryScope\s*=\s*/, '').matchAll(/"([^"]*)"|(\S+)/g)].map(m => m[1] !== undefined ? m[1] : m[2])
          const id = toks.find(t => urls[t.toLowerCase()])
          const where = toks.find(t => t.startsWith('$Group.Container$/') || t.startsWith('/'))
          if (!id || !where) continue
          const url = urls[id.toLowerCase()]
          const mount = where.startsWith('/') ? where : cloudFolder(where, url, cloud, cloudDirs)
          if (mount && isDir(mount)) out.push({ mount: mount.replace(/\/+$/, ''), url: url.replace(/\/+$/, ''), acct: dir })
        }
      }
    }
  }
  const seen = {}
  return out.filter(m => !seen[m.mount] && (seen[m.mount] = true))
}

// Map OneDrive's internal folder ("$Group.Container$/<Group>.noindex/<Group>[/<Site - Library>]") to the folder in
// ~/Library/CloudStorage. The org part of the CloudStorage name is the group name without spaces.
function cloudFolder(where, url, cloud, cloudDirs) {
  const parts = where.split('/').slice(1)
  const group = (parts[0] || '').replace(/\.noindex$/, '')
  const leaf = parts[parts.length - 1]
  const personal = /-my\.sharepoint\.com\/personal\//i.test(url)
  const pick = (prefix, org) => {
    const c = cloudDirs.filter(n => n.startsWith(prefix) && (prefix !== 'OneDrive-' || !/^OneDrive-(SharedLibraries-|Personal$)/.test(n)))
    const hit = c.filter(n => squash(n.slice(prefix.length)) === squash(org))
    return hit.length ? hit : c
  }
  if (personal) {
    const c = pick('OneDrive-', group.replace(/^OneDrive\s*-\s*/, ''))
    return c.length === 1 ? cloud + '/' + c[0] : null
  }
  for (const d of pick('OneDrive-SharedLibraries-', group)) {
    const child = ls(cloud + '/' + d).find(n => nfc(n) === nfc(leaf))
    if (child) return cloud + '/' + d + '/' + child
  }
  return null
}

// Encode each segment; unescape first so an already-encoded base isn't encoded twice. URLs use NFC (macOS file
// names are often stored decomposed).
function urlPath(p) {
  return p.split('/').filter(Boolean).map(s => { try { s = decodeURIComponent(s) } catch (e) {} return encodeURIComponent(nfc(s)) }).join('/')
}

// Upload state: 'done', 'pending', 'local' (not a synced item) or 'error: <reason>'.
// macOS's own "uploaded" flag stays true while an edited file re-uploads, so it only decides for errors and as a
// fallback. The real signal is OneDrive's sync database: it records a file's size and modification time once that
// version is on SharePoint.
function uploadState(p, acct) {
  const u = $.NSURL.fileURLWithPath(p) // a fresh NSURL each time: resource values are cached per instance
  const get = key => { const v = Ref(); return u.getResourceValueForKeyError(v, key, null) ? v[0] : null }
  const ubi = get($.NSURLIsUbiquitousItemKey)
  if (!ubi || !ObjC.unwrap(ubi)) return 'local'
  const err = get($.NSURLUbiquitousItemUploadingErrorKey)
  if (err && !err.isNil()) return 'error: ' + ObjC.unwrap(err.localizedDescription)
  const db = dbState(p, acct)
  if (db) return db
  const up = get($.NSURLUbiquitousItemIsUploadedKey)
  return up && ObjC.unwrap(up) ? 'done' : 'pending'
}

// 'done' if OneDrive's database has this file at its current size and modification time, 'pending' if not,
// null if the database can't be read.
function dbState(p, acct) {
  const attrs = fm.attributesOfItemAtPathError(p, null)
  if (attrs.isNil()) return null
  const size = Number(ObjC.unwrap(attrs.objectForKey($.NSFileSize)))
  const mtime = Math.floor(attrs.objectForKey($.NSFileModificationDate).timeIntervalSince1970)
  const db = acct + '/SyncEngineDatabase.db'
  if (!exists(db)) return null
  const q = 'select fileName from od_ClientFile_Records where size=' + size + ' and abs(lastChange-' + mtime + ')<=1'
  let rows
  try {
    rows = app.doShellScript('/usr/bin/sqlite3 ' + quoted('file:' + db + '?mode=ro') + ' ' + quoted(q))
  } catch (e) { return null }
  const name = nfc(p.split('/').pop()).toLowerCase()
  return rows.split(/[\r\n]+/).some(r => nfc(r).toLowerCase() === name) ? 'done' : 'pending'
}
function quoted(s) { return "'" + s.replace(/'/g, "'\\''") + "'" }

function run(argv) {
  const flags = argv.filter(a => a.startsWith('--'))
  const args = argv.filter(a => !a.startsWith('--'))
  const ms = mounts()

  if (flags.includes('--root')) {
    const m = ms.find(m => /-my\.sharepoint\.com\/personal\//i.test(m.url))
    if (!m) fail('No OneDrive for Business folder found: sign in to OneDrive with a work account and finish setup.')
    return m.mount + '/Artifacts'
  }
  if (flags.includes('--list')) return ms.map(m => m.mount + '\t' + m.url).join('\n')
  for (const f of flags) if (f !== '--no-wait') fail('Unknown option: ' + f, 2)
  if (args.length !== 1) fail('Pass one file path, or --list / --root.', 2)

  let full = args[0]
  if (full.startsWith('~/')) full = home + full.slice(1)
  if (!full.startsWith('/')) full = ObjC.unwrap(fm.currentDirectoryPath) + '/' + full
  full = ObjC.unwrap($(full).stringByStandardizingPath).replace(/\/+$/, '')

  // APFS ignores case and Unicode form, so match the same way; longest mount wins.
  const key = s => nfc(s).toLowerCase()
  const m = ms.filter(m => key(full) === key(m.mount) || key(full).startsWith(key(m.mount) + '/'))
    .sort((a, b) => b.mount.length - a.mount.length)[0]
  if (!m) fail('Not inside a synced SharePoint/OneDrive for Business library: ' + full + '. Run with --list to see synced libraries.')

  // Rebuild the path from the real names on disk so the URL has the right case. Cut in NFC: the typed path and
  // the mount may be in different Unicode forms, so their lengths differ.
  let exact = m.mount
  for (const seg of nfc(full).slice(nfc(m.mount).length).split('/').filter(Boolean)) {
    const hit = isDir(exact) ? ls(exact).find(n => key(n) === key(seg)) : null
    exact += '/' + (hit || seg)
  }
  let url = m.url.replace(/^(https:\/\/[^/]+).*$/, '$1') + '/' + urlPath(m.url.replace(/^https:\/\/[^/]+/, ''))
  const rel = urlPath(exact.slice(m.mount.length))
  if (rel) url += '/' + rel

  if (!flags.includes('--no-wait')) {
    if (!exists(exact)) {
      say('Warning: ' + exact + ' does not exist yet; the link will 404 until it does.')
    } else {
      const deadline = Date.now() + 60000
      let said = false
      for (;;) {
        const s = uploadState(exact, m.acct)
        if (s === 'done' || s === 'local') break
        if (s.startsWith('error')) { say('Warning: OneDrive reports a sync problem for this file (' + s.slice(7) + '). Check the OneDrive icon in the menu bar.'); break }
        if (Date.now() > deadline) { say('Warning: still uploading after 60 s; the link works once OneDrive finishes.'); break }
        if (!said) { say('Waiting for OneDrive to upload...'); said = true }
        delay(1)
      }
    }
  }
  return url
}
