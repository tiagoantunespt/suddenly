import { MotionConfig } from 'motion/react'
import { StrictMode } from 'react'
import { createRoot } from 'react-dom/client'
import '../styles/base.css'
import '../styles/kit.css'
import '../styles/app.css'
import { Narrator } from '../ui/kit'
import { App } from './App'

createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <MotionConfig reducedMotion="user">
      <App />
      <Narrator />
    </MotionConfig>
  </StrictMode>,
)
