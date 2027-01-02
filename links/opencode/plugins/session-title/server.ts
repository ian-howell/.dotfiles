// Adds /retitle, which regenerates a session's title from its whole conversation, including
// earlier work and compaction summaries. The built-in /rename regeneration only sees the first
// message and the most recent turns. session.generate reads the session's full context without
// adding to its history or running the agent.
// A plain object, because OpenCode does not resolve @opencode/plugin for local plugin files.

const instructions = `Write a title for this whole conversation. Don't continue the work, use tools, or answer any earlier request.

Consider the entire conversation, including earlier work and compaction summaries. Capture the overall goals and major workstreams, including substantial completed and ongoing work. Group related activities under a meaningful shared theme; when there are distinct topics, reflect the main topics in a compact phrase. Don't overweight the most recent exchange or make this request itself the topic.

Aim for 6-12 words and at most 120 characters. Use recognizable project or component names and specific, plain language. Avoid generic labels, a task-by-task inventory, transient debugging details, status claims, and secrets.

Return ONLY the title on one line, with no quotes, Markdown, or explanation.`

export default {
  id: "session-title",
  async setup(ctx: any) {
    const pending = new Set<string>()
    const disposal = new AbortController()

    async function retitle(sessionID: string, guidance: string) {
      const options = { signal: AbortSignal.any([disposal.signal, AbortSignal.timeout(180_000)]) }
      const before = await ctx.session.get({ sessionID }, options)
      const prompt = guidance
        ? `${instructions}\n\nTitle guidance from Ian: ${guidance}\nHonor it without inventing details absent from the conversation.`
        : instructions
      const { text } = await ctx.session.generate({ sessionID, prompt }, options)
      const title = text.trim()
      if (!title || title.length > 120 || /[\r\n]/.test(title)) {
        throw new Error("The model did not return a valid single-line title")
      }
      const current = await ctx.session.get({ sessionID }, options)
      // Preserve a manual rename made while the title was being generated.
      if (current.title !== before.title) return
      options.signal.throwIfAborted()
      await ctx.session.update({ sessionID, title }, options)
    }

    await ctx.command.transform((editor: any) => {
      editor.add({
        name: "retitle",
        description: "regenerate the session title from the whole conversation [guidance]",
        async execute({ sessionID, prompt }: any) {
          if (pending.has(sessionID)) throw new Error("Already generating a title for this session")
          pending.add(sessionID)
          try {
            await retitle(sessionID, prompt.text.trim())
          } finally {
            pending.delete(sessionID)
          }
        },
      })
    })

    return () => disposal.abort()
  },
}
