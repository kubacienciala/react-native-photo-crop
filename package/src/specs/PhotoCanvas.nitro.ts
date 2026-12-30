import type { HybridView, HybridViewMethods, HybridViewProps } from 'react-native-nitro-modules';

export type PhotoMode = 'crop' | 'sticker';

/** `circle` is a guide for avatars. The saved file is a square. */
export type CropShape = 'rectangle' | 'circle';
export type PhotoFormat = 'jpeg' | 'heic' | 'png';

export interface SaveOptions {
  /** Defaults to `jpeg`. Android cannot write `heic`. */
  format?: PhotoFormat;
  /** 0 to 1, ignored by `png`. Defaults to 0.92. */
  quality?: number;
  /** Longest side in pixels. Never enlarges. Defaults to full resolution. */
  maxSize?: number;
}

export interface PhotoFile {
  uri: string;
  width: number;
  height: number;
}

export interface PhotoError {
  code: string;
  message: string;
}

export interface PhotoCanvasProps extends HybridViewProps {
  /** A `file://`, `http(s)://` or, on Android, `content://` URI, or the name of a bundled Android image. */
  source: string;
  /** `sticker` needs iOS 17. */
  mode: PhotoMode;
  /**
   * Width divided by height. 0 is a free crop. Rotating the photo turns the crop too.
   * Not called `aspectRatio`: React Native would treat that as a style and resize the view.
   */
  cropRatio: number;
  /** `circle` always crops 1:1. */
  cropShape: CropShape;
  /** What screen readers call the dial. */
  straightenLabel: string;
  onReady?: (photo: PhotoFile) => void;
  /** Number of subjects that can be lifted. */
  onSubjects?: (count: number) => void;
  onStickerLift?: (sticker: PhotoFile) => void;
  onError?: (error: PhotoError) => void;
}

export interface PhotoCanvasMethods extends HybridViewMethods {
  rotate(): void;
  reset(): void;
  /** Lifts the largest subject, like a long press on it. */
  liftSubject(): void;
  /** Writes the crop, with any stickers, to a file. Without straightening, no pixel is resampled. */
  save(options?: SaveOptions): Promise<PhotoFile>;
}

export type PhotoCanvas = HybridView<PhotoCanvasProps, PhotoCanvasMethods, { ios: 'swift'; android: 'kotlin' }>;
