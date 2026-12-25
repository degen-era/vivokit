# GUI patch rules

`scripts/repack-app.mjs` applies literal find/replace rules from
[`slim/gui-patches.json`](../slim/gui-patches.json) to the extracted ASAR files
in the staging directory before packing, and runs `node --check` on every
patched JS file. No vendor JS is stored in this repository — only rule
definitions.

## Login stuck after QR confirmation (fixed)

Symptom: after confirming QR login the account is already logged in in the
background, but the login dialog remains on screen showing a promo slide.

Cause: `handleLoginSuccess()` in `dist/electron/renderer.js` awaited
`setLoginMode`, `getFirstUserInfo`, `initAccountSetUpInfo` and
`triggerLoginCheckLocalData` before emitting `loginCallBack`. The data-sync /
account-setup steps wait on `SyncService`, which is removed in this slim build,
so the promise never settles and the dialog never closes.

Patch:
- make `getFirstUserInfo` / `initAccountSetUpInfo` fire-and-forget with
  `.catch()` (no await)
- drop `triggerLoginCheckLocalData` (SyncService websocket check)
- keep `clearSession` + `$emit("loginCallBack")` so the dialog closes immediately
- also make the iframe reload fallback path non-blocking
- hide the login-dialog promo swiper panel (`swipers` slides from remote config
  included removed features such as mirroring/data-sync/task-relay/remote)

## Hidden removed features in GUI

| Patch | File | Effect |
|---|---|---|
| `hide-removed-modules-sidebar` | `renderer.js` | sidebar module filter keeps only `album` (hides 原子笔记/日历/录音机/vivoControl) |
| `module-order-album-only` | `renderer.js` | `getModuleOrderList()` returns `["album"]` |
| `hide-tools-menu` | `renderer.js` | ToolsMenu/ToolsGuide (远程控制/vivoClaw entries) not rendered |
| `hide-home-calendar` | `137.js` | CalendarCard hidden on home page |
| `hide-home-todo` | `137.js` | TodoCard hidden |
| `hide-home-note` | `137.js` | NoteCard hidden |
| `hide-home-cloud` | `137.js` | CloudCard (联系人/浏览器/骚扰拦截/云盘/查找设备) hidden |
| `hide-home-record` | `137.js` | RecordCard hidden |
| `carousel-remove-1..6` | `components-connection.js` | remove 投屏/数据同步/任务接力/远程控制 slides from connection feature carousel; keep 文件访问 slide |

## Verification

Automated Windows Sandbox run (`out8`):
- Install exit 0; app launches to home/login state
- Window screenshot/`PrintWindow` shows:
  - sidebar only `首页 / 连接设备 / 相册 / 设置`
  - home page only `设备互联` card
  - login dialog displays login webview without removed-feature promo slides
- Patched JS files passed `node --check` during repack

QR login completion itself still requires a real phone scan; the non-blocking
callback change is covered by static patch application + syntax check.
