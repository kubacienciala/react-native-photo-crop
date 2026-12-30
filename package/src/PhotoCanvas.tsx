import { forwardRef, useImperativeHandle, useMemo, useRef } from 'react';
import { Image, type ViewProps } from 'react-native';
import { callback, getHostComponent, type HybridRef } from 'react-native-nitro-modules';

import PhotoCanvasConfig from '../nitrogen/generated/shared/json/PhotoCanvasConfig.json';
import { PhotoError, withCode } from './PhotoError';
import type {
  CropShape,
  PhotoCanvasMethods,
  PhotoCanvasProps as NativeProps,
  PhotoFile,
  PhotoMode,
  SaveOptions,
} from './specs/PhotoCanvas.nitro';

type NativeRef = HybridRef<NativeProps, PhotoCanvasMethods>;

const NativePhotoCanvas = getHostComponent<NativeProps, PhotoCanvasMethods>('PhotoCanvas', () => PhotoCanvasConfig);

export interface PhotoCanvasProps extends ViewProps {
  /**
   * The photo to edit: a `file://` or `https://` URI, or `require('./photo.jpg')`.
   * On Android also a `content://` URI.
   */
  source: string | number;
  /** Defaults to `crop`. `sticker` works on iOS 17 and later. */
  mode?: PhotoMode;
  /**
   * Width divided by height. Defaults to 0, a free crop. Rotating the photo turns the crop too.
   * Not called `aspectRatio`: React Native would treat that as a style and resize the view.
   */
  cropRatio?: number;
  /** Defaults to `rectangle`. `circle` always crops 1:1. */
  cropShape?: CropShape;
  /** What screen readers call the dial. Defaults to `Straighten`. */
  straightenLabel?: string;
  /** The photo is on screen. `width` and `height` are its full size in pixels. */
  onReady?: (photo: PhotoFile) => void;
  /** Number of subjects that can be lifted, after `mode` changes to `sticker`. */
  onSubjects?: (count: number) => void;
  /** A subject was lifted. The file is the sticker alone, on a transparent background. */
  onStickerLift?: (sticker: PhotoFile) => void;
  /** The photo could not be loaded, or subjects could not be lifted. */
  onError?: (error: PhotoError) => void;
}

export interface PhotoCanvasRef {
  /** Turns the photo and the crop by 90° counterclockwise. */
  rotate(): void;
  /** Undoes everything: crop, rotation, straightening and stickers. */
  reset(): void;
  /** Lifts the largest subject, like a long press on it. */
  liftSubject(): void;
  /** Writes the crop, with any stickers, to a temporary file. Rejects with a `PhotoError`. */
  save(options?: SaveOptions): Promise<PhotoFile>;
}

export const PhotoCanvas = forwardRef<PhotoCanvasRef, PhotoCanvasProps>(function PhotoCanvas(props, ref) {
  const { source, mode = 'crop', cropRatio = 0, cropShape = 'rectangle', straightenLabel = 'Straighten' } = props;
  const { onReady, onSubjects, onStickerLift, onError, ...view } = props;
  const native = useRef<NativeRef | null>(null);

  // Native keeps the first callbacks it gets, and these always call the latest ones.
  const latest = useRef({ onReady, onSubjects, onStickerLift, onError });
  latest.current = { onReady, onSubjects, onStickerLift, onError };
  const events = useMemo(
    () => ({
      hybridRef: callback((canvas: NativeRef) => {
        native.current = canvas;
      }),
      onReady: callback((photo: PhotoFile) => latest.current.onReady?.(photo)),
      onSubjects: callback((count: number) => latest.current.onSubjects?.(count)),
      onStickerLift: callback((sticker: PhotoFile) => latest.current.onStickerLift?.(sticker)),
      onError: callback((error: { code: string; message: string }) =>
        latest.current.onError?.(new PhotoError(error.code, error.message))
      ),
    }),
    []
  );

  useImperativeHandle(
    ref,
    () => ({
      rotate: () => native.current?.rotate(),
      reset: () => native.current?.reset(),
      liftSubject: () => native.current?.liftSubject(),
      save: (options) =>
        withCode(async () => {
          if (!native.current) throw new PhotoError('NO_PHOTO', 'There is no photo to save yet.');
          return native.current.save(options);
        }),
    }),
    []
  );

  return (
    <NativePhotoCanvas
      {...view}
      source={typeof source === 'number' ? (Image.resolveAssetSource(source)?.uri ?? '') : source}
      mode={mode}
      cropRatio={cropRatio}
      cropShape={cropShape}
      straightenLabel={straightenLabel}
      {...events}
    />
  );
});
