import { useRef, useState } from 'react';
import { Image, Platform, Pressable, Share, StatusBar, StyleSheet, Text, View } from 'react-native';
import {
  PhotoCanvas,
  PhotoPicker,
  type PhotoCanvasRef,
  type PhotoFile,
  type PhotoMode,
} from 'react-native-photo-crop';
import { SafeAreaProvider, SafeAreaView } from 'react-native-safe-area-context';

const SAMPLE: number = require('./assets/sample.jpg');

const MODES: PhotoMode[] = Platform.OS === 'ios' ? ['crop', 'sticker'] : ['crop'];

const CIRCLE = -1;
const RATIOS = [
  { label: 'Free', value: 0 },
  { label: '1:1', value: 1 },
  { label: '4:5', value: 4 / 5 },
  { label: '9:16', value: 9 / 16 },
  { label: '16:9', value: 16 / 9 },
  { label: 'Circle', value: CIRCLE },
];

export default function App() {
  return (
    <SafeAreaProvider>
      <StatusBar barStyle="light-content" />
      <Editor />
    </SafeAreaProvider>
  );
}

function Editor() {
  const canvas = useRef<PhotoCanvasRef>(null);
  const [source, setSource] = useState<string | number>(SAMPLE);
  const [mode, setMode] = useState<PhotoMode>('crop');
  const [ratio, setRatio] = useState(0);
  const [message, setMessage] = useState('');
  const [saved, setSaved] = useState<PhotoFile & { ms: number }>();

  async function pick() {
    try {
      const photo = await PhotoPicker.pick();
      if (!photo) return;
      setMessage('');
      setSource(photo.uri);
    } catch (error) {
      setMessage(String(error));
    }
  }

  async function save() {
    try {
      const start = performance.now();
      const file = await canvas.current?.save({ format: 'jpeg' });
      if (file) setSaved({ ...file, ms: Math.round(performance.now() - start) });
    } catch (error) {
      setMessage(String(error));
    }
  }

  function rotate() {
    canvas.current?.rotate();
    // The crop turns with the photo, so 9:16 is now 16:9.
    if (ratio !== 1 && ratio !== CIRCLE) setRatio(0);
  }

  function changeMode(next: PhotoMode) {
    if (next === mode) return;
    setMessage(next === 'sticker' ? 'Looking for subjects…' : '');
    setMode(next);
  }

  return (
    <SafeAreaView style={styles.screen}>
      <View style={styles.bar}>
        <TextButton label="Photos" onPress={pick} />
        <TextButton label="Save" onPress={save} strong />
      </View>

      <PhotoCanvas
        ref={canvas}
        style={styles.canvas}
        source={source}
        mode={mode}
        cropRatio={Math.max(ratio, 0)}
        cropShape={ratio === CIRCLE ? 'circle' : 'rectangle'}
        onSubjects={(count) => setMessage(count > 0 ? 'Touch and hold the subject' : 'No subject found in this photo')}
        onStickerLift={() => setMessage('Drag, pinch or rotate the sticker')}
        onError={(error) => setMessage(error.message)}
      />

      <View style={styles.tools}>
        {mode === 'crop' ? (
          RATIOS.map(({ label, value }) => (
            <Pressable
              key={label}
              testID={`ratio-${label}`}
              accessibilityRole="button"
              accessibilityState={{ selected: ratio === value }}
              onPress={() => setRatio(value)}
              style={[styles.chip, ratio === value && styles.chipOn]}>
              <Text style={[styles.chipText, ratio === value && styles.chipTextOn]}>{label}</Text>
            </Pressable>
          ))
        ) : (
          <Text style={styles.message}>{message}</Text>
        )}
      </View>

      <View style={styles.bar}>
        <TextButton label="Rotate" onPress={rotate} />
        {MODES.length > 1 && (
          <View style={styles.tabs}>
            {MODES.map((tab) => (
              <Pressable
                key={tab}
                testID={`mode-${tab}`}
                accessibilityRole="tab"
                accessibilityState={{ selected: mode === tab }}
                onPress={() => changeMode(tab)}
                style={[styles.tab, mode === tab && styles.tabOn]}>
                <Text style={styles.tabText}>{tab === 'crop' ? 'Crop' : 'Sticker'}</Text>
              </Pressable>
            ))}
          </View>
        )}
        <TextButton label="Reset" onPress={() => canvas.current?.reset()} />
      </View>

      {saved && (
        <Pressable testID="result" style={styles.result} onPress={() => setSaved(undefined)}>
          <Image source={{ uri: saved.uri }} style={[styles.resultImage, ratio === CIRCLE && styles.resultCircle]} resizeMode="contain" />
          <Text style={styles.resultText}>
            {saved.width} × {saved.height} px, saved in {saved.ms} ms
          </Text>
          {Platform.OS === 'ios' && <TextButton label="Share" strong onPress={() => Share.share({ url: saved.uri }).catch(() => {})} />}
          <Text style={styles.message}>Tap to go back</Text>
        </Pressable>
      )}
    </SafeAreaView>
  );
}

function TextButton({ label, onPress, strong }: { label: string; onPress: () => void; strong?: boolean }) {
  return (
    <Pressable testID={label.toLowerCase()} accessibilityRole="button" onPress={onPress} hitSlop={10} style={styles.button}>
      <Text style={[styles.buttonText, strong && styles.strong]}>{label}</Text>
    </Pressable>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: '#000' },
  bar: { flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between', paddingHorizontal: 18, height: 52 },
  canvas: { flex: 1 },
  tools: { height: 56, flexDirection: 'row', alignItems: 'center', justifyContent: 'center', gap: 3 },
  chip: { paddingHorizontal: 11, paddingVertical: 8, borderRadius: 18 },
  chipOn: { backgroundColor: '#2c2c2e' },
  chipText: { color: '#98989f', fontSize: 15, fontWeight: '600' },
  chipTextOn: { color: '#fff' },
  message: { color: '#98989f', fontSize: 15, textAlign: 'center', paddingHorizontal: 20 },
  tabs: { flexDirection: 'row', backgroundColor: '#1c1c1e', borderRadius: 20, padding: 3 },
  tab: { paddingHorizontal: 20, paddingVertical: 8, borderRadius: 17 },
  tabOn: { backgroundColor: '#48484a' },
  tabText: { color: '#fff', fontSize: 15, fontWeight: '600' },
  button: { minWidth: 64, paddingVertical: 8 },
  buttonText: { color: '#fff', fontSize: 17 },
  strong: { color: '#ffd60a', fontWeight: '700', textAlign: 'right' },
  result: { ...StyleSheet.absoluteFill, backgroundColor: '#000', alignItems: 'center', justifyContent: 'center', gap: 14 },
  resultImage: { width: '88%', height: '68%' },
  resultCircle: { width: 300, height: 300, borderRadius: 150 },
  resultText: { color: '#fff', fontSize: 17, fontWeight: '600' },
});
