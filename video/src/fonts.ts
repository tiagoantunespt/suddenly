import { cancelRender, continueRender, delayRender, staticFile } from 'remotion'

/** The two families made for the app. */
const files: [string, string, string, string][] = [
  ['Boom', 'SuddenlyBoom.ttf', '400', 'normal'],
  ['Letters', 'SuddenlyLetters-Regular.ttf', '400', 'normal'],
  ['Letters', 'SuddenlyLetters-Bold.ttf', '700', 'normal'],
  ['Letters', 'SuddenlyLetters-Italic.ttf', '400', 'italic'],
  ['Letters', 'SuddenlyLetters-BoldItalic.ttf', '700', 'italic'],
]

if (typeof document !== 'undefined') {
  const wait = delayRender('fonts')
  Promise.all(
    files.map(([family, file, weight, style]) =>
      new FontFace(family, `url(${staticFile(`fonts/${file}`)})`, { weight, style })
        .load()
        .then((f) => document.fonts.add(f)),
    ),
  )
    .then(() => continueRender(wait))
    .catch(cancelRender)
}
export const UI = '-apple-system, "SF Pro Text", "Helvetica Neue", sans-serif'
