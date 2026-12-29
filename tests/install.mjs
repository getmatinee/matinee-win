// Copyright (C) 2024-2026 Swissmakers GmbH
// Author: Michael André Reber
// License: AGPL-3.0-or-later
// https://github.com/getmatinee/matinee

// Creates the first account on a fresh local installation, signs in and plays a direct, a converted and a music file

import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { mkdirSync } from 'node:fs'
import path from 'node:path'

const [ffmpegDir, mediaDir] = process.argv.slice(2)
if (!mediaDir) throw new Error('Usage: node install.mjs <directory of ffmpeg> <media directory>')
const suffix = process.platform === 'win32' ? '.exe' : ''
const web = 'http://127.0.0.1:3000'
const api = 'http://127.0.0.1:8080/api'
const account = { username: 'install-test', email: 'install-test@example.test', password: 'install-test-password' }
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms))
let token = ''

function run(tool, ...args) {
  return execFileSync(path.join(ffmpegDir, tool + suffix), ['-hide_banner', '-loglevel', 'error', ...args], { encoding: 'utf8' }).trim()
}

async function request(method, route, body, status = 200) {
  const headers = { 'Content-Type': 'application/json', ...(token && { Authorization: 'Bearer ' + token }) }
  const response = await fetch(api + route, { method, headers, body: body && JSON.stringify(body) })
  const text = await response.text()
  assert.equal(response.status, status, `${method} ${route}: ${text}`)
  return text ? JSON.parse(text) : null
}

async function waitFor(what, seconds, check) {
  for (const end = Date.now() + seconds * 1000; Date.now() < end; await sleep(1000)) {
    const result = await check().catch(() => null)
    if (result) return result
  }
  throw new Error('Timed out waiting for ' + what)
}

// The packaged ffprobe decodes the first eight seconds, so an empty or broken stream has too few frames
async function play(mediaFileID, format, expected) {
  const session = await request('POST', '/stream/sessions', { media_file_id: mediaFileID, video_codecs: ['h264'], audio_codecs: ['aac', 'mp3'] })
  assert.equal(session.format, format)
  const url = new URL(session.url, api).href
  const { streams } = JSON.parse(run('ffprobe', '-read_intervals', '%+8', '-count_frames', '-show_entries', 'stream=codec_type,codec_name,nb_read_frames', '-of', 'json', url))
  for (const [type, codec, frames] of expected) {
    const stream = streams.find((entry) => entry.codec_type === type)
    assert.match(stream?.codec_name ?? 'none', codec)
    assert.ok(Number(stream.nb_read_frames) >= frames, `${format} ${type}: ${stream.nb_read_frames} frames, expected ${frames}`)
  }
  if (session.session_id) await request('DELETE', '/stream/sessions/' + session.session_id)
}

const films = path.join(mediaDir, 'films')
const music = path.join(mediaDir, 'music', 'Test Artist', 'Test Album')
mkdirSync(films, { recursive: true })
mkdirSync(music, { recursive: true })
const picture = ['-f', 'lavfi', '-i', 'testsrc2=size=1280x720:rate=25:duration=180']
const sound = ['-f', 'lavfi', '-i', 'sine=440:duration=180']
run('ffmpeg', '-y', ...picture, ...sound, '-c:v', 'libx264', '-preset', 'ultrafast', '-pix_fmt', 'yuv420p', '-c:a', 'aac', path.join(films, 'Direct Test (2020).mp4'))
run('ffmpeg', '-y', ...picture, ...sound, '-c:v', 'mpeg2video', '-q:v', '14', '-c:a', 'ac3', path.join(films, 'Convert Test (2021).mkv'))
run('ffmpeg', '-y', ...sound, '-t', '40', '-c:a', 'libmp3lame', '-metadata', 'title=Test Tone', '-metadata', 'artist=Test Artist', '-metadata', 'album=Test Album', path.join(music, '01 - Test Tone.mp3'))

await waitFor('the server', 60, async () => (await fetch(api + '/health')).ok)
await waitFor('the web interface', 60, async () => (await fetch(web + '/login')).ok)

assert.equal((await request('GET', '/auth/status')).needs_setup, true, 'The installation is not fresh')
await request('POST', '/auth/register', account, 201)
await request('POST', '/auth/register', { ...account, username: 'second-admin' }, 403)
await request('POST', '/auth/login', { ...account, password: 'wrong-password' }, 401)
token = (await request('POST', '/auth/login', account)).token
console.log('PASS registration and sign-in')

const library = async (name, type, folder) => (await request('POST', '/libraries', { name, library_type: type, language: 'en-US', paths: [folder] }, 201)).id
const filmLibrary = await library('Films', 'other', films)
const musicLibrary = await library('Music', 'music', path.join(mediaDir, 'music'))
for (const id of [filmLibrary, musicLibrary]) await request('POST', `/libraries/${id}/scan`, undefined, 202)
const titles = await waitFor('the films', 60, async () => {
  const answer = await request('GET', '/media?library_id=' + filmLibrary)
  const list = Array.isArray(answer) ? answer : Object.values(answer).find(Array.isArray)
  return list.length === 2 && list
})
const [track] = await waitFor('the track', 60, async () => {
  const list = await request('GET', '/music/tracks?library_id=' + musicLibrary)
  return list.length === 1 && list
})
console.log('PASS library scan')

const fileOf = async (name) => (await request('GET', '/media/' + titles.find((title) => title.title.startsWith(name)).id)).files[0].id
const direct = await fileOf('Direct')
const film = [['video', /^h264$/, 180], ['audio', /^aac$/, 300]]
await play(direct, 'mp4', film)
await play(await fileOf('Convert'), 'hls', film)
await play(track.media_file_id ?? track.id, 'audio', [['audio', /^(mp3|aac)$/, 280]])
console.log('PASS direct, converted and music playback')

await request('PUT', '/playback/state', { media_file_id: direct, current_time_seconds: 130, paused: true })
assert.equal((await request('GET', '/playback/state/' + direct)).current_time_seconds, 130)
console.log('PASS playback progress')
