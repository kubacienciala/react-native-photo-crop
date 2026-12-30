import { requireNativeModule } from 'expo';
import { useEffect, useRef, useState } from 'react';
import { Platform, Text, View } from 'react-native';
import ImagePicker from 'react-native-image-crop-picker';
import { PhotoCanvas, type PhotoCanvasRef } from 'react-native-photo-crop';

const Bench = requireNativeModule('Bench');
// Android stops JS timers while another activity covers the app.
const wait = (ms: number) => Platform.OS === 'android' ? Bench.sleep(ms) : new Promise((r) => setTimeout(r, ms));
const RUNS = 7; // the first is a warm-up
const CASES = [
  { photo: '12mp', size: 3024, out: 'full' }, { photo: '12mp', size: 512, out: '512' },
  { photo: '48mp', size: 6048, out: 'full' }, { photo: '48mp', size: 512, out: '512' },
];
type Row = { lib: string; photo: string; out: string; run: number; open: number; file: number; done: number; base: number; peak: number; w: number; h: number; bytes: number; error?: string };

export default function App() {
  const canvas = useRef<PhotoCanvasRef>(null);
  const [source, setSource] = useState<string>();
  const [status, setStatus] = useState('waiting');
  const ready = useRef<() => void>(() => {});

  useEffect(() => {
    const dir: string = Bench.dir();
    const log = (o: unknown) => Bench.write(JSON.stringify(o));
    async function ours(uri: string, size: number, name: string) {
      const t0 = Bench.now();
      const loaded = new Promise<void>((r) => (ready.current = r));
      setSource(uri);
      await loaded;
      const open = Bench.now() - t0;
      await wait(700);
      const t = Bench.now();
      const f = await canvas.current!.save({ quality: 0.92, maxSize: size });
      const done = Bench.now() - t;
      const peak = Bench.stop();
      setSource(undefined);
      const [mtime, bytes] = Bench.keep(f.uri, name);
      return { open, done, file: mtime - t, peak, w: f.width, h: f.height, bytes };
    }
    async function theirs(uri: string, size: number, name: string) {
      const t0 = Bench.now();
      const result = ImagePicker.openCropper({
        path: Platform.OS === 'ios' ? uri.replace('file://', '') : uri, mediaType: 'photo', width: size, height: size,
        compressImageQuality: 0.92, cropperChooseText: 'BENCHDONE',
      });
      result.catch(() => {});
      while (!(await Bench.isOpen())) { if (Bench.now() - t0 > 15000) throw new Error('not opened'); await wait(4); }
      const open = Bench.now() - t0;
      await wait(700);
      const t = await Bench.tapDone();
      const f = await result;
      const done = Bench.now() - t;
      const peak = Bench.stop();
      const [mtime, bytes] = Bench.keep(f.path, name);
      return { open, done, file: mtime - t, peak, w: f.width, h: f.height, bytes };
    }
    (async () => {
      await wait(2500);
      for (const c of CASES) for (let run = 0; run < RUNS; run++)
        for (const lib of run % 2 ? ['ours', 'theirs'] : ['theirs', 'ours']) {
          setStatus(`${c.photo} ${c.out} ${run} ${lib}`);
          await wait(900);
          const base = Bench.memory();
          Bench.start();
          const name = `${lib}-${c.photo}-${c.out}.jpg`;
          try {
            const r = await (lib === 'ours' ? ours : theirs)(`file://${dir}/${c.photo}.jpg`, c.size, name);
            log({ lib, photo: c.photo, out: c.out, run, base, ...r } satisfies Row);
          } catch (e) { Bench.stop(); log({ lib, ...c, run, error: String(e) }); }
        }
      setStatus('done');
      log('DONE');
    })();
  }, []);

  return (
    <View style={{ flex: 1, paddingTop: 60, paddingBottom: 40, backgroundColor: '#111' }}>
      {source && <PhotoCanvas ref={canvas} style={{ flex: 1 }} source={source} cropRatio={1} onReady={() => ready.current()} onError={(e) => console.log('BENCH ERR ' + e.code)} />}
      <Text style={{ color: '#fff' }}>{status}</Text>
    </View>
  );
}
