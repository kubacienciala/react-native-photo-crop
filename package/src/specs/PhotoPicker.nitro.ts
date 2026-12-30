import type { HybridObject } from 'react-native-nitro-modules';

import type { PhotoFile } from './PhotoCanvas.nitro';

export interface PhotoPicker extends HybridObject<{ ios: 'swift'; android: 'kotlin' }> {
  /** Opens the system photo picker. Needs no permission. Resolves to undefined when cancelled. */
  pick(): Promise<PhotoFile | undefined>;
}
