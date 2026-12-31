import { Composition } from 'remotion'
import { Film } from './Film'
import { FPS, TOTAL } from './timing'

export const Root = () => (
  <Composition id="Film" component={Film} width={1920} height={1080} fps={FPS} durationInFrames={TOTAL} />
)
