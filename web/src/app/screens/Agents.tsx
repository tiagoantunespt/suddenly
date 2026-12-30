import { useState } from 'react'
import { Icon } from '../../ui/icons'
import { Button, Copy, Tabs } from '../../ui/kit'
import { Top } from '../Shell'
import { toMac } from '../store'

const HELPER = '/Applications/Suddenly.app/Contents/Helpers/suddenly'
const json = `{\n  "mcpServers": {\n    "suddenly": {\n      "command": "${HELPER}",\n      "args": ["mcp"]\n    }\n  }\n}`
type Who = 'claude-code' | 'claude' | 'codex' | 'cursor' | 'other'
const AGENTS: Record<Who, { name: string; where: string; code: string; after: string }> = {
  'claude-code': { name: 'Claude Code', where: 'Run this once in a terminal.', code: `claude mcp add --scope user suddenly -- ${HELPER} mcp`, after: 'Then start claude anywhere and ask for a comic.' },
  claude: { name: 'Claude for Mac', where: 'Settings, Developer, Edit Config. Add this to the file.', code: json, after: 'Quit Claude and open it again. Suddenly is in the list of tools.' },
  codex: { name: 'Codex', where: 'Run this once in a terminal.', code: `codex mcp add suddenly -- ${HELPER} mcp`, after: 'Then start codex and ask for a comic.' },
  cursor: { name: 'Cursor', where: 'Add this to the file .cursor/mcp.json in your home folder.', code: json, after: 'Suddenly shows up in Cursor under Settings, MCP.' },
  other: { name: 'Another one', where: 'Anything that speaks the Model Context Protocol over standard input can use it. This is the command.', code: `${HELPER} mcp`, after: 'It takes no keys and opens no ports.' },
}
const ASK = [
  { say: 'Make a four page comic about a snail who wins a race by accident.', what: 'From an idea' },
  { say: 'Make a comic out of the photos in ~/Pictures/Lisbon. I was very brave about the tram.', what: 'From your photos' },
  { say: 'Turn this project’s README into one page that a ten year old would read.', what: 'From a document' },
  { say: 'Open Still No Sharks and make the ending sadder.', what: 'On a comic you have' },
]

export default function Agents() {
  const [who, pick] = useState<Who>('claude-code'), a = AGENTS[who]
  return (
    <div className="narrow agents">
      <Top trail={<b>Agents</b>} />
      <header className="split-head"><div className="page-head"><h1>Hand the pen to an agent</h1><p>Claude, Codex and others can use Suddenly the way you do: write, draw, cut panels, letter and export. You watch the pages change in the app, and undo what you don’t like. They run on the subscription you already have with them, so nothing is added here.</p>
        <div className="both"><Button kind="main" size="l" icon="mac" onClick={() => toMac('agents')}>Connect from the Mac app</Button></div><p className="soft small">One click for each agent it finds on your Mac. Or do it by hand, below.</p></div><img src="/app/art/robot-sticker-760.webp" width="300" height="300" alt="" /></header>
      <Tabs label="Which agent" value={who} onChange={pick} tabs={(Object.keys(AGENTS) as Who[]).map((id) => ({ id, name: AGENTS[id].name }))} />
      <section className="by-hand"><p>{a.where}</p><div className="code"><pre>{a.code}</pre><Copy text={a.code} size="s">Copy</Copy></div><p className="soft">{a.after}</p></section>
      <section><h2>Then say something like this</h2><ul className="asks">{ASK.map((q) => <li key={q.say}><small>{q.what}</small><blockquote>{q.say}</blockquote><Copy text={q.say} size="s" kind="quiet">Copy</Copy></li>)}</ul></section>
      <section className="rules"><h2>What it can and can’t do</h2><ul>
        <li><Icon name="check" /><p><b>It makes real comics.</b> Everything stays editable in the app: panels, balloons, looks. Each thing it does is one step you can undo.</p></li>
        <li><Icon name="check" /><p><b>It sees its work.</b> It can look at a finished page, notice a balloon on somebody’s face, and fix it.</p></li>
        <li><Icon name="picture" /><p><b>Pictures come from somewhere.</b> Your photos, drawings the agent makes itself as vector art, or painted panels. Painted ones use the pictures in your plan, or your own OpenRouter key.</p></li>
        <li><Icon name="lock" /><p><b>It’s told to publish only when you ask.</b> And a new book is private unless you say otherwise.</p></li>
      </ul></section>
    </div>
  )
}
