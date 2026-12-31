/** What went wrong, in the server’s words. */
export class Trouble extends Error {
  constructor(
    public code: string,
    message: string,
    public status = 0,
  ) {
    super(message)
  }
}

export async function call<T>(
  method: string,
  path: string,
  body?: unknown,
  headers: Record<string, string> = {},
): Promise<T> {
  const raw = body instanceof Blob
  let a: Response
  try {
    a = await fetch(path, {
      method,
      headers: { ...(body !== undefined && !raw ? { 'Content-Type': 'application/json' } : {}), ...headers },
      body: raw ? body : body === undefined ? undefined : JSON.stringify(body),
    })
  } catch {
    throw new Trouble('offline', 'Suddenly can’t be reached. Check your connection and try again.')
  }
  const text = await a.text()
  // biome-ignore lint/suspicious/noExplicitAny: whatever the server sent. Callers say what they expect.
  let v: any
  try {
    v = text ? JSON.parse(text) : undefined
  } catch {
    v = undefined
  }
  if (!a.ok)
    throw new Trouble(
      v?.error?.code ?? 'broken',
      v?.error?.message ?? 'Something went wrong. Try again in a moment.',
      a.status,
    )
  return v
}

export const get = <T>(path: string) => call<T>('GET', path)
export const post = <T>(path: string, body: unknown = {}) => call<T>('POST', path, body)
/** Changes rows through PostgREST and gives back the first one. */
export const patch = async <T>(path: string, body: unknown) =>
  (await call<T[]>('PATCH', path, body, { Prefer: 'return=representation' }))[0]

let opens = ''
/** The pictures of a book shared by link need its key, like the book itself. */
export const unlock = (key: string) => {
  opens = `?k=${encodeURIComponent(key)}`
}
export const file = (id: string, size: 's' | 'm' | 'l' = 'm') => `/files/${id}/${size}.webp${opens}`
export const words = (e: unknown) => (e instanceof Error ? e.message : 'Something went wrong. Try again in a moment.')
