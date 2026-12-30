# Benchmark

`react-native-photo-crop` 1.0.0 against the cropper of `react-native-image-crop-picker` 0.52.0 (TOCropViewController on iOS, uCrop on Android).

Both run in one release app (Expo 58, React Native 0.88), on the same photos, with the same square crop from the middle, the same output size and JPEG quality 0.92. Each case runs 7 times in alternating order. The first run is a warm-up, and the numbers are medians of the other 6.

**These numbers come from an iPhone 18 Pro simulator and an Android 15 emulator on one Mac.** Use them to compare the two libraries, not to predict times on a phone.

## Time to save

From the tap on Done, or the call to `save()`, until JavaScript has the file.

| Photo → output | iOS, this library | iOS, image-crop-picker | Android, this library | Android, image-crop-picker |
| --- | --- | --- | --- | --- |
| 12 MP → 3024 px | 217 ms | 697 ms | 176 ms | 940 ms |
| 12 MP → 512 px | 170 ms | 653 ms | 88 ms | 668 ms |
| 48 MP → 6048 px | 730 ms | 1023 ms | 528 ms | 3432 ms |
| 48 MP → 512 px | 499 ms | 832 ms | 192 ms | 2423 ms |

On iOS the difference is not faster image processing. image-crop-picker writes the file sooner (183 against 214 ms, and 510 against 727 ms for the full sizes), then waits about half a second for its screen to close before it answers. This library has no screen of its own to close.

On Android the processing itself is faster. uCrop saves the crop to a file first, and image-crop-picker then reads, scales and compresses it again.

## Time to open

Until the photo is shown and can be cropped.

| Photo | iOS, this library | iOS, image-crop-picker | Android, this library | Android, image-crop-picker |
| --- | --- | --- | --- | --- |
| 12 MP | 179 ms | 182 ms | 112 ms | 138 ms |
| 48 MP | 361 ms | 537 ms | 248 ms | 516 ms |

## Memory

Highest memory use above the level before opening, from opening to the saved file. Physical footprint on iOS, resident memory on Android.

| Photo → output | iOS, this library | iOS, image-crop-picker | Android, this library | Android, image-crop-picker |
| --- | --- | --- | --- | --- |
| 12 MP → 3024 px | 131 MB | 167 MB | 49 MB | 137 MB |
| 48 MP → 6048 px | 552 MB | 706 MB | 202 MB | 469 MB |

Resident memory on Android moves with garbage collection, so treat it as an estimate.

## Quality

PSNR against the same area of the original photo. Higher is better, and files are within 1% in size at full size.

| Photo → output | iOS, this library | iOS, image-crop-picker | Android, this library | Android, image-crop-picker |
| --- | --- | --- | --- | --- |
| 12 MP → 3024 px | 37.6 dB | 33.1 dB | 32.0 dB | 31.2 dB |
| 12 MP → 512 px | 27.3 dB | 27.7 dB | 28.1 dB | 25.4 dB |
| 48 MP → 6048 px | 40.5 dB | 35.2 dB | 34.0 dB | 33.3 dB |
| 48 MP → 512 px | 27.2 dB | 27.3 dB | 27.4 dB | 25.3 dB |

For the 512 px outputs the reference is a plain average of the covered pixels, so a difference below 1 dB says little. There the two libraries are equal on iOS.

## Not measured

- Real phones
- Real photos. The two test photos are generated: random detail at every scale plus thin lines
- HEIC, Display P3 and photos with EXIF rotation

image-crop-picker does more than crop: it also has a multi-photo picker, a camera and video.

## Run it yourself

The code is in [`benchmark`](../benchmark). Copy `App.tsx` and `modules` to a new Expo app with both libraries installed, make the photos with `photo.swift` and put them in the app's documents folder (iOS) or external files folder (Android). The app writes `results.txt` there, `summary.py` prints the medians and `quality.swift` the PSNR.

On Android turn R8 off, because the benchmark presses Done through uCrop's own method names. In a new app, uCrop also crashed on opening until `androidx.transition:transition` was added to the app's dependencies.
