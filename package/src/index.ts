import { NitroModules } from 'react-native-nitro-modules';

import { withCode } from './PhotoError';
import type { PhotoFile } from './specs/PhotoCanvas.nitro';
import type { PhotoPicker as NativePicker } from './specs/PhotoPicker.nitro';

export { PhotoCanvas, type PhotoCanvasProps, type PhotoCanvasRef } from './PhotoCanvas';
export { PhotoError } from './PhotoError';
export type { CropShape, PhotoFile, PhotoFormat, PhotoMode, SaveOptions } from './specs/PhotoCanvas.nitro';

let picker: NativePicker | undefined;

export const PhotoPicker = {
  /** Opens the system photo picker. Needs no permission. Resolves to `undefined` when cancelled. */
  pick: (): Promise<PhotoFile | undefined> =>
    withCode(() => (picker ??= NitroModules.createHybridObject<NativePicker>('PhotoPicker')).pick()),
};
