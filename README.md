# react-native-photo-crop

Native photo cropping for React Native, on iOS and Android. The gestures, the frame and the saving are all
native, in Swift and Kotlin, built with [Nitro](https://nitro.margelo.com).

<img src="https://raw.githubusercontent.com/kubacienciala/react-native-photo-crop/main/docs/demo.gif" height="500" alt="Cropping, straightening and rotating a photo">
<img src="https://raw.githubusercontent.com/kubacienciala/react-native-photo-crop/main/docs/stickers.gif" height="500" alt="Lifting a dog off a photo as a sticker, then moving, scaling and turning copies of it">

- **Crop**: pan, pinch and drag the handles. Free, any fixed ratio, or a circle for avatars
- **Straighten** by up to 45° with a dial. Empty corners never get into the crop
- **Rotate** by 90°
- **Save** as JPEG, HEIC or PNG, at full resolution or up to a size you choose. Unless you straighten or
  shrink the photo, no pixel is resampled
- **Private**: location and other metadata are left out, and the color profile is kept
- **Your own interface**: it is a view, not a screen, so the buttons around it are yours
- **Stickers** (iOS 17 and later): touch and hold a person, a pet or a thing to lift it off its background

## Install

```bash
npm install react-native-photo-crop react-native-nitro-modules
```

Then build the app again: `npx expo run:ios` and `npx expo run:android` with Expo, or `pod install` without it.

Needs the New Architecture, iOS 16.4 and Android 7 or later. It does not run in Expo Go.
Tested with React Native 0.88 and Expo SDK 58.

## Use

```tsx
import { useRef, useState } from 'react';
import { Button, View } from 'react-native';
import { PhotoCanvas, PhotoPicker, type PhotoCanvasRef } from 'react-native-photo-crop';

export function CropScreen({ onDone }: { onDone: (uri: string) => void }) {
  const canvas = useRef<PhotoCanvasRef>(null);
  const [source, setSource] = useState<string>();

  async function pick() {
    const photo = await PhotoPicker.pick();
    if (photo) setSource(photo.uri);
  }

  async function save() {
    const photo = await canvas.current?.save({ maxSize: 2048 });
    if (photo) onDone(photo.uri);
  }

  if (!source) return <Button title="Choose a photo" onPress={pick} />;
  return (
    <View style={{ flex: 1 }}>
      <PhotoCanvas ref={canvas} style={{ flex: 1 }} source={source} cropRatio={1} />
      <Button title="Rotate" onPress={() => canvas.current?.rotate()} />
      <Button title="Save" onPress={save} />
    </View>
  );
}
```

[`example/App.tsx`](https://github.com/kubacienciala/react-native-photo-crop/blob/main/example/App.tsx) is a
complete editor.

## `<PhotoCanvas>`

Takes all `View` props, and:

| Prop | Default | |
| --- | --- | --- |
| `source` | required | `file://` or `https://` URI, or `require('./photo.jpg')`. On Android also `content://` |
| `cropRatio` | `0` | Width divided by height. `0` is a free crop |
| `cropShape` | `'rectangle'` | `'circle'` crops 1:1 behind a round window. The saved file is a square |
| `mode` | `'crop'` | `'sticker'` hides the frame and lets subjects be lifted, on iOS only |
| `straightenLabel` | `'Straighten'` | What VoiceOver and TalkBack call the dial |
| `onReady` | | The photo is on screen. Gets its full `width` and `height` |
| `onError` | | Gets a `PhotoError` |
| `onSubjects` | | How many subjects can be lifted |
| `onStickerLift` | | A subject was lifted. Gets a PNG file of it |

Methods on the ref:

| Method | |
| --- | --- |
| `save(options?)` | Writes the crop to a file. Resolves to `{ uri, width, height }` |
| `rotate()` | Turns the photo by 90° counterclockwise. The crop turns too, so 9:16 becomes 16:9 |
| `reset()` | Undoes everything |
| `liftSubject()` | Lifts the largest subject, like a long press on it |

Options of `save`:

| Option | Default | |
| --- | --- | --- |
| `format` | `'jpeg'` | `'jpeg'`, `'png'` or, on iOS only, `'heic'` |
| `quality` | `0.92` | From 0 to 1. PNG ignores it |
| `maxSize` | full resolution | Longest side in pixels. Never enlarges |

Files are written to the temporary folder, which the system may empty. Move the ones you want to keep.

## `PhotoPicker.pick()`

Opens the system photo picker, which needs no permission. Resolves to `{ uri, width, height }`, or to
`undefined` when cancelled. You can use any other picker too: `<PhotoCanvas>` only needs a URI.

## Errors

`save`, `pick` and `onError` give a `PhotoError` with a `code`:

| Code | |
| --- | --- |
| `INVALID_SOURCE` | `source` is not a URI that can be opened |
| `DOWNLOAD` | The photo could not be downloaded |
| `UNREADABLE_PHOTO` | The file is missing, damaged or not a photo |
| `NO_PHOTO` | `save` was called before `onReady` |
| `MEMORY` | The photo is too large for this device |
| `WRITE` | The file could not be written, usually because the disk is full |
| `UNSUPPORTED_FORMAT` | Android cannot write HEIC |
| `BUSY`, `NO_SCREEN` | The picker is already open, or there is no screen to show it on |
| `UNSUPPORTED`, `UNSUPPORTED_IOS`, `SIMULATOR` | Stickers need iOS 17 and a real iPhone |
| `NO_SUBJECT` | Nothing in the photo stands out from the background |

## Benchmark

Median time to save a square crop at full size, next to the cropper of `react-native-image-crop-picker` 0.52.0:

| Photo | iOS, this library | iOS, image-crop-picker | Android, this library | Android, image-crop-picker |
| --- | --- | --- | --- | --- |
| 12 MP | 217 ms | 697 ms | 176 ms | 940 ms |
| 48 MP | 730 ms | 1023 ms | 528 ms | 3432 ms |

Measured on a simulator and an emulator, not on phones. On iOS most of the difference is the time
image-crop-picker takes to close its own screen. Memory, quality and the method are in
[the full benchmark](https://github.com/kubacienciala/react-native-photo-crop/blob/main/docs/benchmark.md).

## Limits

- HDR gain maps are not kept, so HDR photos are saved as standard ones
- No web support

## Work on the library

```bash
npm install
npm run codegen     # after changes in package/src/specs
npm run typecheck
npm test            # crop geometry, needs a Mac
cd example && npx expo run:ios
```

The library is in `package/`, the example in `example/`. The sample picture and the icon are our own drawings.

## License

MIT
