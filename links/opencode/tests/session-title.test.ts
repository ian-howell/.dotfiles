import assert from "node:assert/strict"
import test from "node:test"
import server from "../plugins/session-title/server.ts"
import tui from "../plugins/session-title/tui.ts"

const generated = "Understanding session titles and read-only agent permissions"

async function harness({ text = generated } = {}) {
  let command: any
  const gate = Promise.withResolvers<void>()
  const generating = Promise.withResolvers<void>()
  const prompts: any[] = []
  const session = { title: "Original title" }
  const ctx = {
    command: { transform: async (edit: any) => edit({ add: (definition: any) => { command = definition } }) },
    session: {
      get: async () => ({ ...session }),
      generate: async (input: any, { signal }: { signal: AbortSignal }) => {
        prompts.push(input)
        signal.addEventListener("abort", () => gate.reject(signal.reason), { once: true })
        generating.resolve()
        await gate.promise
        return { text }
      },
      update: async (input: any) => { session.title = input.title },
    },
  }
  const dispose = await server.setup(ctx)
  const run = (text = "") => command.execute({ sessionID: "parent", prompt: { text } })
  return { command, run, dispose, session, prompts, generating: generating.promise, release: gate.resolve }
}

test("/retitle titles the session from its whole conversation", async () => {
  const h = await harness()
  h.release()
  await h.run()
  assert.equal(h.command.name, "retitle")
  assert.equal(h.session.title, generated)
  assert.equal(h.prompts[0].sessionID, "parent")
  assert.match(h.prompts[0].prompt, /whole conversation/)
  assert.doesNotMatch(h.prompts[0].prompt, /guidance/)
})

test("arguments become title guidance", async () => {
  const h = await harness()
  h.release()
  await h.run("  focus on the plugin port  ")
  assert.match(h.prompts[0].prompt, /Title guidance from Ian: focus on the plugin port\n/)
})

test("a second run is rejected while one is generating", async () => {
  const h = await harness()
  const first = h.run()
  await assert.rejects(h.run(), /Already generating/)
  h.release()
  await first
  await h.run()
  assert.equal(h.prompts.length, 2)
})

test("manual rename during generation is preserved", async () => {
  const h = await harness()
  const run = h.run()
  await h.generating
  h.session.title = "My manual title"
  h.release()
  await run
  assert.equal(h.session.title, "My manual title")
})

test("invalid titles fail without renaming", async () => {
  for (const text of ["", "First line\nSecond line", "x".repeat(121)]) {
    const h = await harness({ text })
    h.release()
    await assert.rejects(h.run(), /valid single-line title/)
    assert.equal(h.session.title, "Original title")
  }
})

test("disposal aborts generation without renaming", async () => {
  const h = await harness()
  const run = h.run()
  await h.generating
  h.dispose()
  await assert.rejects(run, { name: "AbortError" })
  assert.equal(h.session.title, "Original title")
})

test("palette action runs /retitle and shows failures", async () => {
  let action: any
  let route: any = { type: "session", sessionID: "parent" }
  const calls: any[] = []
  const toasts: any[] = []
  tui.setup({
    client: { session: { command: async (input: any) => { calls.push(input); throw new Error("boom") } } },
    keymap: { layer: (factory: any) => { [action] = factory().commands } },
    ui: {
      router: { current: () => route },
      toast: { show: (toast: any) => toasts.push(toast) },
      dialog: { clear() {} },
    },
  })
  assert.equal(action.slash, undefined)
  await action.run()
  assert.deepEqual(calls, [{ sessionID: "parent", name: "retitle", text: "" }])
  assert.match(toasts.at(-1).message, /boom/)
  route = { type: "home" }
  assert.equal(action.enabled(), false)
})
