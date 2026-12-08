/**
 * Drive the dsh plugin with a mock Cordis context and capture-only shell scripts.
 * Run: node plugins/cc-notify-hooks/dsh-plugin/test/plugin.test.mjs
 */

import assert from 'node:assert/strict'
import { mkdtempSync, readFileSync, rmSync, watch, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { basename, join } from 'node:path'
import test from 'node:test'

import { apply, inject, name } from '../index.js'

const stub = `#!/usr/bin/env bash
payload=$(cat)
argv=
if (( $# )); then
  printf -v argv '\\t%s' "$@"
fi
printf '%s\\t%s\\t%s\\t%s\\t%s\\t%s%s\\n' "$0" "$payload" "$CC_NOTIFY_AGENT" "$DSH_CC_NOTIFY" "$CC_NOTIFY_STATE_DIR" "$CC_NOTIFY_CONFIG" "$argv" >> "$(dirname "$0")/calls.log"
`

const session = { header: { id: 'session-1', cwd: '/project/initial' } }
const agent = { session }
const workingDirectory = '/project/current'
const target = { session_id: session.header.id, cwd: workingDirectory }
const questions = [{
  id: 'scope',
  header: '范围',
  question: '修复哪些？',
  options: [{ label: '全部' }, { label: '仅测试' }],
}]
const answer = { answers: [{ id: 'scope', selected: ['全部'] }] }

function createHarness(t) {
  const scriptsDir = mkdtempSync(join(tmpdir(), 'dsh-notify-hooks-test-'))
  const log = join(scriptsDir, 'calls.log')
  const stateDir = join(scriptsDir, 'state')
  const configFile = join(scriptsDir, 'notify.json')
  const listeners = new Map()
  let cleanup
  let teardown

  function dispose() {
    return (teardown ??= cleanup?.())
  }

  t.after(async () => {
    try {
      await dispose()
    } finally {
      rmSync(scriptsDir, { recursive: true, force: true })
    }
  })

  writeFileSync(log, '')
  writeFileSync(configFile, JSON.stringify({ channels: {} }))
  for (const script of ['notify.sh', 'clear_pending.sh', 'pre_tool_use.sh']) {
    writeFileSync(join(scriptsDir, script), stub)
  }

  apply({
    workingDirectory: new Map([[session, workingDirectory]]),
    on(event, listener) {
      assert.ok(!listeners.has(event), `duplicate listener for ${event}`)
      listeners.set(event, listener)
    },
    effect(setup) {
      cleanup = setup()
    },
  }, { scriptsDir, stateDir, configFile })
  assert.equal(typeof cleanup, 'function', 'registers plugin teardown')

  function emit(event, ...args) {
    const listener = listeners.get(event)
    assert.ok(listener, `missing listener for ${event}`)
    return listener(...args)
  }

  function readCalls() {
    return readFileSync(log, 'utf8').split('\n').slice(0, -1).map((line) => {
      const [script, payload, agentName, dsh, state, config, ...args] = line.split('\t')
      assert.deepEqual({ agentName, dsh, state, config }, {
        agentName: 'dsh', dsh: '1', state: stateDir, config: configFile,
      })
      return { script: basename(script), args, payload: JSON.parse(payload) }
    })
  }

  function waitForCalls(count) {
    return new Promise((resolve, reject) => {
      const watcher = watch(log, check)
      const timeout = setTimeout(() => finish(new Error(`Timed out waiting for ${count} script calls`)), 5000)
      watcher.on('error', finish)

      function finish(error) {
        clearTimeout(timeout)
        watcher.close()
        if (error) reject(error)
        else resolve()
      }

      function check() {
        try {
          if (readCalls().length >= count) finish()
        } catch (error) {
          finish(error)
        }
      }

      check()
    })
  }

  return {
    emit,
    sessionEvent: (type, data, source = session) => emit('session/event', source, { type, data }),
    request: (fields, next) => emit('user-questions/request', { agent, questions, ...fields }, next),
    waitForCalls,
    assertCalls: (expected) => assert.deepEqual(readCalls(), expected),
    dispose,
  }
}

function notification(args, fields) {
  return { script: 'notify.sh', args, payload: { ...target, ...fields } }
}

function clear(...args) {
  return { script: 'clear_pending.sh', args, payload: target }
}

test('exports the plugin name and workingDirectory injection', () => {
  assert.equal(name, 'dsh-notify-hooks')
  assert.ok(inject.includes('workingDirectory'))
})

test('approval audit events queue and cancel by request id and suppress duplicate approval cards', async (t) => {
  const dsh = createHarness(t)
  dsh.sessionEvent('approval/asked', {
    id: 'approval-1',
    callId: 'call-bash',
    toolName: 'bash',
    reason: 'Run build',
  })
  const approvalQuestions = [{
    id: 'approval',
    question: 'Run build?',
    options: [{ label: 'Allow' }, { label: 'Deny' }],
    intent: { kind: 'approval', approve: 'Allow', reject: 'Deny' },
  }]
  const approvalAnswer = { answers: [{ id: 'approval', selected: ['Allow'] }] }
  assert.equal(await dsh.request({ questions: approvalQuestions }, async () => approvalAnswer), approvalAnswer)
  dsh.sessionEvent('approval/decided', { id: 'approval-1', outcome: 'allowed-once' })
  await dsh.dispose()

  dsh.assertCalls([
    notification(['notification', 'permission'], {
      hook_event_name: 'PermissionRequest',
      tool_use_id: 'approval-1',
      tool_name: 'bash',
      message: 'Run build',
    }),
    clear('permission', 'approval-1'),
    clear(),
  ])
})

test('completed turns notify with the current assistant text and ordinary tool calls are ignored', async (t) => {
  const dsh = createHarness(t)
  dsh.sessionEvent('turn/start', { turn: 3 })
  dsh.sessionEvent('tool/call', {
    turn: 3, step: 1, name: 'bash', callId: 'call-bash', arguments: '{"command":"true"}',
  })
  dsh.sessionEvent('assistant/message', { message: { content: [
    { type: 'text', text: '任务' },
    { type: 'reasoning', text: 'ignored' },
    { type: 'text', text: '完成。' },
  ] } })
  dsh.sessionEvent('turn/end', { turn: 3, reason: { kind: 'completed' } })
  dsh.sessionEvent('turn/start', { turn: 4 })
  dsh.sessionEvent('turn/end', { turn: 4, reason: { kind: 'completed' } })
  await dsh.dispose()

  dsh.assertCalls([
    clear(),
    notification(['stop'], { hook_event_name: 'Stop', turn_id: '3', last_assistant_message: '任务完成。' }),
    clear(),
    notification(['stop'], { hook_event_name: 'Stop', turn_id: '4', last_assistant_message: '' }),
    clear(),
  ])
})

test('failed turns notify as failures and an aborted turn clears pending notifications', async (t) => {
  const dsh = createHarness(t)
  const failures = [
    [{ kind: 'error', error: { code: 'UNKNOWN', message: 'Build failed' } }, 'Build failed'],
    [{ kind: 'max-tokens' }, 'dsh 回合达到输出 token 上限'],
    [{ kind: 'blocked' }, 'dsh 回合未正常完成'],
  ]
  const expected = []
  for (const [reason, message] of failures) {
    const turn = expected.length + 1
    dsh.sessionEvent('turn/end', { turn, reason })
    expected.push(notification(['notification', 'error'], {
      hook_event_name: 'StopFailure', turn_id: String(turn), message,
    }))
  }
  dsh.sessionEvent('turn/end', { turn: 4, reason: { kind: 'aborted', reason: { kind: 'user' } } })
  await dsh.dispose()

  dsh.assertCalls([...expected, clear(), clear()])
})

test('questions notify while awaiting the answer and cancel by call id after resolution', async (t) => {
  const dsh = createHarness(t)
  const expected = notification(['notification', 'user_input'], {
    hook_event_name: 'UserQuestion',
    tool_use_id: 'call-ask',
    tool_name: 'ask_user_question',
    tool_input: { questions },
  })
  let delegated = 0
  const result = await dsh.request({ wait: { callId: 'call-ask' } }, async () => {
    delegated++
    await dsh.waitForCalls(1)
    dsh.assertCalls([expected])
    return answer
  })
  assert.equal(result, answer)
  assert.equal(delegated, 1)
  await dsh.dispose()

  dsh.assertCalls([expected, clear('user_input', 'call-ask'), clear()])
})

test('question cancellation propagates and clears the pending notification', async (t) => {
  const dsh = createHarness(t)
  const controller = new AbortController()
  const cancelled = new Error('Question cancelled')
  await assert.rejects(dsh.request({
    wait: { callId: 'call-cancelled' }, signal: controller.signal,
  }, async () => {
    controller.abort(cancelled)
    throw cancelled
  }), (error) => error === cancelled)
  await dsh.dispose()

  dsh.assertCalls([
    notification(['notification', 'user_input'], {
      hook_event_name: 'UserQuestion',
      tool_use_id: 'call-cancelled',
      tool_name: 'ask_user_question',
      tool_input: { questions },
    }),
    clear('user_input', 'call-cancelled'),
    clear(),
  ])
})

test('inbox input, turn start and agent disposal each clear pending notifications', async (t) => {
  const dsh = createHarness(t)
  const fallbackAgent = { session: { header: { id: 'other-session', cwd: '/project/other' } } }
  const fallbackClear = {
    ...clear(),
    payload: { session_id: 'other-session', cwd: '/project/other' },
  }

  dsh.emit('agent/inbox/inserted', {
    agent: fallbackAgent, message: { role: 'user', content: [{ type: 'text', text: '继续' }] },
  })
  await dsh.waitForCalls(1)
  dsh.assertCalls([fallbackClear])

  dsh.sessionEvent('turn/start', { turn: 1 }, fallbackAgent.session)
  await dsh.waitForCalls(2)
  dsh.assertCalls([fallbackClear, fallbackClear])

  dsh.emit('agent/disposed', { agent: fallbackAgent })
  await dsh.waitForCalls(3)
  dsh.assertCalls([fallbackClear, fallbackClear, fallbackClear])
})

test('skips subagent notifications and delegates already-aborted questions', async (t) => {
  const dsh = createHarness(t)
  const subagent = { session: { header: { id: 'child', cwd: '/project/child', origin: 'subagent' } } }
  dsh.sessionEvent('turn/end', { turn: 1, reason: { kind: 'completed' } }, subagent.session)
  assert.equal(await dsh.request({ agent: subagent }, async () => answer), answer)
  assert.equal(await dsh.request({ signal: AbortSignal.abort() }, async () => answer), answer)
  await dsh.dispose()

  dsh.assertCalls([])
})

test('plugin teardown waits for queued work and clears pending notifications', async (t) => {
  const dsh = createHarness(t)
  dsh.sessionEvent('approval/asked', { id: 'approval-open', toolName: 'bash' })
  await dsh.dispose()

  dsh.assertCalls([
    notification(['notification', 'permission'], {
      hook_event_name: 'PermissionRequest',
      tool_use_id: 'approval-open',
      tool_name: 'bash',
      message: 'dsh 正在等待授权',
    }),
    clear(),
  ])
})
