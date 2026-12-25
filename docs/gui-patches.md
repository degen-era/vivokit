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

## Settings page & feature page cleanup (second pass)

| Patch | File | Effect |
|---|---|---|
| `settings-menu-arrays-prune` | `renderer.js` | settings sidebar/routes keep `通用设置 / 隐私保护 / 版本信息 / 意见反馈`; remove sync/account and featureSet (pcScreen/note/calendar/recorder/vTalk) sections |
| `common-hide-theme-option` | `renderer.js` | hide 外观主题色 selector in 通用设置 |
| `force-dark-theme-renderer` / `force-dark-theme-change` / `force-dark-theme-main` | `renderer.js`, `main.js` | force dark theme in renderer storage/changeTheme and main-process window/loading color fallbacks |
| `renew-vivokit-page` | `renderer.js` | restore 版本信息 page but remove update progress/check-update/download/old links & copyright; add vivokit slim info, non-official disclaimer and `https://github.com/xinvxueyuan/vivokit` patch link |
| `settings-default-common` / `settings-initial-key-common` | `renderer.js` | 设置 dialog opens 通用设置 by default instead of removed sync page |
| `common-hide-photo-backup` | `renderer.js` | remove 图片视频备份至 path option |
| `common-hide-device-backup` | `renderer.js` | remove 整机数据备份至 path option |
| `common-hide-ai-search` | `renderer.js` | remove AI搜索问答 switch |
| `common-hide-telemetry` | `renderer.js` | remove 用户体验改进计划/telemetry switch |
| `privacy-hide-calendar/todo/note/record` | `renderer.js` | home-privacy page: keep only 相册 privacy switch |
| `privacy-hide-screen-projection` | `renderer.js` | remove 手机投屏隐私保护 switch |
| `connection-hide-screen-functions` | `components-connection.js` | device feature menu: remove vivoScreen/extScreen actions |
| `connection-hide-removed-more-features` | `components-connection.js` | more-feature menu keeps super clipboard, **验证码接力 (VERIFY_CODE)** and **图片接力 (PICTURE_RELAY)**; remove share camera / call relay / notify relay / note interwork |
| `connection-usb-support-list` | `components-connection.js` | cloud-connect success dialog feature list: remove 投屏/键鼠协同/备份 |
| `device-hide-screen` / `device-hide-pc-mode` / `device-hide-ext-screen` / `device-hide-album-backup` | `137.js` | device card action buttons: remove 手机投屏 / 电脑模式 / 屏幕扩展 / 图片视频备份 (keep file manager / 随心传) |
| `settings-banner-hide-sync-cloud` | `app-components.js` | remove sync-switch / album optimize / cloud-space / mobile-sync banners on all pages |
| `album-hide-cloud-welcome` | `150.js` | album page disables cloud-album welcome/guide (`showWelcome=false`) |
| `feedback-filter-removed` | `renderer.js` | feedback type list excludes removed feature categories |
| `common-notify-text` | `renderer.js` | remove notes/calendar/notification-relay mentions from notify-off dialog |
| `hide-global-sync-button` | `renderer.js` | hide top-bar cloud sync button |
| `account-hide-space-buttons` | `renderer.js` | account center: hide 升级云空间/同步设置 buttons |

## Verification

Automated Windows Sandbox run (`out12`, installed + 由此开启 → close login → 设置 → 版本信息):
- `02-home.png`: dark theme applied to whole UI; sidebar only 首页/连接设备/相册/设置; home only 设备互联; login dialog without removed-feature promo slides
- `04-settings.png`: settings sidebar 通用设置 / 隐私保护 / 版本信息 / 意见反馈; 通用设置 has no 外观主题色 option
- `05-renew.png`: version page shows vivo办公套件 v7.2.1 header plus:
  - `vivokit 精简修补版 · 基于 vivo办公套件 7.2.1.0`
  - third-party/non-official disclaimer
  - `修补与更新发布：https://github.com/xinvxueyuan/vivokit`
  - no update/download buttons, no old协议/隐私/版权 links
- All 46 GUI patch rules applied and every patched JS file passed `node --check`

QR login completion and verification-code/picture relay UI require a real phone
session; the non-blocking login callback and restored relay menu entries are
covered by patch application + syntax check.
