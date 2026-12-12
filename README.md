# @capgo/capacitor-file-picker

Let users pick files, images, videos and folders with the native pickers on iOS and Android, with a web fallback for files and media. Convert HEIC photos on iOS and copy picked files where you need them.

<a href="https://capgo.app/?ref=plugin_file_picker"><img src="https://capgo.app/readme-banner.svg?repo=Cap-go/capacitor-file-picker" alt="Capgo - Build Capacitor apps with AI, ship updates instantly" /></a>

<div align="center">
  <p><b>Capgo</b>: push fixes to your Capacitor users in minutes, build signed iOS and Android apps without a Mac, and roll back in one click.</p>
  <h2><a href="https://capgo.app/register/?ref=plugin_file_picker">➡️ Get started for free</a></h2>
  <p>14-day unlimited free trial. No credit card required</p>
</div>

> 🤖 **Building with an AI coding agent?** Install [Capgo skills](https://capgo.app/skills/?ref=plugin_file_picker) so Claude Code, Codex, Cursor, Copilot, or Gemini CLI know how to install and use `@capgo/capacitor-file-picker` in your Capacitor app: `npx skills add Cap-go/capgo-skills`. Then ask your agent: *"Add @capgo/capacitor-file-picker to my Capacitor app and wire it up."* [Agent setup guides](https://capgo.app/agents/?ref=plugin_file_picker) · [Hosted MCP](https://capgo.app/docs/ai/mcp/?ref=plugin_file_picker)

<p align="center">
  <img src="https://raw.githubusercontent.com/Cap-go/capacitor-file-picker/main/assets/github-social-preview.png" alt="@capgo/capacitor-file-picker for Capacitor apps" width="300" />
</p>

## Built and maintained with AI

We build, improve and fix our plugins with heavy use of AI, so issues usually get fixed in under a day and pull requests get feedback the same day. A human still reviews, tests and merges 50+ pull requests daily.

- Most plugin issues get a fix pull request the same day, often within a couple of hours, and are usually resolved in one to two days.
- Every pull request goes through our AI review system, usually within minutes.
- Our AI pre-checks tests, code review, conventions and security, then a human reviews, tests and merges.
- A human, Martin, reviews, tests and merges 50+ pull requests every day.
- In the last 90 days, 95% of plugin issues were resolved.

[Learn more about how we build with AI](https://capgo.app/docs/plugins/ai-engineering/)

## Key features

- **Foldable ready**: tested on iPhone Duo. See [Foldables, tablets and split screen](#foldables-tablets-and-split-screen).
- **Cloud files that just work**: iCloud Drive, OneDrive, Google Drive and Google Photos items are copied to a local path, and items that fail come back in `failures` instead of breaking the whole pick. See [Cloud files and partial failures](#cloud-files-and-partial-failures).
- **Files**: `pickFiles()` picks one or more files of any type.
- **Media**: `pickImages()`, `pickVideos()` and `pickMedia()` open the photo library picker on iOS and Android. On web they open the browser file picker filtered by type.
- **Folders**: `pickDirectory()` returns a directory on iOS and Android.
- **HEIC and copy**: `convertHeicToJpeg()` converts photos on iOS and `copyFile()` copies a picked file to a new location.
- **Picker events**: a `pickerDismissed` listener plus storage permission helpers.
- **Platforms**: iOS, Android and Web. Directory picking, HEIC conversion and file copy are native only.

## Why Capacitor File Picker?

A comprehensive file picker plugin with **full native support** for iOS and Android:

- **Pick Files** - Select any file type with MIME type filtering
- **Pick Images** - Native photo library picker with multi-select
- **Pick Videos** - Native video picker with duration and dimensions
- **Pick Media** - Combined image and video picker
- **Pick Directory** - Select folders (Android/iOS)
- **HEIC to JPEG** - Convert HEIC images to JPEG (iOS only)
- **Copy Files** - Copy files to new locations
- **File Metadata** - Get size, dimensions, duration, and more


## Documentation

The most complete doc is available here: https://capgo.app/docs/plugins/file-picker/

## Compatibility

| Plugin version | Capacitor compatibility | Maintained |
| -------------- | ----------------------- | ---------- |
| v9.\*.\* | v9.\*.\* | ✅ |
| v8.\*.\* | v8.\*.\* | On demand |
| v7.\*.\*       | v7.\*.\*                | On demand   |
| v6.\*.\*       | v6.\*.\*                | ❌          |
| v5.\*.\*       | v5.\*.\*                | ❌          |

> **Note:** The major version of this plugin follows the major version of Capacitor. Use the version that matches your Capacitor installation (e.g., plugin v9 for Capacitor 9). Only the latest major version is actively maintained.

## Migrating from v8 to v9

v9 of `@capgo/capacitor-file-picker` targets Capacitor 9. Update Capacitor and this plugin together, then sync the native projects:

```bash
npm install @capacitor/core@^9.0.0 @capacitor/cli@^9.0.0 @capacitor/ios@^9.0.0 @capacitor/android@^9.0.0 @capgo/capacitor-file-picker@^9.0.0
npx cap sync
```

Capacitor 9 needs Node.js 24+, iOS 16+ (Xcode 27) and Android minSdk 26 / compileSdk 37. Follow the official [Capacitor 9 update guide](https://capacitorjs.com/docs/updating/9-0) for the app side changes.

No plugin API was removed: the JavaScript API of v9 is the same as v8.

## Cloud files and partial failures

Pick files and media straight from iCloud Drive, OneDrive, Google Drive or Google Photos, even when they are not downloaded on the device yet.

- **Readable local paths**: every returned `path` is a local copy your app can read right away, on iOS and Android.
- **No frozen UI**: Android copies picked items on a background thread, so large cloud downloads never block the main thread.
- **Partial results on iOS and Android**: if one item cannot be loaded, the rest still come back in `files`, and the failed item is listed in `failures` with its selection `index`, `name`, a `reason` (`gone`, `denied`, `transient` or `timeout`) and a `message`. On web, `pickFiles({ readData: true })` rejects the whole call if the browser cannot read one of the files.
- **Your timeout**: `copyTimeoutMs` sets how long each item may take to download and copy (default 180000 ms, max 600000 ms).
- **Selection order kept**: `files` follow the order the user picked them in.

```typescript
import { CapgoFilePicker } from '@capgo/capacitor-file-picker';

const { files, failures = [] } = await CapgoFilePicker.pickFiles({ limit: 0, copyTimeoutMs: 120000 });

for (const failure of failures) {
  console.warn(`Item ${failure.index} (${failure.name || 'unknown'}) failed: ${failure.reason}`);
}
```

## Foldables, tablets and split screen

Picking works the same folded or unfolded, including a fold or unfold while the picker is open.

- **iPhone Duo**: tested on the iPhone Duo simulator (iOS 27.2) on the folded cover screen, the unfolded inner screen, and through a live fold and unfold.
- **Android foldables (Galaxy Z Fold, Pixel Fold), tablets and multi-window**: picker options such as the selection limit (`limit` on `pickImages`, `pickVideos` and `pickFiles`) survive the screen restart a fold can cause. If Android recreates your activity while a picker is open, the result arrives through the `appRestoredResult` event of `@capacitor/app` instead of the original promise, so listen for it.

## Install

You can use our AI-Assisted Setup to install the plugin. Add the Capgo skills to your AI tool using the following command:

```bash
npx skills add https://github.com/cap-go/capacitor-skills --skill capacitor-plugins
```

Then use the following prompt:

```text
Use the `capacitor-plugins` skill from `cap-go/capacitor-skills` to install the `@capgo/capacitor-file-picker` plugin in my project.
```

If you prefer Manual Setup, install the plugin by running the following commands and follow the platform-specific instructions below:

```bash
npm install @capgo/capacitor-file-picker
npx cap sync
```

## Requirements

- iOS: iOS 15.0+
- Android: API 24+ (Android 7.0+)
- Web: Modern browsers with File API support

## Android media permissions and Google Play review

This plugin is designed around user-selected picker flows such as `pickFiles()`, `pickImages()`, `pickVideos()`, `pickMedia()`, and `pickDirectory()`. For one-time or infrequent file, image, or video selection, use these picker methods and avoid adding broad media permissions to your app manifest.

Google Play only allows `READ_MEDIA_IMAGES` and `READ_MEDIA_VIDEO` when photo or video access is directly related to your app's core purpose and picker alternatives are not sufficient. Do not request or retain these permissions only to let a user choose files, images, or videos.

Before publishing an app that declares these permissions:

- Make sure broad photo or video library access is required for the app's core functionality.
- Be ready to justify why Android Photo Picker or this plugin's picker methods are not sufficient.
- Remove broad media permissions if the app can work with user-selected files only.

If Google Play review rejects the app with a message like `Photo and Video Permissions policy: Permission use is not directly related to your app's core purpose`, remove the broad media permissions and rely on this plugin's picker APIs instead.

For apps coming from `@capgo/capacitor-file`, a custom media browser, or another broad-storage flow, the recommended alternative is `@capgo/capacitor-file-picker` with `pickImages()`, `pickVideos()`, `pickMedia()`, or `pickFiles()`.

See Google's [Photo and Video Permissions policy](https://support.google.com/googleplay/android-developer/answer/14115180) for the current review requirements.

<!-- capgo-related-plugins:start -->
## Related Capgo Plugins

### Looking for a smaller, single-purpose plugin?

If you only need one isolated capability from this plugin without the full feature set:

- [`@capgo/capacitor-photo-library`](https://github.com/Cap-go/capacitor-photo-library) ([docs](https://capgo.app/docs/plugins/photo-library/)) — Focused alternative if you only need Selecting user photos and videos from the device photo library (`pickMedia`). Choose `capacitor-photo-library` when you want to build your own custom HTML photo gallery UI by listing albums (`getAlbums`), paginating the library (`getLibrary`), and loading thumbnail URLs (`getThumbnailUrl`).

### Complementary Capgo plugins

- [`@capgo/capacitor-media-saver`](https://github.com/Cap-go/capacitor-media-saver) ([docs](https://capgo.app/docs/plugins/media-saver/)) — Saving photos, videos, and GIFs to the native Camera Roll / Android Gallery (Scoped Storage) and creating albums. Write-side counterpart to `capacitor-file-picker` and `capacitor-photo-library`.

<!-- capgo-related-plugins:end -->

## API

<docgen-index>

* [`pickFiles(...)`](#pickfiles)
* [`pickImages(...)`](#pickimages)
* [`pickVideos(...)`](#pickvideos)
* [`pickMedia(...)`](#pickmedia)
* [`pickDirectory()`](#pickdirectory)
* [`convertHeicToJpeg(...)`](#convertheictojpeg)
* [`copyFile(...)`](#copyfile)
* [`checkPermissions()`](#checkpermissions)
* [`requestPermissions()`](#requestpermissions)
* [`addListener('pickerDismissed', ...)`](#addlistenerpickerdismissed-)
* [`removeAllListeners()`](#removealllisteners)
* [`getPluginVersion()`](#getpluginversion)
* [Interfaces](#interfaces)
* [Type Aliases](#type-aliases)

</docgen-index>

<docgen-api>
<!--Update the source file JSDoc comments and rerun docgen to update the docs below-->

Capacitor File Picker Plugin interface for selecting files, images, videos, and directories.

### pickFiles(...)

```typescript
pickFiles(options?: PickFilesOptions | undefined) => Promise<PickFilesResult>
```

Pick one or more files from the device.

| Param         | Type                                                          | Description                 |
| ------------- | ------------------------------------------------------------- | --------------------------- |
| **`options`** | <code><a href="#pickfilesoptions">PickFilesOptions</a></code> | - Options for picking files |

**Returns:** <code>Promise&lt;<a href="#pickfilesresult">PickFilesResult</a>&gt;</code>

**Since:** 8.0.0

--------------------


### pickImages(...)

```typescript
pickImages(options?: PickMediaOptions | undefined) => Promise<PickFilesResult>
```

Pick one or more images from the gallery.
Android/iOS only.
On Android, `limit` is enforced by the system photo picker when available
(Android 13+, or Android 11-12 with the Google Play system photo picker extension).
Older Android versions may allow selecting more items than `limit`; results are
truncated to `limit` before they are returned.

| Param         | Type                                                          | Description                  |
| ------------- | ------------------------------------------------------------- | ---------------------------- |
| **`options`** | <code><a href="#pickmediaoptions">PickMediaOptions</a></code> | - Options for picking images |

**Returns:** <code>Promise&lt;<a href="#pickfilesresult">PickFilesResult</a>&gt;</code>

**Since:** 8.0.0

--------------------


### pickVideos(...)

```typescript
pickVideos(options?: PickMediaOptions | undefined) => Promise<PickFilesResult>
```

Pick one or more videos from the gallery.
Android/iOS only.
On Android, `limit` is enforced by the system photo picker when available
(Android 13+, or Android 11-12 with the Google Play system photo picker extension).
Older Android versions may allow selecting more items than `limit`; results are
truncated to `limit` before they are returned.

| Param         | Type                                                          | Description                  |
| ------------- | ------------------------------------------------------------- | ---------------------------- |
| **`options`** | <code><a href="#pickmediaoptions">PickMediaOptions</a></code> | - Options for picking videos |

**Returns:** <code>Promise&lt;<a href="#pickfilesresult">PickFilesResult</a>&gt;</code>

**Since:** 8.0.0

--------------------


### pickMedia(...)

```typescript
pickMedia(options?: PickMediaOptions | undefined) => Promise<PickFilesResult>
```

Pick one or more images or videos from the gallery.
Android/iOS only.

| Param         | Type                                                          | Description                 |
| ------------- | ------------------------------------------------------------- | --------------------------- |
| **`options`** | <code><a href="#pickmediaoptions">PickMediaOptions</a></code> | - Options for picking media |

**Returns:** <code>Promise&lt;<a href="#pickfilesresult">PickFilesResult</a>&gt;</code>

**Since:** 8.0.0

--------------------


### pickDirectory()

```typescript
pickDirectory() => Promise<PickDirectoryResult>
```

Pick a directory from the device.
Android/iOS only.

**Returns:** <code>Promise&lt;<a href="#pickdirectoryresult">PickDirectoryResult</a>&gt;</code>

**Since:** 8.0.0

--------------------


### convertHeicToJpeg(...)

```typescript
convertHeicToJpeg(options: ConvertHeicToJpegOptions) => Promise<ConvertHeicToJpegResult>
```

Convert a HEIC image to JPEG format.
iOS only.

| Param         | Type                                                                          | Description                  |
| ------------- | ----------------------------------------------------------------------------- | ---------------------------- |
| **`options`** | <code><a href="#convertheictojpegoptions">ConvertHeicToJpegOptions</a></code> | - Options for the conversion |

**Returns:** <code>Promise&lt;<a href="#convertheictojpegresult">ConvertHeicToJpegResult</a>&gt;</code>

**Since:** 8.0.0

--------------------


### copyFile(...)

```typescript
copyFile(options: CopyFileOptions) => Promise<void>
```

Copy a file to a new location.

| Param         | Type                                                        | Description                    |
| ------------- | ----------------------------------------------------------- | ------------------------------ |
| **`options`** | <code><a href="#copyfileoptions">CopyFileOptions</a></code> | - Options for copying the file |

**Since:** 8.0.0

--------------------


### checkPermissions()

```typescript
checkPermissions() => Promise<PermissionStatus>
```

Check broad storage or media permission state.
Picker-only flows should not gate `pickFiles()`, `pickImages()`,
`pickVideos()`, or `pickMedia()` on this permission on Android 13+.
Android only.

**Returns:** <code>Promise&lt;<a href="#permissionstatus">PermissionStatus</a>&gt;</code>

**Since:** 8.0.0

--------------------


### requestPermissions()

```typescript
requestPermissions() => Promise<PermissionStatus>
```

Request broad storage or media permissions.
Do not request or declare `READ_MEDIA_IMAGES` or `READ_MEDIA_VIDEO`
only to use picker APIs. Google Play allows these permissions only
when picker alternatives are not sufficient for core app functionality.
Use `@capgo/capacitor-file-picker` picker methods instead for
user-selected file, image, or video access.
Android only.

**Returns:** <code>Promise&lt;<a href="#permissionstatus">PermissionStatus</a>&gt;</code>

**Since:** 8.0.0

--------------------


### addListener('pickerDismissed', ...)

```typescript
addListener(eventName: 'pickerDismissed', listenerFunc: PickerDismissedListener) => Promise<PluginListenerHandle>
```

Add a listener for the picker dismissed event.
iOS only.

| Param              | Type                                                                        | Description             |
| ------------------ | --------------------------------------------------------------------------- | ----------------------- |
| **`eventName`**    | <code>'pickerDismissed'</code>                                              | - The event name        |
| **`listenerFunc`** | <code><a href="#pickerdismissedlistener">PickerDismissedListener</a></code> | - The listener function |

**Returns:** <code>Promise&lt;<a href="#pluginlistenerhandle">PluginListenerHandle</a>&gt;</code>

**Since:** 8.0.0

--------------------


### removeAllListeners()

```typescript
removeAllListeners() => Promise<void>
```

Remove all listeners for this plugin.

**Since:** 8.0.0

--------------------


### getPluginVersion()

```typescript
getPluginVersion() => Promise<{ version: string; }>
```

Get the native Capacitor plugin version.

**Returns:** <code>Promise&lt;{ version: string; }&gt;</code>

**Since:** 8.0.0

--------------------


### Interfaces


#### PickFilesResult

Result of picking files.

| Prop           | Type                       | Description                                                                                                                          |
| -------------- | -------------------------- | ------------------------------------------------------------------------------------------------------------------------------------ |
| **`files`**    | <code>PickedFile[]</code>  | Array of picked files                                                                                                                |
| **`failures`** | <code>PickFailure[]</code> | Items the user selected but could not be loaded. Omitted when empty on web for backwards compatibility; native platforms include it. |


#### PickedFile

Represents a picked file.

| Prop             | Type                | Description                                                             |
| ---------------- | ------------------- | ----------------------------------------------------------------------- |
| **`name`**       | <code>string</code> | The name of the file                                                    |
| **`path`**       | <code>string</code> | The path to the file                                                    |
| **`mimeType`**   | <code>string</code> | The MIME type of the file                                               |
| **`size`**       | <code>number</code> | The size of the file in bytes                                           |
| **`data`**       | <code>string</code> | The base64 encoded data of the file. Only present if readData was true. |
| **`blob`**       | <code>Blob</code>   | The Blob instance of the file. Web only.                                |
| **`width`**      | <code>number</code> | Width in pixels (images/videos only)                                    |
| **`height`**     | <code>number</code> | Height in pixels (images/videos only)                                   |
| **`duration`**   | <code>number</code> | Duration in seconds (videos only)                                       |
| **`modifiedAt`** | <code>number</code> | Last modified timestamp in milliseconds                                 |


#### PickFailure

A picked item that could not be loaded.

| Prop          | Type                                                            | Description                                                                                                                                                                                                                                        |
| ------------- | --------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **`index`**   | <code>number</code>                                             | Zero-based index in the user's selection order                                                                                                                                                                                                     |
| **`name`**    | <code>string</code>                                             | Display name when known. Omitted or an empty string when the name could not be determined. Native code may also use generated placeholders such as `file` on Android or `file.mov` on iOS when metadata is missing before a timeout or load error. |
| **`reason`**  | <code><a href="#pickfailurereason">PickFailureReason</a></code> |                                                                                                                                                                                                                                                    |
| **`message`** | <code>string</code>                                             | Human-readable detail                                                                                                                                                                                                                              |


#### PickFilesOptions

Options for picking files.

| Prop                | Type                  | Description                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                              | Default             |
| ------------------- | --------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------- |
| **`types`**         | <code>string[]</code> | List of accepted MIME types or file extensions. On iOS, only MIME types are supported. Examples: ['image/*'], ['application/pdf'], ['.pdf', '.doc']                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      |                     |
| **`limit`**         | <code>number</code>   | Maximum number of files to pick. Set to 0 for unlimited (platform default). On Android the system file chooser cannot cap the selection, so extra files are dropped and only the first `limit` files are returned.                                                                                                                                                                                                                                                                                                                                                                                                                                       | <code>0</code>      |
| **`readData`**      | <code>boolean</code>  | Whether to read the file data as base64. Note: Reading large files may cause memory issues. On iOS, the native read and base64 encode after the file is local shares the per-item `copyTimeoutMs` budget rather than running without a limit.                                                                                                                                                                                                                                                                                                                                                                                                            | <code>false</code>  |
| **`copyTimeoutMs`** | <code>number</code>   | Maximum time in milliseconds to wait for each picked item to be copied or loaded on native platforms. Items that exceed this limit are reported in `failures` with reason `timeout`. Web uses the browser file input and does not enforce this timeout. On iOS, `UIDocumentPickerViewController` may import cloud documents before the plugin receives a local copy URL, so that system import phase is outside this budget. When `readData` is true, iOS may still read and base64-encode the full file after the copy URL is available; that read is raced against the remaining budget per item and can still fail with `timeout` when it exceeds it. | <code>180000</code> |


#### PickMediaOptions

Options for picking media (images/videos).

| Prop                  | Type                 | Description                                                                                                                                                                                                                                                                                                                                                                                                                  | Default             |
| --------------------- | -------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------- |
| **`limit`**           | <code>number</code>  | Maximum number of files to pick. Set to 0 for unlimited (platform default). On Android, when the system photo picker is available, the platform enforces this limit (capped by the device maximum). On older Android versions the picker may not enforce the limit; the plugin truncates the returned list to this value when needed.                                                                                        | <code>0</code>      |
| **`readData`**        | <code>boolean</code> | Whether to read the file data as base64. Note: Reading large files may cause memory issues. On iOS, the native read and base64 encode after PHPicker delivers the file shares the per-item `copyTimeoutMs` budget rather than running without a limit.                                                                                                                                                                       | <code>false</code>  |
| **`skipTranscoding`** | <code>boolean</code> | iOS only: Skip transcoding of videos.                                                                                                                                                                                                                                                                                                                                                                                        | <code>false</code>  |
| **`ordered`**         | <code>boolean</code> | iOS 15+ only: Show ordered selection badges.                                                                                                                                                                                                                                                                                                                                                                                 | <code>false</code>  |
| **`copyTimeoutMs`**   | <code>number</code>  | Maximum time in milliseconds to wait for each picked item to be copied or loaded on native platforms. Items that exceed this limit are reported in `failures` with reason `timeout`. Web does not enforce this timeout. When `readData` is true on iOS, reading and base64-encoding the local file after PHPicker delivers it is raced against the remaining per-item budget and can fail with `timeout` when it exceeds it. | <code>180000</code> |


#### PickDirectoryResult

Result of picking a directory.

| Prop       | Type                | Description                        |
| ---------- | ------------------- | ---------------------------------- |
| **`path`** | <code>string</code> | The path to the selected directory |


#### ConvertHeicToJpegResult

Result of HEIC to JPEG conversion.

| Prop       | Type                | Description                         |
| ---------- | ------------------- | ----------------------------------- |
| **`path`** | <code>string</code> | The path to the converted JPEG file |


#### ConvertHeicToJpegOptions

Options for converting HEIC to JPEG.

| Prop          | Type                | Description                                   | Default          |
| ------------- | ------------------- | --------------------------------------------- | ---------------- |
| **`path`**    | <code>string</code> | The path to the HEIC file to convert          |                  |
| **`quality`** | <code>number</code> | The compression quality for JPEG (0.0 - 1.0). | <code>0.9</code> |


#### CopyFileOptions

Options for copying a file.

| Prop            | Type                 | Description                                 | Default            |
| --------------- | -------------------- | ------------------------------------------- | ------------------ |
| **`from`**      | <code>string</code>  | Source file path                            |                    |
| **`to`**        | <code>string</code>  | Destination file path                       |                    |
| **`overwrite`** | <code>boolean</code> | Whether to overwrite if destination exists. | <code>false</code> |


#### PermissionStatus

Permission status for file access.

| Prop                      | Type                                                        | Description                                                                                                                                            |
| ------------------------- | ----------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------ |
| **`readExternalStorage`** | <code><a href="#permissionstate">PermissionState</a></code> | Whether broad external storage or media permission is granted. Picker APIs that return user-selected files usually do not require this on Android 13+. |
| **`accessMediaLocation`** | <code><a href="#permissionstate">PermissionState</a></code> | Whether permission to access media location is granted                                                                                                 |


#### PluginListenerHandle

| Prop         | Type                                      |
| ------------ | ----------------------------------------- |
| **`remove`** | <code>() =&gt; Promise&lt;void&gt;</code> |


### Type Aliases


#### PickFailureReason

Reason a picked item could not be loaded.

<code>'gone' | 'denied' | 'transient' | 'timeout'</code>


#### PermissionState

<code>'prompt' | 'prompt-with-rationale' | 'granted' | 'denied'</code>


#### PickerDismissedListener

Listener callback for picker dismissed event.

<code>(event: null): void</code>

</docgen-api>
