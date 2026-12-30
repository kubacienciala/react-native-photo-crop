export class PhotoError extends Error {
  /** Stable, for example `UNREADABLE_PHOTO`. The README lists all codes. */
  readonly code: string;

  constructor(code: string, message: string) {
    super(message);
    this.name = 'PhotoError';
    this.code = code;
  }
}

/** Native errors arrive as text: `CODE: message`. */
export async function withCode<T>(run: () => Promise<T>): Promise<T> {
  try {
    return await run();
  } catch (error) {
    if (error instanceof PhotoError) throw error;
    const text = error instanceof Error ? error.message : String(error);
    const [, code, message] = /\b([A-Z]+(?:_[A-Z]+)*): (.+)/.exec(text) ?? [];
    throw new PhotoError(code ?? 'UNKNOWN', message ?? text);
  }
}
