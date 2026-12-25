// Lets Chrome's own speech recogniser write down what is said in WAV files. For hear_voice.py.
// In: [{file, lang}] as JSON on stdin. Out: what was heard, in the same order.
import { spawn } from 'node:child_process'
import fs from 'node:fs'
import http from 'node:http'
import os from 'node:os'
import path from 'node:path'

const CHROME = process.env.CHROME ?? { darwin: '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome', linux: 'google-chrome' }[process.platform]
const jobs = JSON.parse(fs.readFileSync(0, 'utf8')), heard = Array(jobs.length).fill('')
const nap = ms => new Promise(r => setTimeout(r, ms))

// Runs in the page: plays the file into the recogniser instead of a microphone.
async function hear(url, lang) {
  const ctx = window.ctx ??= new AudioContext()
  await ctx.resume()
  const sound = await ctx.decodeAudioData(await (await fetch(url)).arrayBuffer())
  const to = ctx.createMediaStreamDestination(), from = ctx.createBufferSource()
  from.buffer = sound
  from.connect(to)
  const ear = new webkitSpeechRecognition()
  Object.assign(ear, { lang, interimResults: true, continuous: true })
  return new Promise(done => {
    let words = ''
    const end = () => { try { ear.abort() } catch {} done(words.trim()) }
    ear.onresult = e => { words = [...e.results].map(r => r[0].transcript).join(' '); if (e.results[e.results.length - 1].isFinal) setTimeout(end, 500) }
    ear.onerror = ear.onend = end
    ear.onaudiostart = () => setTimeout(() => from.start(), 150)
    ear.start(to.stream.getAudioTracks()[0])
    setTimeout(end, sound.duration * 1000 + 6000)
  })
}

const server = http.createServer((ask, reply) => {
  if (ask.url === '/') return reply.setHeader('content-type', 'text/html').end(`<meta charset=utf-8><script>${hear}</script>`)
  const job = jobs[+ask.url.slice(1)]
  job ? reply.end(fs.readFileSync(job.file)) : reply.writeHead(404).end()
})
await new Promise(r => server.listen(0, '127.0.0.1', r))
const page = `http://127.0.0.1:${server.address().port}/`

let next = 0
async function listener() {
  // A browser of its own with nothing of the user's in it.
  const profile = fs.mkdtempSync(path.join(os.tmpdir(), 'hear-'))
  const chrome = spawn(CHROME, [`--user-data-dir=${profile}`, '--headless=new', '--remote-debugging-port=0', '--no-first-run', '--autoplay-policy=no-user-gesture-required', page], { stdio: 'ignore' })
  try {
    let tab
    for (let n = 0; n < 80 && !tab; n++) {
      await nap(150)
      try {
        const port = fs.readFileSync(`${profile}/DevToolsActivePort`, 'utf8').split('\n')[0]
        tab = (await (await fetch(`http://127.0.0.1:${port}/json`)).json()).find(t => t.url === page)
      } catch { /* not up yet */ }
    }
    const line = new WebSocket(tab.webSocketDebuggerUrl), waiting = {}
    await new Promise(r => { line.onopen = r })
    line.onmessage = m => { const got = JSON.parse(m.data); waiting[got.id]?.(got.result?.result?.value ?? '') }
    for (let at = next++; at < jobs.length; at = next++) {
      for (let go = 0; go < 2 && !heard[at]; go++) {
        heard[at] = await new Promise(r => {
          const id = at * 2 + go + 1
          waiting[id] = r
          line.send(JSON.stringify({ id, method: 'Runtime.evaluate', params: { expression: `hear('/${at}', '${jobs[at].lang}')`, awaitPromise: true, returnByValue: true, userGesture: true } }))
        })
      }
    }
    line.close()
  } finally {
    chrome.kill()
    await nap(300)
    fs.rmSync(profile, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 })
  }
}
await Promise.all(Array.from({ length: Math.min(4, jobs.length) }, listener))
server.close()
process.stdout.write(JSON.stringify(heard), () => process.exit(0))
